package group.zn.zero.codegen.scaffold;

import java.util.Locale;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;
import java.util.Collections;
import java.util.List;

/**
 * 向导传给脚手架生成器的类型化能力选择。
 *
 * <p>每个枚举的 {@link #id()} 是稳定的命令行/JSON 标识；生成器内部不再使用
 * 未校验的自由字符串。旧的脚手架调用通过 {@link #defaults()} 保持默认行为。</p>
 */
public record ScaffoldSelections(
        Transport transport,
        ApplicationProtocol protocol,
        LoginFlow login,
        CommunicationGovernance governance,
        Gm gm,
        HotUpdate hotUpdate,
        Configuration configuration,
        Observability observability,
        Architecture architecture) {

    /** 默认的本地原型选择。 */
    public ScaffoldSelections {
        transport = Objects.requireNonNull(transport, "transport");
        protocol = Objects.requireNonNull(protocol, "protocol");
        login = Objects.requireNonNull(login, "login");
        governance = Objects.requireNonNull(governance, "governance");
        gm = Objects.requireNonNull(gm, "gm");
        hotUpdate = Objects.requireNonNull(hotUpdate, "hotUpdate");
        configuration = Objects.requireNonNull(configuration, "configuration");
        observability = Objects.requireNonNull(observability, "observability");
        architecture = Objects.requireNonNull(architecture, "architecture");
    }

    /** Returns choices matching the wizard's local prototype defaults. */
    public static ScaffoldSelections defaults() {
        return new ScaffoldSelections(Transport.NONE, ApplicationProtocol.BINARY_DSL, LoginFlow.LOCAL_DEMO,
                CommunicationGovernance.NONE, Gm.NONE, HotUpdate.NONE, Configuration.FILE,
                Observability.BASIC, Architecture.SINGLE);
    }

    /** Creates selections from stable wire IDs used by wizard and command line clients. */
    public static ScaffoldSelections fromIds(final Map<String, String> ids) {
        Map<String, String> values = ids == null ? Map.of() : ids;
        return new ScaffoldSelections(
                Transport.parse(values.get("transport"), Transport.NONE),
                ApplicationProtocol.parse(values.get("protocol"), ApplicationProtocol.BINARY_DSL),
                LoginFlow.parse(values.get("login"), LoginFlow.LOCAL_DEMO),
                CommunicationGovernance.parse(values.get("governance"), CommunicationGovernance.NONE),
                Gm.parse(values.get("gm"), Gm.NONE),
                HotUpdate.parse(values.get("hotUpdate"), HotUpdate.NONE),
                Configuration.parse(values.get("configuration"), Configuration.FILE),
                Observability.parse(values.get("observability"), Observability.BASIC),
                Architecture.parse(values.get("architecture"), Architecture.SINGLE));
    }

    /** Returns stable IDs in a deterministic map suitable for generated metadata. */
    public Map<String, String> ids() {
        Map<String, String> result = new LinkedHashMap<>();
        result.put("transport", transport.id());
        result.put("protocol", protocol.id());
        result.put("login", login.id());
        result.put("governance", governance.id());
        result.put("gm", gm.id());
        result.put("hotUpdate", hotUpdate.id());
        result.put("configuration", configuration.id());
        result.put("observability", observability.id());
        result.put("architecture", architecture.id());
        return Collections.unmodifiableMap(result);
    }

    /** Resolves runtime component IDs required by these choices without starting providers. */
    public List<String> runtimeComponents() {
        List<String> result = new ArrayList<>();
        if (transport == Transport.TCP || transport == Transport.UDP || transport == Transport.WEBSOCKET
                || transport == Transport.KCP) {
            result.add("net");
        }
        if (protocol == ApplicationProtocol.JSON) result.add("protocol-json");
        if (governance == CommunicationGovernance.BASIC) result.add("net");
        if (observability == Observability.PRODUCTION || observability == Observability.TRACE) {
            result.addAll(List.of("log", "monitor"));
        }
        return result.stream().distinct().sorted().toList();
    }

    /** Returns optional zeroServer modules needed to compile the selected adapter contracts. */
    public List<String> adapterArtifacts() {
        List<String> result = new ArrayList<>();
        if (transport == Transport.KCP) result.addAll(List.of("zero-net-kcp", "zero-runtime-kcp"));
        if (protocol == ApplicationProtocol.PROTOBUF) result.add("zero-protocol");
        if (login == LoginFlow.TOKEN || login == LoginFlow.OAUTH) result.add("zero-security");
        if (configuration == Configuration.REMOTE || hotUpdate != HotUpdate.NONE) {
            result.addAll(List.of("zero-hot-update", "zero-server-starter"));
        }
        if (gm == Gm.REST) result.addAll(List.of("zero-gm", "zero-gm-rest"));
        if (gm == Gm.RPC || hotUpdate == HotUpdate.ACTIVITY) result.add("zero-gm");
        if (requiresKafkaRpc()) result.addAll(List.of("zero-rpc", "zero-rpc-kafka", "zero-runtime-kafka"));
        if (requiresClusterAdapters()) {
            result.addAll(List.of("zero-discovery", "zero-discovery-nacos", "zero-runtime-nacos", "zero-ownership"));
        }
        if (observability == Observability.PRODUCTION) result.addAll(List.of("zero-log", "zero-monitor"));
        if (observability == Observability.TRACE) result.addAll(List.of("zero-log", "zero-runtime-log"));
        return result.stream().distinct().sorted().toList();
    }

    private boolean requiresKafkaRpc() {
        return governance == CommunicationGovernance.RPC || governance == CommunicationGovernance.CLUSTER
                || gm == Gm.RPC || hotUpdate == HotUpdate.CONFIG_CLUSTER
                || architecture == Architecture.CENTER_LOGIC || architecture == Architecture.CLUSTER;
    }

    private boolean requiresClusterAdapters() {
        return governance == CommunicationGovernance.CLUSTER || architecture == Architecture.CLUSTER;
    }

    /** Supported transport choices. */
    public enum Transport implements HasId { NONE("none"), TCP("tcp"), UDP("udp"), WEBSOCKET("websocket"), KCP("kcp");
        private final String id;
        Transport(final String id) { this.id = id; }
        public String id() { return id; }
        static Transport parse(final String value, final Transport fallback) { return parseEnum(value, fallback, Transport.values()); }
    }

    /** Supported application protocol choices. */
    public enum ApplicationProtocol implements HasId { BINARY_DSL("binary-dsl"), JSON("json"), PROTOBUF("protobuf");
        private final String id;
        ApplicationProtocol(final String id) { this.id = id; }
        public String id() { return id; }
        static ApplicationProtocol parse(final String value, final ApplicationProtocol fallback) { return parseEnum(value, fallback, values()); }
    }

    /** Supported login choices. */
    public enum LoginFlow implements HasId { LOCAL_DEMO("local-demo"), TOKEN("token"), OAUTH("oauth"), ANONYMOUS("anonymous");
        private final String id;
        LoginFlow(final String id) { this.id = id; }
        public String id() { return id; }
        static LoginFlow parse(final String value, final LoginFlow fallback) { return parseEnum(value, fallback, values()); }
    }

    /** Supported communication governance choices. */
    public enum CommunicationGovernance implements HasId { NONE("none"), BASIC("basic"), RPC("rpc"), CLUSTER("cluster");
        private final String id;
        CommunicationGovernance(final String id) { this.id = id; }
        public String id() { return id; }
        static CommunicationGovernance parse(final String value, final CommunicationGovernance fallback) { return parseEnum(value, fallback, values()); }
    }

    /** Supported GM entrypoint choices. */
    public enum Gm implements HasId { NONE("none"), REST("rest"), RPC("rpc");
        private final String id;
        Gm(final String id) { this.id = id; }
        public String id() { return id; }
        static Gm parse(final String value, final Gm fallback) { return parseEnum(value, fallback, values()); }
    }

    /** Supported hot-update choices. */
    public enum HotUpdate implements HasId { NONE("none"), CONFIG("config"), CONFIG_WATCH("config-watch"), CONFIG_CLUSTER("config-cluster"), ACTIVITY("activity"), CODE("code");
        private final String id;
        HotUpdate(final String id) { this.id = id; }
        public String id() { return id; }
        static HotUpdate parse(final String value, final HotUpdate fallback) { return parseEnum(value, fallback, values()); }
    }

    /** Supported configuration sources. */
    public enum Configuration implements HasId { FILE("file"), ENV("env"), REMOTE("remote");
        private final String id;
        Configuration(final String id) { this.id = id; }
        public String id() { return id; }
        static Configuration parse(final String value, final Configuration fallback) { return parseEnum(value, fallback, values()); }
    }

    /** Supported observability profiles. */
    public enum Observability implements HasId { BASIC("basic"), PRODUCTION("production"), TRACE("trace");
        private final String id;
        Observability(final String id) { this.id = id; }
        public String id() { return id; }
        static Observability parse(final String value, final Observability fallback) { return parseEnum(value, fallback, values()); }
    }

    /** Supported deployment architecture choices. */
    public enum Architecture implements HasId { SINGLE("single"), CENTER_LOGIC("center-logic"), CLUSTER("cluster"), KUBERNETES("kubernetes");
        private final String id;
        Architecture(final String id) { this.id = id; }
        public String id() { return id; }
        static Architecture parse(final String value, final Architecture fallback) { return parseEnum(value, fallback, values()); }
    }

    private static <E extends Enum<E>> E parseEnum(final String value, final E fallback, final E[] values) {
        if (value == null || value.isBlank()) return fallback;
        String normalized = value.trim().toLowerCase(Locale.ROOT);
        for (E candidate : values) {
            String id = ((HasId) candidate).id();
            if (id.equals(normalized)) return candidate;
        }
        throw new IllegalArgumentException("unknown scaffold selection: " + value);
    }

    private interface HasId { String id(); }
}
