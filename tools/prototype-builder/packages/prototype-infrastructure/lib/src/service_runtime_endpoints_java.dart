import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 安全模式是生成设计，不是可由外部 properties 降级的开关。
String serviceEndpointsJava(ServiceAssemblyPlan plan) => _endpoints
    .replaceAll(
        '@ENDPOINTS@',
        [
          for (final service in plan.services.where((s) => s.remote))
            for (final endpoint in plan.endpoints[service.id]!)
              'Map.entry(${jsonEncode('${service.id}.${endpoint.attributes['transport']}')}, '
                  '${ServiceEndpointSecurity.read(endpoint) == ServiceEndpointSecurity.tls})',
        ].join(',\n        '))
    .replaceAll('@KCP_ENDPOINT@', plan.ingress.any((route) => route.transport == 'kcp')
        ? ', id + ".kcp"' : '')
    .replaceAll('@WEB_ENDPOINT@', plan.ingress.any((route) => route.transport == 'http')
        ? ', id + ".http"' : '')
    .replaceAll('@KCP_UDP_VALIDATION@', plan.ingress.any((route) => route.transport == 'kcp')
        ? _kcpUdpValidation : '')
    .replaceAll('@KCP_LISTENER_MAP@', plan.ingress.any((route) => route.transport == 'kcp')
        ? '        var udp = new ListenerBindings(settings);\n' : '')
    .replaceAll('@KCP_LISTENER_RESERVATION@', plan.ingress.any((route) => route.transport == 'kcp')
        ? '\n            var kcp = service.id() + ".kcp";\n'
          '            if (TLS.containsKey(kcp)) udp.reserve(kcp + ".dataPort", kcp + ".host", null);' : '')
    .replaceAll(
        '@DIRECT_LISTENERS@',
        plan.directCalls.isEmpty
            ? ''
            : '\n        ServiceDirectRuntime.reserveListeners(services, listeners);')
    .replaceAll(
        '@DIRECT_ADDRESS@',
        plan.directCalls.any((call) => call.transport.encrypted)
            ? _directAddress
            : '')
    .replaceAll('@DIRECT_LOOPBACK@',
        plan.nonLoopbackDirectAddresses.isEmpty ? '' : _directLoopback);

const _kcpUdpValidation = r'''        if (prefix.endsWith(".kcp")) {
            if (field.equals("dataPort")) {
                if (!value.matches("0|[1-9][0-9]{0,4}") || Integer.parseInt(value) > 65535) {
                    throw new IllegalArgumentException("invalid KCP UDP port");
                }
                return;
            }
            if (field.equals("host")) {
                var address = numericAddressBytes(value);
                if (address == null || wildcard(address)) {
                    throw new IllegalArgumentException("KCP host must be an advertised numeric address");
                }
                return;
            }
        }
''';

const _endpoints = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.IServer;
import group.zn.zero.net.ServerOptions;
import io.netty.util.NetUtil;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** 固定的已选入口及传输保护；配置不能开启未选监听或把 TLS 降为明文。 @author zn */
public final class ServiceEndpoints {
    private static final Map<String, Boolean> TLS = Map.ofEntries(@ENDPOINTS@);
    private ServiceEndpoints() { }
    /** @return 指定服务的已选入口，TCP在前、WebSocket在后；只读，不取得资源。 */
    public static List<String> forService(final String id) {
        return List.of(id + ".tcp", id + ".websocket"@KCP_ENDPOINT@@WEB_ENDPOINT@).stream().filter(TLS::containsKey).toList();
    }
    /** 在取得资源前比较当前进程选中的固定 TCP 监听与生效覆盖。 */
    static void validateListeners(final List<ServiceSpec> services, final ServiceSettings settings) {
        var listeners = new ListenerBindings(settings);
@KCP_LISTENER_MAP@        for (var service : services) if (service.remote()) {
            for (String prefix : forService(service.id())) listeners.configured(prefix, ".host");@KCP_LISTENER_RESERVATION@
        }@DIRECT_LISTENERS@
    }

    static void startNettyListener(final IServer server, final ServerOptions options,
            final String prefix, final String addressField) {
        try {
            server.start();
        } catch (ZeroException failure) {
            throw ZeroException.of(failure.errorCode(),
                    listenerStartMessage(prefix, addressField, options.host(), options.port()), failure);
        }
    }

    static String listenerStartMessage(final String prefix, final String addressField, final String address, final int port) {
        String socket = (address.contains(":") ? "[" + address + "]" : address) + ":" + port;
        String keys = prefix + ".port" + (addressField == null ? "" : " and " + prefix + addressField);
        return "could not start listener " + prefix + " at " + socket + " (check " + keys + ")";
    }

    /** 与画板一致，将 IPv4 和 IPv6 通配视为覆盖同端口，localhost 覆盖两种具体回环。 */
    static final class ListenerBindings {
        private record Binding(String portKey, String addressKey, String address) {
            String label() {
                return portKey + " (" + (addressKey == null ? address : addressKey + "=" + address) + ")";
            }
        }

        private final ServiceSettings settings;
        private final Map<Integer, LinkedHashMap<String, Binding>> byPort = new java.util.HashMap<>();

        ListenerBindings(final ServiceSettings settings) { this.settings = settings; }

        void configured(final String prefix, final String field) {
            reserve(prefix + ".port", prefix + field, null);
        }

        void fixed(final String prefix, final String address) {
            reserve(prefix + ".port", null, address);
        }

        private void reserve(final String portKey, final String addressKey, final String fixedAddress) {
            int port = settings.number(portKey);
            if (port == 0) return;
            String address = addressKey == null ? fixedAddress : settings.text(addressKey);
            String key = listenerKey(address);
            var addresses = byPort.computeIfAbsent(port, ignored -> new LinkedHashMap<>());
            var conflict = overlap(addresses, key);
            var binding = new Binding(portKey, addressKey, address);
            if (conflict != null) {
                throw new IllegalArgumentException("listener address overlap on port " + port
                        + " between " + conflict.label() + " and " + binding.label());
            }
            addresses.put(key, binding);
        }

        private static Binding overlap(final LinkedHashMap<String, Binding> addresses, final String key) {
            var exact = addresses.get(key);
            if (exact != null) return exact;
            if ("::".equals(key)) return addresses.isEmpty() ? null : addresses.firstEntry().getValue();
            var wildcard = addresses.get("::");
            if (wildcard != null) return wildcard;
            if ("localhost".equals(key)) {
                var ipv4 = addresses.get("127.0.0.1");
                return ipv4 == null ? addresses.get("::1") : ipv4;
            }
            return "127.0.0.1".equals(key) || "::1".equals(key) ? addresses.get("localhost") : null;
        }

        private static String listenerKey(final String address) {
            if ("localhost".equals(address)) return address;
            byte[] bytes = numericAddressBytes(address);
            if (bytes == null) throw new IllegalArgumentException("invalid listener address");
            if (wildcard(bytes)) return "::";
            int start = ipv4Mapped(bytes) ? 12 : 0;
            return NetUtil.bytesToIpAddress(bytes, start, bytes.length - start);
        }
    }

    /** @return 固定的传输保护；未知入口拒绝，不回退明文。 */
    public static boolean tls(final String prefix) {
        Boolean value = TLS.get(prefix);
        if (value == null) throw new IllegalArgumentException("unknown generated endpoint");
        return value;
    }
    /** 校验所选入口的配置键和值；不读取文件或解析 DNS。 */
    static void validateSetting(final String key, final String value) {
        for (String suffix : List.of(".tls.keyStoreFile", ".tls.passwordFile")) {
            if (key.endsWith(suffix)) {
                if (!tls(key.substring(0, key.length() - suffix.length()))) {
                    throw new IllegalArgumentException("TLS material configured for a plaintext endpoint");
                }
                if (value.indexOf(0) >= 0 || value.indexOf('\n') >= 0 || value.indexOf('\r') >= 0) {
                    throw new IllegalArgumentException("invalid TLS material reference");
                }
                return;
            }
        }
        int position = key.lastIndexOf('.');
        if (position < 0) throw new IllegalArgumentException("unknown configuration key");
        String prefix = key.substring(0, position), field = key.substring(position + 1);
        boolean encrypted = tls(prefix);
@KCP_UDP_VALIDATION@        if (field.equals("port")) {
            if (!value.matches("0|[1-9][0-9]{0,4}") || Integer.parseInt(value) > 65535) {
                throw new IllegalArgumentException("invalid endpoint port");
            }
        } else if (field.equals("host")) {
            if (Set.of("127.0.0.1", "::1", "localhost").contains(value)) return;
            if (!encrypted || numericAddressBytes(value) == null) {
                throw new IllegalArgumentException("invalid endpoint address or plaintext outside loopback");
            }
        } else throw new IllegalArgumentException("unknown endpoint configuration key");
    }

    /** 解析蓝图允许的 IP 字面值，供监听校验与发现发布共用。 */
    static byte[] numericAddressBytes(final String value) {
        if (value.contains("%") || value.contains("[") || value.contains("]")) return null;
        if (!value.contains(".")) return NetUtil.createByteArrayFromIpAddressString(value);
        int separator = value.lastIndexOf(':');
        String tail = value.substring(separator + 1);
        if (!tail.matches("(?:0|[1-9][0-9]{0,2})(?:\\.(?:0|[1-9][0-9]{0,2})){3}")) return null;
        byte[] ipv4 = NetUtil.createByteArrayFromIpAddressString(tail);
        if (ipv4 == null || separator < 0) return ipv4;

        // 将 IPv4 尾部转成两个十六进制段，再解析整个 IPv6 地址。
        int high = (Byte.toUnsignedInt(ipv4[0]) << Byte.SIZE) | Byte.toUnsignedInt(ipv4[1]);
        int low = (Byte.toUnsignedInt(ipv4[2]) << Byte.SIZE) | Byte.toUnsignedInt(ipv4[3]);
        return NetUtil.createByteArrayFromIpAddressString(value.substring(0, separator + 1)
                + Integer.toHexString(high) + ":" + Integer.toHexString(low));
    }

    private static boolean ipv4Mapped(final byte[] address) {
        if (address.length != 16 || address[10] != -1 || address[11] != -1) return false;
        int prefix = 0;
        for (int index = 0; index < 10; index++) prefix |= address[index];
        return prefix == 0;
    }

    private static boolean wildcard(final byte[] address) {
        int start = ipv4Mapped(address) ? 12 : 0;
        int bits = 0;
        for (int index = start; index < address.length; index++) bits |= address[index];
        return bits == 0;
    }
    @DIRECT_ADDRESS@@DIRECT_LOOPBACK@
}
''';

const _directLoopback = r'''
    /** 按蓝图规则检查已规范化的裸地址及 localhost 名称，不解析 DNS。 */
    static boolean isDirectLoopback(final String address) {
        return "localhost".equals(address) || address.endsWith(".localhost") || "::1".equals(address)
                || address.startsWith("::ffff:127.")
                || (address.startsWith("127.") && NetUtil.isValidIpV4Address(address));
    }
''';

const _directAddress = r'''
    private static final java.util.regex.Pattern DNS_LABEL = java.util.regex.Pattern.compile(
            "[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?");

    /** 校验并规范化 TLS 直连主机，不解析 DNS；调用签名与连接使用同一有效值。 */
    static String checkedDirectAddress(final String value, final boolean listener) {
        if ("localhost".equals(value)) return value;
        byte[] address = numericAddressBytes(value);
        if (address != null && (listener || !wildcard(address))) {
            return ipv4Mapped(address) ? "::ffff:" + NetUtil.bytesToIpAddress(address, 12, 4)
                    : NetUtil.bytesToIpAddress(address);
        }
        if (!listener && address == null && value.length() <= 253 && !value.matches("[0-9.]+")
                && java.util.Arrays.stream(value.split("\\.", -1)).allMatch(label -> DNS_LABEL.matcher(label).matches())) {
            return value.toLowerCase(java.util.Locale.ROOT);
        }
        throw new IllegalArgumentException(listener ? "invalid direct TLS listen address" : "invalid direct TLS destination");
    }

''';
