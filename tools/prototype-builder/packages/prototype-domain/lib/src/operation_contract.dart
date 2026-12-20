import 'models.dart';
import 'module_instance.dart';
import 'service_call_link.dart';

enum OperationFieldType { text, integer, boolean }

typedef OperationField = ({String name, OperationFieldType type});

/// 用户声明的一个请求响应操作。它独立于端口、传输和执行方式。
class OperationContract {
  static const kind = 'operationContract';
  static const diagnosticCode = 'OPERATION-CONTRACT-01';
  static final _identifier = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]{0,39}$');
  static final _errorCode = RegExp(r'^[A-Z][A-Z0-9_]{0,39}$');
  static const _fields = {
    'kind',
    'version',
    'operation',
    'semantics',
    'request',
    'response',
    'errors'
  };

  final BlueprintObject object;
  final int version;
  final String operation;
  final ServiceOperationSemantics semantics;
  final List<OperationField> request;
  final List<OperationField> response;
  final List<String> errors;

  const OperationContract._(this.object, this.version, this.operation,
      this.semantics, this.request, this.response, this.errors);

  String get id => object.id;

  /// 保留协议身份和版本，且与旧服务调用允许的操作 ID 不相交。
  String get wireOperation => '$id:$version:$operation';

  static bool isDeclared(BlueprintObject object) =>
      object.attributes['kind'] == kind;

  static OperationContract read(BlueprintObject object) {
    final attributes = object.attributes;
    final version = attributes['version'];
    final operation = attributes['operation'];
    final semantics = ServiceOperationSemantics.values
        .where((value) =>
            value != ServiceOperationSemantics.unspecified &&
            value.name == attributes['semantics'])
        .firstOrNull;
    if (!isDeclared(object) ||
        object.kind != 'protocol' ||
        object.scope != ScopeKind.project ||
        object.scopeRef != null ||
        object.refs.isNotEmpty ||
        !ModuleInstanceSpec.isValidId(object.id) ||
        object.id.length > 64 ||
        object.name.trim().isEmpty ||
        !attributes.keys.every(_fields.contains) ||
        version is! int ||
        version < 1 ||
        version > 65535 ||
        operation is! String ||
        _identifier.stringMatch(operation) != operation ||
        semantics == null) {
      throw const FormatException('操作契约需要唯一 ID、名称、版本（1–65535）、操作标识和明确的读写语义。');
    }
    final errors = attributes['errors'];
    if (errors is! List ||
        errors.length > 16 ||
        errors.toSet().length != errors.length ||
        errors.any((code) =>
            code is! String || _errorCode.stringMatch(code) != code)) {
      throw const FormatException('错误必须是不重复的大写错误码，最多 16 项。');
    }
    return OperationContract._(
      object,
      version,
      operation,
      semantics,
      _readFields(attributes['request'], '请求'),
      _readFields(attributes['response'], '响应'),
      List.unmodifiable(errors.cast<String>()),
    );
  }

  /// 请求、响应和消息载荷共用的字段名规则，供逐项编辑和完整契约读取使用。
  static bool isValidFieldName(String name) => _identifier.stringMatch(name) == name;

  static List<OperationField> _readFields(Object? value, String label) {
    if (value is! List || value.length > 16) {
      throw FormatException('$label需要字段列表，最多 16 项。');
    }
    final fields = <OperationField>[];
    final names = <String>{};
    for (final field in value) {
      if (field is! Map || field.length != 2) {
        throw FormatException('$label字段需要名称和类型。');
      }
      final name = field['name'];
      final type = OperationFieldType.values
          .where((type) => type.name == field['type'])
          .firstOrNull;
      if (name is! String ||
          !isValidFieldName(name) ||
          !names.add(name) ||
          type == null) {
        throw FormatException('$label字段需要不重复的 ASCII 标识和有效类型。');
      }
      fields.add((name: name, type: type));
    }
    return List.unmodifiable(fields);
  }
}

/// 独立版本化的单向消息载荷。路由和交付策略由端口关系声明。
class MessagePayloadContract {
  static const kind = 'messagePayloadContract';
  static const diagnosticCode = 'MESSAGE-PAYLOAD-01';
  static const _fields = {'kind', 'version', 'message', 'payload'};

  final BlueprintObject object;
  final int version;
  final String message;
  final List<OperationField> payload;

  const MessagePayloadContract._(
      this.object, this.version, this.message, this.payload);

  String get id => object.id;
  String get wireMessage => '$id:$version:$message';

  static bool isDeclared(BlueprintObject object) =>
      object.attributes['kind'] == kind;

  static MessagePayloadContract read(BlueprintObject object) {
    final attributes = object.attributes;
    final version = attributes['version'];
    final message = attributes['message'];
    if (!isDeclared(object) ||
        object.kind != 'protocol' ||
        object.scope != ScopeKind.project ||
        object.scopeRef != null ||
        object.refs.isNotEmpty ||
        !ModuleInstanceSpec.isValidId(object.id) ||
        object.id.length > 64 ||
        object.name.trim().isEmpty ||
        !attributes.keys.every(_fields.contains) ||
        version is! int ||
        version < 1 ||
        version > 65535 ||
        message is! String ||
        OperationContract._identifier.stringMatch(message) != message) {
      throw const FormatException('消息载荷需要唯一 ID、名称、版本（1–65535）和消息标识。');
    }
    return MessagePayloadContract._(object, version, message,
        OperationContract._readFields(attributes['payload'], '载荷'));
  }
}
