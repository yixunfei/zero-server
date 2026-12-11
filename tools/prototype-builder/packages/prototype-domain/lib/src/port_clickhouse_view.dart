import 'port_log_collection.dart' show isClickHouseIdentifier;
import 'resource_http_endpoint.dart';

/// 已部署视图的只读查询契约。连接凭据从运行环境提供。
final class ClickHouseViewSelection {
  final String endpoint;
  final String database;
  final String name;
  final List<String> columns;
  final String keyColumn;
  final String keyType;
  final int rowLimit;
  final int timeoutMillis;
  final int maxInFlight;

  ClickHouseViewSelection({
    required this.endpoint,
    required this.database,
    required this.name,
    required Iterable<String> columns,
    required this.keyColumn,
    required this.keyType,
    required this.rowLimit,
    required this.timeoutMillis,
    required this.maxInFlight,
  }) : columns = List.unmodifiable(columns) {
    if (!isResourceHttpEndpoint(endpoint)) {
      throw const FormatException('ClickHouse 需要无路径和凭据的 HTTPS 地址，HTTP 仅支持 127.0.0.1。');
    }
    if (!isClickHouseIdentifier(database) || database == 'system' ||
        !isClickHouseIdentifier(name) || !isClickHouseIdentifier(keyColumn) ||
        this.columns.isEmpty || this.columns.length > 32 ||
        !this.columns.every(isClickHouseIdentifier) ||
        this.columns.toSet().length != this.columns.length) {
      throw const FormatException('请填写有效的库、视图、匹配列和 1–32 个不重复的投影列。');
    }
    if (!const {'String', 'UInt64'}.contains(keyType)) {
      throw const FormatException('匹配列类型需要 String 或 UInt64。');
    }
    if (rowLimit < 1 || rowLimit > 256 || timeoutMillis < 100 ||
        timeoutMillis > 10000 || maxInFlight < 1 || maxInFlight > 16) {
      throw const FormatException('查询上限需要 1–256 行、100–10000 毫秒和 1–16 个在途名额。');
    }
  }

  factory ClickHouseViewSelection.fromJson(Object? input) {
    if (input case {
      'endpoint': final String endpoint,
      'database': final String database,
      'name': final String name,
      'columns': final List columns,
      'keyColumn': final String keyColumn,
      'keyType': final String keyType,
      'rowLimit': final int rowLimit,
      'timeoutMillis': final int timeoutMillis,
      'maxInFlight': final int maxInFlight,
    } when input.length == 9 && columns.every((item) => item is String)) {
      return ClickHouseViewSelection(endpoint: endpoint, database: database, name: name,
          columns: columns.cast<String>(), keyColumn: keyColumn, keyType: keyType,
          rowLimit: rowLimit, timeoutMillis: timeoutMillis, maxInFlight: maxInFlight);
    }
    throw const FormatException('ClickHouse 资源关系需要完整的只读视图契约。');
  }

  Map<String, Object> toJson() => {
    'endpoint': endpoint, 'database': database, 'name': name, 'columns': columns,
    'keyColumn': keyColumn, 'keyType': keyType, 'rowLimit': rowLimit,
    'timeoutMillis': timeoutMillis, 'maxInFlight': maxInFlight,
  };
}
