import 'models.dart';

/// 端点的传输保护选择；稳定标识与普通显示分离，不包含证书或密码。
enum ServiceEndpointSecurity {
  plaintext('仅本机明文', '只允许本机回环地址。身份验证不等于加密，不用于跨机器传输。'),
  tls('TLS 加密', '启动前提供外部证书和密码文件；客户端验证证书与目标名称，业务身份仍须验证。');

  const ServiceEndpointSecurity(this.label, this.description);
  final String label;
  final String description;

  /// 旧端点缺此字段保留回环明文；未知值和显式 null 不隐式降级。
  static ServiceEndpointSecurity read(BlueprintObject endpoint) {
    if (!endpoint.attributes.containsKey('security')) return plaintext;
    final matches =
        values.where((v) => v.name == endpoint.attributes['security']);
    if (matches.length != 1) {
      throw const FormatException('入口的传输保护选择无法识别，请重新选择；原输入保留。');
    }
    return matches.single;
  }

  /// 绑定必须是明确 IP 字面值或 localhost；不解析 DNS、区域标识或带括号 URL。
  bool acceptsAddress(String address) =>
      address == 'localhost' ||
      (this == plaintext
          ? address == '127.0.0.1' || address == '::1'
          : _ipBytes(address) != null);

  /// 可发布给客户端的具体 IP，拒绝通配、主机名和 IPv4 映射的全零地址。
  static bool discoverableAddress(String address) =>
      _ipBytes(address)?.any((byte) => byte != 0) ?? false;

  /// 将已校验的主机名或裸 IP 转为有效配置使用的写法，保留地址族。
  /// IPv6 采用 RFC 5952 的小写、最长零段优先及 IPv4 映射写法。
  static String canonicalHost(String host) {
    if (!host.contains(':')) return host.toLowerCase();
    final bytes = Uri.parseIPv6Address(host);
    if (_ipv4Mapped(bytes)) return '::ffff:${bytes.skip(12).join('.')}';
    final groups = [
      for (var offset = 0; offset < bytes.length; offset += 2)
        ((bytes[offset] << 8) | bytes[offset + 1]).toRadixString(16),
    ];
    var bestStart = 0;
    var bestLength = 1;
    var runLength = 0;
    for (var i = 0; i < groups.length; i++) {
      runLength = groups[i] == '0' ? runLength + 1 : 0;
      if (runLength > bestLength) {
        bestStart = i + 1 - runLength;
        bestLength = runLength;
      }
    }
    if (bestLength == 1) return groups.join(':');
    final prefix = groups.take(bestStart).join(':');
    final suffix = groups.skip(bestStart + bestLength).join(':');
    return '$prefix::$suffix';
  }

  /// 用于区分直连跨节点目标与回环地址，包含 IPv4 映射及 localhost 保留名称。
  static bool isLoopbackAddress(String address) {
    final host = address.toLowerCase();
    if (host == 'localhost' || host.endsWith('.localhost')) return true;
    final bytes = _ipBytes(address);
    if (bytes == null) return false;
    if (bytes.length == 4) return bytes.first == 127;
    return _ipv6Loopback(bytes);
  }

  /// 固定 TCP 监听的比较键。保留 localhost 供两种回环地址的重叠检查；
  /// 通配统一为 `::`，因为默认 Java 双栈监听可能覆盖两个地址族。
  /// 该键只参与比较，写回蓝图和生成配置时仍使用原地址。
  static String? listenerAddressKey(String address) {
    if (address == 'localhost') return address;
    final bytes = _ipBytes(address);
    if (bytes == null) return null;
    if (bytes.every((byte) => byte == 0)) return '::';
    if (bytes.length == 4) return bytes.join('.');
    if (_ipv6Loopback(bytes)) return '::1';
    return bytes.join(':');
  }

  static bool _ipv6Loopback(List<int> bytes) =>
      bytes.last == 1 && bytes.take(15).every((byte) => byte == 0);

  static bool _ipv4Mapped(List<int> bytes) =>
      bytes[10] == 255 &&
      bytes[11] == 255 &&
      bytes.take(10).every((byte) => byte == 0);

  static List<int>? _ipBytes(String address) {
    if (address.isEmpty ||
        address.contains('%') ||
        address.contains('[') ||
        address.contains(']')) return null;
    try {
      if (!address.contains(':')) return Uri.parseIPv4Address(address);
      final bytes = Uri.parseIPv6Address(address);
      return _ipv4Mapped(bytes) ? bytes.sublist(12) : bytes;
    } on FormatException {
      return null;
    }
  }
}
