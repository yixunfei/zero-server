import 'module_instance.dart';

enum PortStateOperation {
  commit('提交原意图'),
  receipt('查询原结果');

  const PortStateOperation(this.label);
  final String label;
}

/// Explicit state contract for a request to the target role's authoritative domain.
class PortStateOwnerBinding {
  final String domainRef;
  final PortStateOperation operation;

  const PortStateOwnerBinding._(this.domainRef, this.operation);

  factory PortStateOwnerBinding.fromJson(Object? value) {
    if (value case {
      'domainRef': final String domain,
      'operation': final String operation,
    } when value.length == 2 && ModuleInstanceSpec.isValidId(domain)) {
      final selected = PortStateOperation.values
          .where((candidate) => candidate.name == operation)
          .firstOrNull;
      if (selected != null) return PortStateOwnerBinding._(domain, selected);
    }
    throw const FormatException('权威状态绑定需要唯一状态域和提交或原结果查询。');
  }

  Map<String, String> toJson() => {
        'domainRef': domainRef,
        'operation': operation.name,
      };
}
