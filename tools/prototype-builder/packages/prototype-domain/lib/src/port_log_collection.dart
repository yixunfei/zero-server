import 'resource_http_endpoint.dart';

/// Kafka source for the versioned structured log stream.
final class PortLogCollectionBinding {
  static const field = 'logCollectionBinding';
  static const kind = 'kafkaLogCollection';
  static final _identifier = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,248}$');

  final String topic;
  final String group;
  final int batchSize;

  PortLogCollectionBinding({required this.topic, required this.group,
    required this.batchSize}) {
    if (_identifier.stringMatch(topic) != topic ||
        _identifier.stringMatch(group) != group || group.length > 128) {
      throw const FormatException('日志主题和消费组需要有效的 Kafka 标识。');
    }
    if (batchSize < 1 || batchSize > 64) {
      throw const FormatException('每批日志需要 1–64 条。');
    }
  }

  String get label => 'Kafka 日志采集';

  factory PortLogCollectionBinding.fromJson(Object? input) {
    if (input case {'kind': kind, 'topic': final String topic,
        'group': final String group, 'batchSize': final int batchSize}
        when input.length == 4) {
      return PortLogCollectionBinding(topic: topic, group: group, batchSize: batchSize);
    }
    throw const FormatException('日志采集需要 Kafka 主题、消费组及批量上限。');
  }

  Map<String, Object> toJson() => {
    'kind': kind, 'topic': topic, 'group': group, 'batchSize': batchSize,
  };
}

final _clickHouseIdentifier = RegExp(r'^[a-z_][a-z0-9_]{0,62}$');

bool isClickHouseIdentifier(String value) =>
    _clickHouseIdentifier.stringMatch(value) == value;


/// Public destination of the generated ClickHouse log writer.
final class PortLogStorageBinding {
  static const field = 'logStorageBinding';
  static const kind = 'clickHouseLog';

  final String endpoint;
  final String database;
  final String table;
  final int writeTimeoutMillis;

  PortLogStorageBinding({required this.endpoint, required this.database,
    required this.table, required this.writeTimeoutMillis}) {
    if (!isResourceHttpEndpoint(endpoint)) {
      throw const FormatException('ClickHouse 需要无路径和凭据的 HTTPS 地址，HTTP 仅支持 127.0.0.1。');
    }
    if (!isClickHouseIdentifier(database) ||
        !isClickHouseIdentifier(table) || database == 'system') {
      throw const FormatException('请填写已预建的 ClickHouse 日志库与表。');
    }
    if (writeTimeoutMillis < 100 || writeTimeoutMillis > 30000) {
      throw const FormatException('日志写入期限需要 100–30000 毫秒。');
    }
  }

  String get label => 'ClickHouse 日志存储';

  factory PortLogStorageBinding.fromJson(Object? input) {
    if (input case {'kind': kind, 'endpoint': final String endpoint,
        'database': final String database, 'table': final String table,
        'writeTimeoutMillis': final int timeout} when input.length == 5) {
      return PortLogStorageBinding(endpoint: endpoint, database: database,
        table: table, writeTimeoutMillis: timeout);
    }
    throw const FormatException('日志存储需要 ClickHouse 地址、库、表及写入期限。');
  }

  Map<String, Object> toJson() => {
    'kind': kind, 'endpoint': endpoint, 'database': database, 'table': table,
    'writeTimeoutMillis': writeTimeoutMillis,
  };
}
