import 'resource_http_endpoint.dart';

/// One Nacos configuration item supplies the whole CSV snapshot of a module.
final class NacosCsvSnapshotSelection {
  static final _scope = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,79}$');
  static final _dataId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,159}$');

  final String endpoint;
  final String namespaceId;
  final String groupName;
  final String dataId;
  final int timeoutMillis;

  NacosCsvSnapshotSelection({
    required this.endpoint,
    required this.namespaceId,
    required this.groupName,
    required this.dataId,
    required this.timeoutMillis,
  }) {
    if (!isResourceHttpEndpoint(endpoint)) {
      throw const FormatException('Nacos 配置端点需要含端口的 HTTPS 地址，HTTP 仅支持 127.0.0.1。');
    }
    if (_scope.stringMatch(namespaceId) != namespaceId ||
        _scope.stringMatch(groupName) != groupName ||
        _dataId.stringMatch(dataId) != dataId) {
      throw const FormatException('Nacos 配置需要明确的命名空间、组和 dataId。标识使用字母、数字、点、下划线或连字符。');
    }
    if (timeoutMillis < 100 || timeoutMillis > 10000) {
      throw const FormatException('Nacos 配置读取期限需要 100–10000 毫秒。');
    }
  }

  factory NacosCsvSnapshotSelection.fromJson(Object? input) {
    if (input case {
      'endpoint': final String endpoint,
      'namespaceId': final String namespaceId,
      'groupName': final String groupName,
      'dataId': final String dataId,
      'timeoutMillis': final int timeoutMillis,
    } when input.length == 5) {
      return NacosCsvSnapshotSelection(
        endpoint: endpoint,
        namespaceId: namespaceId,
        groupName: groupName,
        dataId: dataId,
        timeoutMillis: timeoutMillis,
      );
    }
    throw const FormatException('Nacos CSV 资源关系需要完整的配置项选择。');
  }

  Map<String, Object> toJson() => {
    'endpoint': endpoint,
    'namespaceId': namespaceId,
    'groupName': groupName,
    'dataId': dataId,
    'timeoutMillis': timeoutMillis,
  };
}
