package __PACKAGE__;

import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashSet;
import java.util.UUID;

/** 仅测试 classpath 的 loopback 进程适配器；不作为生产 RPC 或身份协议。 @author zn */
public final class LocalProcessAdapter implements DeploymentAdapter {
    /** 本次独占测试目录，由父进程提供。 */
    private final Path directory = Path.of(System.getenv("ZERO_ROLE_VERIFY_DIR"));
    /** 测试控制密钥，不写日志或命令行。 */
    private final String secret = System.getenv("ZERO_ROLE_VERIFY_SECRET");
    /** 当前角色，close 用于证明子进程清理路径。 */
    private String role;

    /** 测试适配器的无 IO 构造器。 */
    public LocalProcessAdapter() { }

    @Override public void run(final DeploymentTopology topology, final String roleId) throws Exception {
        role = roleId;
        if (secret == null || secret.length() < 32) throw new IllegalArgumentException("missing test control secret");
        if (topology.requireRole(role) == DeploymentTopology.Role.CENTER) center(topology);
        else logic(topology);
    }

    private void center(final DeploymentTopology topology) throws Exception {
        var registry = new DeploymentRegistry(topology);
        var completed = new HashSet<String>();
        int expected = topology.roles().size() - 1;
        long end = System.nanoTime() + java.util.concurrent.TimeUnit.SECONDS.toNanos(20);
        try (var server = new ServerSocket(0, 8, InetAddress.getLoopbackAddress())) {
            server.setSoTimeout(1000);
            Files.writeString(directory.resolve("center.port.tmp"), Integer.toString(server.getLocalPort()));
            Files.move(directory.resolve("center.port.tmp"), directory.resolve("center.port"), java.nio.file.StandardCopyOption.ATOMIC_MOVE);
            while (completed.size() < expected) {
                if (System.nanoTime() > end) throw new IllegalStateException("role verification timed out");
                try (var socket = server.accept()) {
                    socket.setSoTimeout((int) topology.requestTimeout().toMillis());
                    serve(socket, registry, completed);
                } catch (java.net.SocketTimeoutException timeout) {
                    // Poll the bounded verification deadline; timeout is not a successful request.
                }
            }
            if (!registry.snapshot().isEmpty()) throw new IllegalStateException("center did not drain");
        }
    }

    private void serve(final Socket socket, final DeploymentRegistry registry, final HashSet<String> completed) throws Exception {
        var input = new DataInputStream(socket.getInputStream());
        String key = input.readUTF();
        String command = input.readUTF();
        String id = input.readUTF();
        String incarnation = input.readUTF();
        String trace = input.readUTF();
        long deadline = input.readLong();
        String result;
        if (!java.security.MessageDigest.isEqual(secret.getBytes(java.nio.charset.StandardCharsets.UTF_8),
                key.getBytes(java.nio.charset.StandardCharsets.UTF_8))) result = "UNAUTHENTICATED";
        else if (deadline <= System.currentTimeMillis()) result = "EXPIRED";
        else if (id.length() > 64 || incarnation.length() > 64 || trace.length() > 128) result = "INVALID";
        else {
            try {
                result = switch (command) {
                    case "REGISTER" -> { registry.register(id, incarnation); yield "REGISTERED"; }
                    case "HEARTBEAT" -> { registry.heartbeat(id, incarnation); yield "HEARTBEAT"; }
                    case "UNREGISTER" -> {
                        boolean removed = registry.unregister(id, incarnation);
                        if (removed) completed.add(id);
                        yield removed ? "UNREGISTERED" : "STALE";
                    }
                    default -> "UNKNOWN";
                };
            } catch (IllegalArgumentException | IllegalStateException rejected) { result = "REJECTED"; }
        }
        var output = new DataOutputStream(socket.getOutputStream());
        output.writeUTF(result); output.writeUTF(trace); output.writeLong(ProcessHandle.current().pid()); output.flush();
    }

    private void logic(final DeploymentTopology topology) throws Exception {
        String incarnation = UUID.randomUUID().toString();
        String trace = UUID.randomUUID().toString();
        long deadline = System.currentTimeMillis() + 15_000;
        int port = Integer.parseInt(Files.readString(directory.resolve("center.port")));
        request(port, topology, "invalid", "REGISTER", incarnation, trace, deadline, "UNAUTHENTICATED");
        request(port, topology, secret, "REGISTER", incarnation, trace, 1, "EXPIRED");
        request(port, topology, secret, "HEARTBEAT", incarnation, trace, deadline, "REJECTED");
        request(port, topology, secret, "REGISTER", incarnation, trace, deadline, "REGISTERED");
        request(port, topology, secret, "REGISTER", incarnation, trace, deadline, "REGISTERED");
        request(port, topology, secret, "HEARTBEAT", incarnation, trace, deadline, "HEARTBEAT");
        request(port, topology, secret, "UNREGISTER", "stale", trace, deadline, "STALE");
        long centerPid = request(port, topology, secret, "UNREGISTER", incarnation, trace, deadline, "UNREGISTERED");
        Files.writeString(directory.resolve(role + ".result"), ProcessHandle.current().pid() + ":" + centerPid);
    }

    private long request(final int port, final DeploymentTopology topology, final String key, final String command,
            final String incarnation, final String trace, final long deadline, final String expected) throws Exception {
        try (var socket = new Socket()) {
            int timeout = (int) topology.requestTimeout().toMillis();
            socket.connect(new InetSocketAddress(InetAddress.getLoopbackAddress(), port), timeout);
            socket.setSoTimeout(timeout);
            var output = new DataOutputStream(socket.getOutputStream());
            output.writeUTF(key); output.writeUTF(command); output.writeUTF(role); output.writeUTF(incarnation);
            output.writeUTF(trace); output.writeLong(Math.min(deadline, System.currentTimeMillis() + timeout)); output.flush();
            var input = new DataInputStream(socket.getInputStream());
            if (!expected.equals(input.readUTF()) || !trace.equals(input.readUTF())) throw new IllegalStateException("role reply mismatch");
            return input.readLong();
        }
    }

    @Override public void close() throws Exception {
        if (role != null) Files.writeString(directory.resolve(role + ".closed"), "closed");
    }
}
