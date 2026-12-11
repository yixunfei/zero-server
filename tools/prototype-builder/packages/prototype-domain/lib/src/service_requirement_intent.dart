import 'models.dart';
import 'runtime_boundary.dart';

/// Describes the user's intent, never implementation or acceptance completion.
enum ServiceRequirementMode { capabilityAcceptance, runtimeRule }

/// Field locations let callers report malformed association fields without guessing from messages.
class ServiceRequirementFormatException extends FormatException {
  final List<String> fields;
  ServiceRequirementFormatException(String message, Iterable<String> fields)
      : fields = List.unmodifiable(fields),
        super(message);
}

/// Typed view of RequirementNode.attributes; ownerRef remains the only service reference.
class ServiceRequirementIntent {
  static const attributeKey = 'serviceRequirement';
  final ServiceRequirementMode mode;
  final OnlineCapability capability;

  const ServiceRequirementIntent(
      {required this.mode, required this.capability});

  Map<String, dynamic> toJson() => {
        'mode': mode.name,
        'capability': capability.name,
      };

  /// Missing association stays unresolved. Unknown values never fall back to another capability.
  static ServiceRequirementIntent? read(RequirementNode node) {
    if (!node.attributes.containsKey(attributeKey)) return null;
    final raw = node.attributes[attributeKey];
    if (raw is! Map) {
      throw const FormatException('服务需求关联必须是对象。');
    }
    final modes = ServiceRequirementMode.values
        .where((value) => value.name == raw['mode']);
    final capabilities = OnlineCapability.values
        .where((value) => value.name == raw['capability']);
    final invalid = <String>{
      for (final key in raw.keys)
        if (key != 'mode' && key != 'capability') key.toString(),
      if (modes.length != 1) 'mode',
      if (capabilities.length != 1) 'capability',
    };
    if (invalid.isNotEmpty) {
      throw ServiceRequirementFormatException(
          '关联只允许明确的已知用途和能力；未知字段保留，不能静默忽略。', invalid);
    }
    return ServiceRequirementIntent(
        mode: modes.single, capability: capabilities.single);
  }
}
