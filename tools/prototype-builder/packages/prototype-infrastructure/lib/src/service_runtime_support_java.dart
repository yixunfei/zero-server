import 'dart:convert';

import 'package:prototype_catalog/prototype_catalog.dart';

String serviceSettingsJava({
  bool network = false,
  bool traceParameters = false,
  Iterable<String> tracedServices = const [],
  Iterable<String> otlpServices = const [],
  Iterable<String> readRetryServices = const [],
  Iterable<String> localCacheServices = const [],
  Iterable<String> discoveryServices = const [],
  Iterable<String> localCallServices = const [],
  Iterable<ServiceRuntimeParameter> moduleParameters = const [],
  Set<String> startupTextKeys = const {},
  Map<String, String> materialAliases = const {},
  Set<String> directPorts = const {},
  Set<String> directMaterials = const {},
  Set<String> directAddresses = const {},
  Set<String> nonLoopbackDirectAddresses = const {},
}) =>
    _settings
        .replaceAll('@MATERIAL_KEYS@', _materialKeys(materialAliases))
        .replaceAll('@MODULE_FILE_KEYS@', startupTextKeys.isEmpty ? '' :
            '    private static final java.util.Set<String> MODULE_FILE_KEYS = java.util.Set.of(${startupTextKeys.map(jsonEncode).join(', ')});\n')
        .replaceAll('@MODULE_FILE_CHECK@', startupTextKeys.isEmpty ? '' : '\n            if (MODULE_FILE_KEYS.contains(key)) continue;')
        .replaceAll('@SIGNED_INTEGER@', moduleParameters.any((p) => (p.minimum ?? 0) < 0)
            ? '|-[1-9][0-9]{0,8}' : '')
        .replaceAll('@UNIQUE_PROPERTIES_SCOPE@', startupTextKeys.isEmpty ? 'private ' : '')
        .replaceAll(
            '@DIRECT_KEYS@',
            _directKeys(
                directPorts, directMaterials, directAddresses, nonLoopbackDirectAddresses))
        .replaceAll(
            '@DIRECT_SETTINGS@', directPorts.isEmpty ? '' : _directSettings)
        .replaceAll('@DIRECT_ADDRESS_SETTINGS@',
            directAddresses.isEmpty ? '' : _directAddressSettings)
        .replaceAll('@REQUIRE_NON_LOOPBACK@',
            nonLoopbackDirectAddresses.isEmpty ? '' : _requireNonLoopback)
        .replaceAll(
            '@SETTINGS_COPY@',
            directAddresses.isEmpty
                ? 'Map.copyOf(input)'
                : 'new LinkedHashMap<>(input)')
        .replaceAll(
            '@INPUT_KEY@',
            materialAliases.isEmpty
                ? '(String) key'
                : 'MATERIAL_KEYS.getOrDefault((String) key, (String) key)')
        .replaceAll(
            '@DECLARED_KEYS@', materialAliases.isEmpty ? 'values' : 'defaults')
        .replaceAll(
            '@ENDPOINT_VALIDATION@',
            network
                ? 'ServiceEndpoints.validateSetting(key, entry.getValue());'
                : 'throw new IllegalArgumentException("unknown configuration key");')
        .replaceAll(
            '@LIMITS@',
            [...serviceRuntimeParameters, ...moduleParameters]
                .where((p) =>
                    p.type == 'int' &&
                    (traceParameters ||
                        !p.path.startsWith(serviceTraceParameterPrefix)) &&
                    (otlpServices.isNotEmpty ||
                        !p.path.startsWith(serviceOtlpParameterPrefix)) &&
                    (readRetryServices.isNotEmpty ||
                        !p.path.startsWith(serviceReadRetryParameterPrefix)) &&
                    (localCacheServices.isNotEmpty ||
                        !p.path.startsWith(serviceLocalCacheParameterPrefix)) &&
                    (discoveryServices.isNotEmpty ||
                        !p.path.startsWith(serviceDiscoveryParameterPrefix)) &&
                    (localCallServices.isNotEmpty ||
                        !p.path.startsWith(serviceLocalCallParameterPrefix)))
                .map((p) =>
                    'Map.entry("${p.path}", new int[]{${p.minimum}, ${p.maximum}})')
                .join(',\n            '))
        .replaceAll(
            '@BOOLEAN_SETTING@',
            traceParameters
                ? '''if ("$serviceTraceEnabledPath".equals(path)) {
                    if (bool(entry.getValue()) && !java.util.Set.of(${tracedServices.map((id) => jsonEncode('$id.$serviceTraceEnabledPath')).join(', ')}).contains(key)) {
                        throw new IllegalArgumentException("service tracing is not assembled for this service");
                    }
                    continue;
                }
                '''
                : '')
        .replaceAll('@BOOLEAN_ACCESS@', traceParameters ? _booleanAccess : '')
        .replaceAll(
            '@OTLP_SETTING@',
            otlpServices.isEmpty
                ? ''
                : '${_selectedRoleSetting(serviceOtlpParameterPrefix, otlpServices, 'OTLP tracing')}'
                    '''if ("$serviceOtlpEnabledPath".equals(path)) {
                    bool(entry.getValue());
                    continue;
                }
                ''')
        .replaceAll(
            '@RETRY_SETTING@',
            _selectedRoleSetting(
                serviceReadRetryParameterPrefix, readRetryServices, 'read retry'))
        .replaceAll(
            '@CACHE_SETTING@',
            _selectedRoleSetting(
                serviceLocalCacheParameterPrefix, localCacheServices, 'local cache'))
        .replaceAll(
            '@DISCOVERY_SETTING@',
            _selectedRoleSetting(
                serviceDiscoveryParameterPrefix, discoveryServices, 'service discovery'))
        .replaceAll('@LOCAL_CALL_SETTING@',
            _selectedRoleSetting(serviceLocalCallParameterPrefix, localCallServices, 'local call'))
        .replaceAll('@CONSTRAINTS@', serviceRuntimeConstraints.where((c) => readRetryServices.isNotEmpty || !c.smaller.startsWith(serviceReadRetryParameterPrefix)).map((c) => 'new Constraint("${c.smaller}", "${c.larger}", ${c.strict})').join(',\n        '));

String _materialKeys(Map<String, String> aliases) {
  if (aliases.isEmpty) return '';
  final entries = aliases.entries
      .map((entry) =>
          'Map.entry(${jsonEncode(entry.key)}, ${jsonEncode(entry.value)})')
      .join(',\n            ');
  return '''    private static final Map<String, String> MATERIAL_KEYS = Map.ofEntries(
            $entries);
''';
}

String _directKeys(Set<String> ports, Set<String> materials,
        Set<String> addresses, Set<String> nonLoopback) =>
    ports.isEmpty
        ? ''
        : '''
    private static final java.util.Set<String> DIRECT_PORT_KEYS = java.util.Set.of(${ports.map(jsonEncode).join(', ')});
    private static final java.util.Set<String> DIRECT_MATERIAL_KEYS = java.util.Set.of(${materials.map(jsonEncode).join(', ')});
''' +
            (addresses.isEmpty
                ? ''
                : '''
    private static final java.util.Set<String> DIRECT_ADDRESS_KEYS = java.util.Set.of(${addresses.map(jsonEncode).join(', ')});
''') +
            (nonLoopback.isEmpty
                ? ''
                : '''
    private static final java.util.Set<String> DIRECT_NON_LOOPBACK_KEYS = java.util.Set.of(${nonLoopback.map(jsonEncode).join(', ')});
''');

const _directSettings = '''
            if (DIRECT_PORT_KEYS.contains(key)) {
                int port = integer(entry.getValue());
                if (port < 1 || port > 65535) throw new IllegalArgumentException("invalid direct listener port");
                continue;
            }
            if (DIRECT_MATERIAL_KEYS.contains(key)) continue;
            @DIRECT_ADDRESS_SETTINGS@''';

const _directAddressSettings = '''
            if (DIRECT_ADDRESS_KEYS.contains(key)) {
                entry.setValue(ServiceEndpoints.checkedDirectAddress(entry.getValue(), key.endsWith(".listenAddress")));
@REQUIRE_NON_LOOPBACK@                continue;
            }''';

const _requireNonLoopback = '''
                if (DIRECT_NON_LOOPBACK_KEYS.contains(key) && ServiceEndpoints.isDirectLoopback(entry.getValue())) {
                    throw new IllegalArgumentException("cross-node direct address must be non-loopback: " + key);
                }
''';

String _selectedRoleSetting(
        String prefix, Iterable<String> services, String module) =>
    services.isEmpty
        ? ''
        : '''if (path.startsWith("$prefix") &&
                        !java.util.Set.of(${services.map(jsonEncode).join(', ')}).contains(key.substring(0, position))) {
                    throw new IllegalArgumentException("$module is not assembled for this service");
                }
                ''';

const _settings = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Properties;

/** 启动配置；全部有效值由工具生成，覆盖文件只允许已声明键，资源取得前完整校验。 @author zn */
public final class ServiceSettings {
@MATERIAL_KEYS@@DIRECT_KEYS@@MODULE_FILE_KEYS@    private static final Map<String, int[]> LIMITS = Map.ofEntries(@LIMITS@);
    private record Constraint(String smaller, String larger, boolean strict) { }
    private static final Constraint[] CONSTRAINTS = {@CONSTRAINTS@};
    private final Map<String, String> values;
    private ServiceSettings(final Map<String, String> values) { this.values = Map.copyOf(values); }
    /** 合并受管默认文件与可选覆盖文件；不读取系统属性或隐式环境回退。 */
    public static ServiceSettings load(final Path overrides) throws IOException {
        var defaults = new UniqueProperties();
        try (var input = ServiceSettings.class.getResourceAsStream("/service-runtime.properties")) {
            if (input == null) throw new IOException("missing service runtime configuration");
            defaults.load(input);
        }
        var values = new LinkedHashMap<String, String>();
        defaults.forEach((key, value) -> values.put(@INPUT_KEY@, (String) value));
        if (overrides != null) {
            if (Files.size(overrides) > 65536) throw new IllegalArgumentException("configuration too large");
            var additional = new UniqueProperties();
            try (var input = Files.newInputStream(overrides)) {
                var bytes = readExternalInput(input, 65536, "configuration too large");
                String text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
                if (text.startsWith("\uFEFF")) text = text.substring(1);
                additional.load(new StringReader(text));
            } catch (CharacterCodingException failure) {
                throw new IllegalArgumentException("startup override configuration must be UTF-8", failure);
            }
            additional.forEach((key, value) -> {
                if (!@DECLARED_KEYS@.containsKey(key)) throw new IllegalArgumentException("unknown configuration key");
                values.put(@INPUT_KEY@, (String) value);
            });
        }
        return checked(values);
    }
    /** 实际读入也受限，避免检查大小后文件增长绕过预算；不信任available或预检大小。 */
    static byte[] readExternalInput(final java.io.InputStream input, final int limit, final String failure) throws IOException {
        if (limit < 1 || limit > 1_048_576) throw new IllegalArgumentException("invalid input budget");
        byte[] bytes = input.readNBytes(limit + 1);
        if (bytes.length > limit) throw new IllegalArgumentException(failure);
        return bytes;
    }
    /** 程序化配置入口，同样严格校验；适用于测试和外部组合根。 */
    public static ServiceSettings checked(final Map<String, String> input) {
        var copy = @SETTINGS_COPY@;
        for (var entry : copy.entrySet()) {
            var key = entry.getKey();@DIRECT_SETTINGS@@MODULE_FILE_CHECK@
            int position = key.lastIndexOf(".runtime.");
            if (position >= 0) {
                String path = key.substring(position + 1);
                @BOOLEAN_SETTING@@OTLP_SETTING@@RETRY_SETTING@@CACHE_SETTING@@DISCOVERY_SETTING@@LOCAL_CALL_SETTING@int[] range = LIMITS.get(path);
                if (range == null) throw new IllegalArgumentException("unknown runtime parameter");
                int value = integer(entry.getValue());
                if (value < range[0] || value > range[1]) throw new IllegalArgumentException("runtime parameter out of range");
            } else if (!key.endsWith(".credentialsFile")) {
                @ENDPOINT_VALIDATION@
            }
        }
        var result = new ServiceSettings(copy);
        for (String key : copy.keySet()) {
            if (key.endsWith(".runtime.rpc.connection.bufferBytes") && result.number(key) < 262144) {
                throw new IllegalArgumentException("service RPC buffer must hold the bounded JSON envelope");
            }
        }
        for (String key : copy.keySet()) {
            for (var constraint : CONSTRAINTS) {
                if (key.endsWith("." + constraint.smaller())) {
                    String prefix = key.substring(0, key.length() - constraint.smaller().length());
                    int smaller = result.number(key), larger = result.number(prefix + constraint.larger());
                    if (constraint.strict() ? smaller >= larger : smaller > larger) {
                        throw new IllegalArgumentException("conflicting runtime budgets");
                    }
                }
            }
        }
        return result;
    }
    /** @return 不含凭据内容的配置文本；缺失键拒绝，不隐式使用默认值。 */
    public String text(final String key) {
        String value = values.get(key);
        if (value == null) throw new IllegalArgumentException("missing required configuration");
        return value;
    }
    /** @return 是否明确配置该键；未选传输不会因缺省值创建监听。 */
    public boolean has(final String key) { return values.containsKey(key); }
    /** 配置审查快照；不可变，不含token/口令，仅可能含外部凭据文件引用。 */
    public Map<String, String> snapshot() { return values; }
    /** @return 已验证整数参数。 */
    public int number(final String key) { return integer(text(key)); }
@BOOLEAN_ACCESS@
    private static int integer(final String value) {
        if (!value.matches("0|[1-9][0-9]{0,8}@SIGNED_INTEGER@")) throw new IllegalArgumentException("invalid integer configuration");
        return Integer.parseInt(value);
    }
    @UNIQUE_PROPERTIES_SCOPE@static final class UniqueProperties extends Properties {
        private static final long serialVersionUID = 1L;
        @Override public synchronized Object put(final Object key, final Object value) {
            if (containsKey(key)) throw new IllegalArgumentException("duplicate configuration key");
            return super.put(key, value);
        }
    }
}
''';

const _booleanAccess = r'''
    /** @return 已验证布尔参数；只接受 true 或 false。 */
    public boolean enabled(final String key) { return bool(text(key)); }
    private static boolean bool(final String value) {
        return switch (value) {
            case "true" -> true;
            case "false" -> false;
            default -> throw new IllegalArgumentException("invalid boolean configuration");
        };
    }''';

String serviceCredentialsJava({bool kcp = false}) => _credentials.replaceFirst(
    '@KCP_DIGEST_AUTH@', kcp ? _kcpDigestAuthentication : '');

const _kcpDigestAuthentication = r'''    /** 安全链已验证首帧格式并计算摘要；不接收原始令牌。 */
    String subjectForDigest(final String digest) { return subjectsByHash.get(digest); }
''';

const _credentials = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;

/** 外部凭据文件只保存强随机 token 的 SHA-256；读取在监听前完成，不记录 token/主体/路径。 @author zn */
public final class ServiceCredentials {
    private final Map<String, String> subjectsByHash;
    private ServiceCredentials(final Map<String, String> subjectsByHash) { this.subjectsByHash = Map.copyOf(subjectsByHash); }
    /** 文件每行 subject TAB sha256；主体唯一，最多limit行，不允许默认凭据。 */
    public static ServiceCredentials load(final String file, final int limit) throws IOException {
        if (limit < 1) throw new IllegalArgumentException("invalid credential limit");
        if (file.isBlank()) throw new IllegalArgumentException("external credentials file required");
        Path path = Path.of(file);
        int byteLimit = (int) Math.min(1_048_576L, limit * 200L);
        if (Files.size(path) > byteLimit) throw new IllegalArgumentException("credential budget exceeded");
        byte[] bytes;
        try (var input = Files.newInputStream(path)) {
            bytes = ServiceSettings.readExternalInput(input, byteLimit, "credential budget exceeded");
        }
        String contents = StandardCharsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(bytes)).toString();
        var mappings = new LinkedHashMap<String, String>();
        var subjects = new java.util.HashSet<String>();
        for (String line : contents.lines().toList()) {
            String[] fields = line.split("\t", -1);
            if (fields.length != 2 || !fields[0].matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}")
                    || !fields[1].matches("[0-9a-f]{64}") || !subjects.add(fields[0])
                    || mappings.putIfAbsent(fields[1], fields[0]) != null || mappings.size() > limit) {
                throw new IllegalArgumentException("invalid external credentials");
            }
        }
        if (mappings.isEmpty()) throw new IllegalArgumentException("empty credentials");
        return new ServiceCredentials(mappings);
    }
    /** 校验 token 并返回可信主体；未知令牌不回显，格式要求至少256bit随机值的base64url表示。 */
    public String authenticate(final String token) {
        if (token == null || !token.matches("[A-Za-z0-9_-]{43,128}")) throw new IllegalArgumentException("AUTHENTICATION_FAILED");
        String subject = subjectsByHash.get(hash(token));
        if (subject == null) throw new IllegalArgumentException("AUTHENTICATION_FAILED");
        return subject;
    }
@KCP_DIGEST_AUTH@    /** @return 不可变主体集合；仅供组合根预分配私有主题。 */
    public Set<String> subjects() { return Set.copyOf(subjectsByHash.values()); }
    /** 主体映射为不暴露身份的主题名；哈希不是认证替代。 */
    public static String topic(final String subject) { return "user." + hash(subject); }
    private static String hash(final String text) {
        try { return HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(text.getBytes(StandardCharsets.UTF_8))); }
        catch (NoSuchAlgorithmException failure) { throw new IllegalStateException("SHA-256 unavailable", failure); }
    }
}
''';

const serviceJsonJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonArray;
import com.google.gson.JsonPrimitive;
import com.google.gson.JsonNull;
import com.google.gson.stream.JsonReader;
import com.google.gson.stream.JsonToken;
import com.google.gson.Strictness;
import java.io.IOException;
import java.io.StringReader;

/** 小型协议边界：拒绝重复键、深层输入、尾随内容和非对象；异常不含用户载荷。 @author zn */
public final class ServiceJson {
    /** JSON文本互通边界；不是可用0关闭的运行预算。所有响应页与帧复用此值。 */
    public static final int TEXT_BYTES = 131072;
    private ServiceJson() { }
    /** @return 独立JSON对象，最多128KiB/16层；调用方另行验证操作字段。 */
    public static JsonObject parse(final String text) {
        if (text == null || utf8Bytes(text) > TEXT_BYTES) {
            throw new IllegalArgumentException("INVALID_REQUEST");
        }
        try (var reader = new JsonReader(new StringReader(text))) {
            reader.setStrictness(Strictness.STRICT);
            var value = read(reader, 0);
            if (!value.isJsonObject() || reader.peek() != JsonToken.END_DOCUMENT) throw new IllegalArgumentException("INVALID_REQUEST");
            return value.getAsJsonObject();
        } catch (IOException | NumberFormatException failure) { throw new IllegalArgumentException("INVALID_REQUEST"); }
    }
    private static JsonElement read(final JsonReader reader, final int depth) throws IOException {
        if (depth > 16) throw new IllegalArgumentException("INVALID_REQUEST");
        return switch (reader.peek()) {
            case BEGIN_OBJECT -> {
                var result = new JsonObject(); reader.beginObject();
                while (reader.hasNext()) {
                    String key = unicode(reader.nextName());
                    if (result.has(key)) throw new IllegalArgumentException("INVALID_REQUEST");
                    result.add(key, read(reader, depth + 1));
                }
                reader.endObject(); yield result;
            }
            case BEGIN_ARRAY -> {
                var result = new JsonArray(); reader.beginArray();
                while (reader.hasNext()) result.add(read(reader, depth + 1));
                reader.endArray(); yield result;
            }
            case STRING -> new JsonPrimitive(unicode(reader.nextString()));
            case NUMBER -> new JsonPrimitive(new java.math.BigDecimal(reader.nextString()));
            case BOOLEAN -> new JsonPrimitive(reader.nextBoolean());
            case NULL -> { reader.nextNull(); yield JsonNull.INSTANCE; }
            default -> throw new IllegalArgumentException("INVALID_REQUEST");
        };
    }
    /** 要求字符串，禁止把数字或对象强制转换为身份/操作。 */
    public static String string(final JsonObject value, final String key) {
        var field = value.get(key);
        if (field == null || !field.isJsonPrimitive() || !field.getAsJsonPrimitive().isString()) throw new IllegalArgumentException("INVALID_REQUEST");
        return field.getAsString();
    }
    /** 精确协议字段，拒绝遗漏、未知字段及客户端额外提供的身份/权限属性。 */
    public static void keys(final JsonObject value, final java.util.Set<String> expected) {
        if (value == null || !value.keySet().equals(expected)) throw new IllegalArgumentException("INVALID_REQUEST");
    }
    /** 无符号十进制字符串，拒绝前导零、正负号、空白和溢出；范围含两端。 */
    public static long longValue(final JsonObject value, final String key, final long minimum, final long maximum) {
        if (minimum < 0 || maximum < minimum) throw new IllegalArgumentException("invalid protocol number range");
        String text = string(value, key);
        if (text.isEmpty() || text.length() > 19 || (text.length() > 1 && text.charAt(0) == '0')) {
            throw new IllegalArgumentException("INVALID_REQUEST");
        }
        for (int index = 0; index < text.length(); index++) {
            if (text.charAt(index) < '0' || text.charAt(index) > '9') throw new IllegalArgumentException("INVALID_REQUEST");
        }
        try {
            long number = Long.parseLong(text);
            if (number < minimum || number > maximum) throw new IllegalArgumentException("INVALID_REQUEST");
            return number;
        } catch (NumberFormatException failure) { throw new IllegalArgumentException("INVALID_REQUEST"); }
    }
    /** 实际JSON转义后的UTF-8大小；预算内精确，超限返回TEXT_BYTES+1。不分配编码字节数组。 */
    public static int encodedBytes(final JsonElement value) {
        if (value == null) throw new IllegalArgumentException("INVALID_JSON");
        return utf8Bytes(value.toString());
    }
    private static String unicode(final String text) {
        if (utf8Bytes(text) > TEXT_BYTES) throw new IllegalArgumentException("INVALID_REQUEST");
        return text;
    }
    /** 拒绝孤立代理字符，不能用UTF-8替换字符改变原始输入或误算响应字节。 */
    private static int utf8Bytes(final String text) {
        if (text.length() > TEXT_BYTES) return TEXT_BYTES + 1;
        int bytes = 0;
        for (int index = 0; index < text.length(); index++) {
            char value = text.charAt(index);
            if (Character.isHighSurrogate(value)) {
                if (++index == text.length() || !Character.isLowSurrogate(text.charAt(index))) throw new IllegalArgumentException("INVALID_UNICODE");
                bytes += 4;
            } else if (Character.isLowSurrogate(value)) throw new IllegalArgumentException("INVALID_UNICODE");
            else bytes += value < 128 ? 1 : value < 2048 ? 2 : 3;
            if (bytes > TEXT_BYTES) return TEXT_BYTES + 1;
        }
        return bytes;
    }
    /** 稳定错误码响应，不包含异常消息、token或请求。 */
    public static JsonObject error(final String code) { var out = new JsonObject(); out.addProperty("ok", false); out.addProperty("errorCode", code); return out; }
    /** 业务结果的明确成功信封。 */
    public static JsonObject success(final JsonElement value) { var out = new JsonObject(); out.addProperty("ok", true); out.add("result", value); return out; }
}
''';
