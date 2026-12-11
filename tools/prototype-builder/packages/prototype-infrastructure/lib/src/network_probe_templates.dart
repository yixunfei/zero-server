/// 生成组合根只持有运行资源与 transport 选择，协议和客户端均复用模块。
String networkProbeMainSource(List<String> transports) => _main.replaceAll(
    '@TRANSPORTS@',
    transports.map((t) => 'ProbeTransport.${t.toUpperCase()}, 0').join(', '));

const _main = r'''package group.zn.zero.prototype;

import group.zn.zero.net.probe.ProbeProtocol;
import group.zn.zero.net.probe.KcpProbeSettings;
import group.zn.zero.net.probe.KcpProbeClient;
import group.zn.zero.net.probe.ProbeServer;
import group.zn.zero.net.probe.ProbeTransport;
import group.zn.zero.net.probe.UdpProbeClient;
import group.zn.zero.net.probe.TcpProbeClient;
import group.zn.zero.net.probe.WebSocketProbeClient;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;

/** Generated loopback diagnostic launcher. @author zn */
public final class NetworkProbeMain {
    /** Explicit selected transports, all using ephemeral loopback ports. */
    private static final java.util.Map<ProbeTransport, Integer> PORTS = java.util.Map.of(@TRANSPORTS@);

    private NetworkProbeMain() { }

    /** Run self-test, serve, or client. Owns and closes resources; errors propagate to nonzero exit. */
    public static void main(final String[] args) throws Exception {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("network-probe")) {
            if (args.length == 1 && args[0].equals("self-test")) {
                verify(runtime);
            } else if (args.length == 1 && args[0].equals("serve")) {
                serve(runtime);
            } else if (args.length >= 5 && args[0].equals("client")) {
                client(args, runtime);
            } else {
                throw new IllegalArgumentException("self-test | serve | client tcp|websocket|udp|kcp PORT ping|echo REQUEST_ID [TEXT | --text-file PATH]");
            }
        }
    }

    private static void serve(final ZeroRuntimeExecutors runtime) throws Exception {
        try (var server = new ProbeServer(PORTS, runtime.remoteIoExecutor(),
                PORTS.containsKey(ProbeTransport.KCP) ? KcpProbeSettings.serverFromEnvironment() : null)) {
            var ready = new StringBuilder("READY");
            for (var transport : ProbeTransport.values()) {
                ready.append(" ").append(transport.name().toLowerCase(java.util.Locale.ROOT))
                        .append("=").append(server.port(transport));
            }
            ready.append(" kcp_data=").append(server.kcpDataPort());
            System.out.println(ready);
            System.out.println("Loopback only. Press Enter or close stdin to stop.");
            System.out.flush();
            System.in.read();
        }
    }

    private static void client(final String[] args, final ZeroRuntimeExecutors runtime) throws Exception {
        var transport = ProbeTransport.valueOf(args[1].toUpperCase(java.util.Locale.ROOT));
        if (!PORTS.containsKey(transport)) {
            throw new IllegalArgumentException("transport not selected in generated profile");
        }
        int id = switch (args[3]) {
            case "ping" -> ProbeProtocol.PING;
            case "echo" -> ProbeProtocol.ECHO;
            default -> throw new IllegalArgumentException("ping or echo required");
        };
        if (id == ProbeProtocol.PING && args.length != 5) {
            throw new IllegalArgumentException("invalid ping arguments");
        }
        var request = ProbeProtocol.request(id, args[4], id == ProbeProtocol.ECHO ? echoText(args) : null);
        var response = exchange(transport, Integer.parseInt(args[2]), request, runtime);
        System.out.println(response);
    }

    private static String echoText(final String[] args) throws Exception {
        if (args.length == 6) { return args[5]; }
        if (args.length != 7 || !args[5].equals("--text-file")) {
            throw new IllegalArgumentException("echo requires TEXT or --text-file PATH");
        }
        try (var input = java.nio.file.Files.newInputStream(java.nio.file.Path.of(args[6]))) {
            byte[] bytes = input.readNBytes(4097);
            if (bytes.length > 4096) { throw new IllegalArgumentException("text file exceeds 4096 UTF-8 bytes"); }
            return java.nio.charset.StandardCharsets.UTF_8.newDecoder()
                    .decode(java.nio.ByteBuffer.wrap(bytes)).toString();
        }
    }

    private static ProbeProtocol.Message exchange(final ProbeTransport transport, final int port,
            final group.zn.zero.protocol.ProtocolFrame request, final ZeroRuntimeExecutors runtime) throws Exception {
        return switch (transport) {
            case TCP -> TcpProbeClient.exchange(port, request);
            case WEBSOCKET -> WebSocketProbeClient.exchange(port, request, runtime.remoteIoExecutor());
            case UDP -> UdpProbeClient.exchange(port, request);
            case KCP -> KcpProbeClient.exchange(port, request, KcpProbeSettings.clientFromEnvironment(), runtime.remoteIoExecutor());
        };
    }

    private static void verify(final ZeroRuntimeExecutors runtime) throws Exception {
        int kcpData = -1;
        var ports = new java.util.EnumMap<ProbeTransport, Integer>(ProbeTransport.class);
        try (var server = new ProbeServer(PORTS, runtime.remoteIoExecutor(),
                PORTS.containsKey(ProbeTransport.KCP) ? KcpProbeSettings.serverFromEnvironment() : null)) {
            kcpData = server.kcpDataPort();
            for (var transport : PORTS.keySet()) {
                ports.put(transport, server.port(transport));
                for (int id : new int[] {ProbeProtocol.PING, ProbeProtocol.ECHO}) {
                    var request = ProbeProtocol.request(id, "acceptance-1", id == ProbeProtocol.ECHO ? "hello-中文-😀" : null);
                    exchange(transport, server.port(transport), request, runtime);
                }
            }
        }
        for (var entry : ports.entrySet()) { released(entry.getKey(), entry.getValue()); }
        if (kcpData > 0) { released(ProbeTransport.UDP, kcpData); }
        System.out.println("PASS selected transports, ping, echo, cleanup");
    }

    private static void released(final ProbeTransport transport, final int port) throws Exception {
        var address = java.net.InetAddress.getByName("127.0.0.1");
        if (transport == ProbeTransport.UDP) {
            try (var socket = new java.net.DatagramSocket(new java.net.InetSocketAddress(address, port))) {
                if (socket.getLocalPort() != port) { throw new AssertionError("UDP port not released"); }
            }
        } else {
            try (var socket = new java.net.ServerSocket(port, 1, address)) {
                if (socket.getLocalPort() != port) { throw new AssertionError("port not released"); }
            }
        }
    }
}
''';

const networkProbeReadme = r'''# 本机网络诊断工程

选择 TCP/WS 时额外交付独立业务接入样例 `group.zn.zero.prototype.handler.HandlerServer`，与下述 NetworkProbeMain 诊断协议完全独立。仅 TCP/WS 的工程支持 `mvn -Pquality clean verify`（共享原 Checkstyle/PMD/SpotBugs/JaCoCo门禁）；混合 UDP/KCP 的工程保持原质量范围，不宣称该组合已通过新增门禁。

业务扩展：在用户包下实现 GreetingService，用 `new HandlerServer(HandlerServer.SELECTED, new MyGreetingService())` 注入，无需创建线程池。并发方法只负责业务规则；输入/输出文本各最多4096 UTF8字节，输出超限或业务异常关闭连接、不重试。示例入口默认 "Hello, " + 输入。新增用户文件不受管；不要修改生成器管理的默认实现/接线文件来保存扩展。

运行 `java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.handler.HandlerServer`，读取 BUSINESS_READY；按Enter/EOF退出。仅启动所选TCP/WS，固定loopback、端口0，WS路径/business。业务协议910001/version1/flags0/无扩展，payload为大端8字节关联号+严格UTF8文本；响应保持关联号。TCP四字节长度前缀、WS binary frame，完整帧最多8192字节。不复用900001/900002诊断协议，也不支持业务UDP/KCP。

组合根共享1个Netty IO owner（1接入/2工作线程），1个受管业务域和跨连接/传输64个在途预算。提交前拒绝溢出并关闭连接，不额外排队；名额包括提交、执行和异步等待，取消等待不取消业务或提前释放预算。TCP顺序队列16帧/8192字节；其他传输预算沿用原网络实现，尚无全局连接配额或空闲期限。

关闭先永久拒绝新业务，最多等3秒已准入业务，再反向关监听、IO、执行器；汇总失败并保留中断。客户端可遇到已执行但未写回的未知结果；无自动重试、持久状态、认证或公网承诺。IO关闭和执行域关闭另有各自期限，3秒不是进程硬退出期限。


Java 21 + Maven。源码复制自所选 zero-server 工作树，版本/摘要见 reports/repository-source.json。
只依赖生成目录中的 vendor 源码与固定 Maven Central 第三方制品，不需要安装原仓库 SNAPSHOT。

```powershell
mvn -B -ntp verify dependency:copy-dependencies
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkProbeMain self-test
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkProbeMain serve
# 在另一个终端传入 READY 输出的实际端口：
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkProbeMain client tcp 12345 ping request-1
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkProbeMain client websocket 12346 echo request-2 "hello"
```

Linux/macOS classpath 分隔符用 `:`。客户端只能使用生成时选择的传输。
Windows JDK 的命令行参数可能受系统字符集限制；需要完整 Unicode（如 emoji）时使用
`client websocket PORT echo REQUEST_ID --text-file PATH`，从 UTF-8 文件读取原文。
文件输入严格 UTF-8 且最多 4096 字节，保留换行；非法编码或超预算会在发请求前拒绝。
serve 固定 127.0.0.1、端口 0，按回车或 stdin EOF 正常关闭。self-test 自启所选监听并校验关闭后的端口释放。

TCP 使用四字节大端帧体长度 + ZeroBinaryFrame；WS 路径 /probe，binary message，允许分片，拒绝文本。
TCP/WS 共用帧体上限 65532 字节，TCP 加四字节前缀后 64 KiB。扩展头必须为空。
局部协议 900001 ping / 900002 echo，版本 1，flags=0。
ping 请求 {"requestId":"req-1"}，响应 {"requestId":"req-1","pong":"pong"}。
echo 请求/响应 {"requestId":"req-2","text":"hello"}。
requestId 为 [A-Za-z0-9][A-Za-z0-9_.-]{0,127}；text 为合法 Unicode，UTF-8 最多 4096 字节。
拒绝未知/重复字段、非法 UTF-8、非字符串、尾随 JSON、未配对代理项。

可解码错误响应沿用请求协议号，版本 1、flags=0，payload 仅含 errorCode：
ZERO-PROBE-UNKNOWN-PROTOCOL / ZERO-PROBE-UNSUPPORTED-HEADER / ZERO-PROBE-INVALID-PAYLOAD。
TCP/WS 帧解码失败（包括非空扩展头）、非法长度或 WS 文本关闭连接。
客户端验证完整响应和关联号，总期限 3 秒；失败关闭连接，不重试，不承诺重连或顺序恢复。

这是无玩家/数据域访问的本机诊断入口，不提供公网接入、玩家业务会话、其他 codec 或 GUI 客户端。KCP 的 TLS 服务身份仅保护本机诊断控制面。
复用 NIO、受管执行器和现有出站预算；TCP 顺序队列最多 16 帧/64 KiB。
TCP/WS 没有全局连接配额、服务端空闲连接期限；无容量/长稳验收，不据此声明生产接入能力。

选择 UDP 时，使用 `client udp PORT ping REQUEST_ID` 或 `client udp PORT echo REQUEST_ID --text-file PATH`。
UDP 一个数据报装一个 ZeroBinaryFrame，无四字节长度前缀；完整帧上限 1200 字节。
JSON 字段限制仍有效，但请求和预期响应的编码结果必须同时满足 1200 字节；Gson 转义也计入预算。
客户端只发送一次，3 秒总期限，只接收指定 loopback 远端；不重试/分包/重组/去重/排序。
UDP 可能丢失、重复或乱序，超时不代表服务器未执行；重复请求允许独立回显。
坏帧、空/超长报文、超响应预算丢弃且保留监听；可解码协议错误返回已有错误码。
UDP 最多保留 256 个地址上下文，容量满淘汰最久未使用地址，30 秒空闲后由周期检查回收（非精确到期瞬间）。
最多 64 个 UDP 任务在途（包含等待提交），超出丢弃；关闭取消未运行任务，运行任务退出后释放名额。
1200 字节预算不是对任意网络路径不发生 IP 分片的承诺；此工程仅面向本机诊断。

选择 KCP 时，先在每个终端配置外部材料，再运行 self-test / serve / client：

```powershell
$env:JAVA_HOME = 'D:\env\jdk21' # 替换为本机 Java 21
.\tools\init-probe-security.ps1 -ExternalDirectory 'L:\probe-local-security' # 全新且在工程之外
. 'L:\probe-local-security\environment.ps1'
```

脚本只适用于 Windows 本机验收，以当前用户专属 ACL 写入随机 token/密码、PKCS12、信任证书及摘要身份。
每个目录仅初始化一次，不覆盖旧材料。身份有效 24 小时，证书有效 2 天；过期后使用新的外部目录重新初始化。
其他平台可自行准备带 IP SAN=127.0.0.1 的 PKCS12、X.509 信任证书及 32 字节随机 base64url token。
服务端需 ZERO_PROBE_KEYSTORE、ZERO_PROBE_KEYSTORE_PASSWORD_FILE、ZERO_PROBE_AUTH_FILE；
客户端需 ZERO_PROBE_TRUST_CERT、ZERO_PROBE_TOKEN_FILE；self-test 同时需要两组。
密码文件为单行 UTF-8、至少 12 字符；token 为 43..128 个 base64url 字符。
身份 JSON 严格包含 subject、tokenSha256（小写十六进制 SHA-256）、expiresAt（UTC ISO-8601），
只授予 network.request，不接玩家/数据域；文件为启动快照，变更后重启，没有热轮换。

`client kcp PORT ping REQUEST_ID` 的 PORT 是 READY 中的 kcp **TLS 控制端口**；kcp_data 是 UDP 数据端口。
证书链与 IP 主机身份均校验；控制协议局部 ID 900010 认证/申请票据、900011 撤销，沿用长度前缀与二进制帧。
首帧 900010 payload 是 token ASCII，认证后返回 ZKCI v1 二进制描述；后续空载荷 900010 替换票据。
900011 载荷为 4 字节大端 conv，成功响应空载荷。控制协议头 version=1/flags=0/空扩展，非法帧关闭连接。
票据只在 TLS 内发送，不写报告/日志/文件；最长 60 秒且不超过身份期限，绑定控制连接，替换或撤销使旧票据失效。

KCP 数据面固定 ChaCha20-Poly1305、无 FEC、固定地址，BALANCED 基线，算法 MTU 1200、总数据报上限 1472。
业务帧上限 32768，最多 64 会话，每会话 16 帧/512 待确认分段，总入站业务预算 4 MiB。
控制面包括 TLS 握手前最多 64 socket，每连接在途 4，TLS/认证期限各 3 秒；诊断提交/运行任务总计最多 64。
KCP 绑定 3 秒、心跳 10 秒、空闲/无进展 30 秒。客户端 3 秒覆盖 TLS/票据/连接/业务应答；撤销清理另限 1 秒，IO 关闭另限 5 秒。
KCP 自带分段与传输重传，应用请求不重试、不自动重连或 TCP 回退；超时结果未知，不承诺跨连接 exactly-once。
self-test 使用同样的外部材料和真实 TLS；启动失败及正常关闭回收控制端口与 KCP UDP 端口。
''';
