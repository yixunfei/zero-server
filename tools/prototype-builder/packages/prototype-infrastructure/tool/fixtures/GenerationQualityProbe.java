package acceptance;

import com.google.gson.JsonObject;
import group.zn.zero.net.ServerType;
import group.zn.zero.protocol.codec.ZeroBinaryFrameCodec;
import group.zn.zero.prototype.Message_protocol_0signal;
import group.zn.zero.prototype.Operation_protocol_0lookup;
import group.zn.zero.prototype.ServiceApplication;
import group.zn.zero.prototype.ServiceBusiness;
import group.zn.zero.prototype.ServiceCallContext;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceProtocol;
import group.zn.zero.prototype.ServiceResources;
import group.zn.zero.prototype.ServiceSettings;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.net.InetAddress;
import java.net.Socket;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

/** 验收工程的用户扩展，只依赖生成工程公开的业务和协议接口。 */
public final class GenerationQualityProbe {
    private GenerationQualityProbe() { }

    public static void main(final String[] args) throws Exception {
        switch (args[0]) {
            case "serve" -> serve(args[1], Path.of(args[2]));
            case "client" -> client(Integer.parseInt(args[1]), Files.readString(Path.of(args[2])).strip(),
                    args[3], args[4], Long.parseLong(args[5]));
            case "load" -> load(Integer.parseInt(args[1]), Integer.parseInt(args[2]),
                    Files.readString(Path.of(args[3])).strip(), args[4], Integer.parseInt(args[5]), Integer.parseInt(args[6]));
            default -> throw new IllegalArgumentException("unknown probe mode");
        }
    }

    private static void serve(final String name, final Path file) throws Exception {
        String role = "role." + name;
        try (var app = ServiceApplication.forProcess("process." + name, ServiceSettings.load(file), id -> resources -> {
            if (!id.equals(role)) throw new IllegalStateException("service escaped process selection");
            return business(name, resources);
        })) {
            System.out.println("READY " + role + " " + app.port(role, ServerType.TCP));
            System.in.read();
        }
        System.out.println("CLOSED " + role);
    }

    static ServiceBusiness business(final String role, final ServiceResources resources) {
        ServiceBusiness fallback = (subject, request) -> ServiceJson.error("PROBE_UNKNOWN_OPERATION");
        switch (role) {
            case "query" -> {
                var cache = resources.redisCache("module.query.cache");
                return Operation_protocol_0lookup.bind((subject, request, context) ->
                        cache.get(request.field_key()).thenApply(value -> value.<Operation_protocol_0lookup.Result>map(
                                Operation_protocol_0lookup.Response::new).orElseGet(() -> new Operation_protocol_0lookup.Failure("VALUE_MISSING"))),
                        ServiceBusiness.asynchronous((subject, request, context) -> {
                            if (!"seed".equals(ServiceJson.string(request, "operation"))) return fallback.executeAsync(subject, request, context);
                            String key = ServiceJson.string(request, "key");
                            return cache.put(key, "value-" + key).thenApply(ignored -> result("seeded"));
                        }));
            }
            case "observer" -> {
                Message_protocol_0signal.bindPort(resources, "port.observer.signal", handler("observer", "subscription"));
                Message_protocol_0signal.bindPort(resources, "port.observer.deliver", handler("observer", "oneway"));
                return fallback;
            }
            case "scheduler" -> Message_protocol_0signal.bindPort(resources, "port.scheduler.signal", handler("scheduler", "subscription"));
            case "ingress" -> { }
            default -> throw new IllegalArgumentException("unknown role");
        }
        return ServiceBusiness.asynchronous((subject, request, context) -> transmit(role, request, context));
    }

    private static Message_protocol_0signal.Handler handler(final String role, final String purpose) {
        return (subject, payload, context) -> {
            if (!"probe".equals(subject)) throw new IllegalStateException("unexpected sender identity");
            context.requireRemaining();
            System.out.println("HANDLED " + role + " " + purpose + " " + payload.field_sequence());
            return CompletableFuture.completedFuture(null);
        };
    }

    private static CompletionStage<JsonObject> transmit(final String role, final JsonObject request, final ServiceCallContext context) {
        return switch (ServiceJson.string(request, "operation")) {
            case "lookup" -> Operation_protocol_0lookup.call(context, "link." + role + ".lookup",
                    new Operation_protocol_0lookup.Request(ServiceJson.string(request, "key")))
                    .thenApply(value -> switch (value) {
                        case Operation_protocol_0lookup.Response response -> result(response.field_value());
                        case Operation_protocol_0lookup.Failure failure -> ServiceJson.error(failure.code());
                    });
            case "unbound" -> {
                var unknown = new JsonObject();
                unknown.addProperty("operation", "protocol.unselected:1:lookup");
                unknown.add("payload", new JsonObject());
                yield context.call("link." + role + ".lookup", unknown);
            }
            case "publish", "oneway" -> {
                var signal = new Message_protocol_0signal.Payload(request.get("sequence").getAsLong());
                var sent = "publish".equals(ServiceJson.string(request, "operation"))
                        ? Message_protocol_0signal.publishKafka(context, "port.ingress.signal", signal)
                        : Message_protocol_0signal.send(context, "link.observer.deliver", signal);
                yield sent.thenApply(ignored -> result("acknowledged"));
            }
            default -> CompletableFuture.completedFuture(ServiceJson.error("PROBE_UNKNOWN_OPERATION"));
        };
    }

    private static JsonObject result(final String status) {
        var value = new JsonObject();
        value.addProperty("status", status);
        return ServiceJson.success(value);
    }

    private static void client(final int port, final String token, final String operation, final String key, final long sequence) throws Exception {
        System.out.println(exchange(port, token, operation, key, sequence));
    }

    private static JsonObject exchange(final int port, final String token, final String operation, final String key, final long sequence) throws Exception {
        try (var socket = new Socket(InetAddress.getLoopbackAddress(), port)) {
            socket.setSoTimeout(15000);
            var request = new JsonObject();
            request.addProperty("operation", operation);
            request.addProperty("key", key);
            request.addProperty("sequence", sequence);
            var envelope = new JsonObject();
            envelope.addProperty("token", token);
            envelope.add("request", request);
            var codec = new ZeroBinaryFrameCodec(0, ServiceProtocol.TEXT_BYTES + 8);
            var frame = codec.encode(ServiceProtocol.encode(1, envelope.toString()));
            var output = new DataOutputStream(socket.getOutputStream());
            output.writeInt(frame.length);
            output.write(frame);
            output.flush();
            var input = new DataInputStream(socket.getInputStream());
            int size = input.readInt();
            if (size <= 0 || size > ServiceProtocol.FRAME_BYTES) throw new IllegalStateException("invalid response size");
            return ServiceJson.parse(ServiceProtocol.decode(codec.decode(input.readNBytes(size))).json());
        }
    }

    private static void load(final int ingress, final int scheduler, final String token, final String mode,
                             final int concurrency, final int count) throws Exception {
        if (concurrency < 1 || concurrency > 256 || count < 1 || count > 100_000) throw new IllegalArgumentException("invalid probe size");
        long started = System.nanoTime();
        try (var executor = Executors.newFixedThreadPool(concurrency)) {
            var pending = new ArrayList<java.util.concurrent.Future<String>>(count);
            for (int index = 0; index < count; index++) {
                final int sequence = index;
                final boolean publish = mode.equals("message") || mode.equals("mixed") && sequence % 4 == 0;
                final int port = publish || sequence % 2 == 0 ? ingress : scheduler;
                pending.add(executor.submit(() -> {
                    long before = System.nanoTime();
                    String status;
                    try {
                        var response = exchange(port, token, publish ? "publish" : "lookup", "sample", sequence + 1000);
                        var result = response.getAsJsonObject("result");
                        status = result == null ? ServiceJson.string(response, "errorCode") : ServiceJson.string(result, "status");
                    } catch (Exception failure) {
                        status = failure.getClass().getSimpleName();
                    }
                    return sequence + "," + (System.nanoTime() - before) + "," + status;
                }));
            }
            System.out.println("index,nanos,status");
            for (var step : pending) System.out.println(step.get(30, TimeUnit.SECONDS));
        }
        System.out.println("elapsedNanos," + (System.nanoTime() - started));
    }
}
