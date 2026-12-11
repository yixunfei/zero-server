import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

RequirementNode input(Object? value) => RequirementNode(
    id: 'requirement.a',
    description: '业务意图',
    attributes: {ServiceRequirementIntent.attributeKey: value});

void main() {
  test('缺失关联不从已确认描述或旧垂直引用猜测能力', () {
    const node = RequirementNode(
        id: 'requirement.old',
        description: '聊天排行',
        decision: DecisionState.confirmed,
        attributes: {'verticalCapabilityRef': 'CAP.ROOM_LIFECYCLE'});
    expect(ServiceRequirementIntent.read(node), isNull);
    expect(node.attributes['verticalCapabilityRef'], 'CAP.ROOM_LIFECYCLE');
  });

  test('六能力和两类意图精确往返，仅记录意图不产生实现状态', () {
    for (final feature in OnlineCapability.values) {
      for (final mode in ServiceRequirementMode.values) {
        final original =
            ServiceRequirementIntent(mode: mode, capability: feature);
        final parsed = ServiceRequirementIntent.read(input(original.toJson()))!;
        expect(parsed.mode, mode);
        expect(parsed.capability, feature);
        expect(
            parsed.toJson(), {'mode': mode.name, 'capability': feature.name});
      }
    }
  });

  test('畸形、缺字段、未知值与额外子键拒绝而非默认替换', () {
    for (final value in [
      null,
      [],
      'chat',
      {},
      {'mode': 'capabilityAcceptance'},
      {'mode': 'confirmed', 'capability': 'chat'},
      {'mode': 'capabilityAcceptance', 'capability': 'CAP.ROOM_LIFECYCLE'},
      {'mode': 'capabilityAcceptance', 'capability': 1},
      {'mode': 'capabilityAcceptance', 'capability': 'chat', 'passed': true}
    ]) {
      expect(() => ServiceRequirementIntent.read(input(value)),
          throwsFormatException);
    }
  });

  test('所有非法子字段位置明确且异常列表不可变', () {
    try {
      ServiceRequirementIntent.read(input(
          {'mode': 'unknown', 'capability': 'unknown', 'implemented': true}));
      fail('must reject');
    } on ServiceRequirementFormatException catch (failure) {
      expect(
          failure.fields, containsAll(['mode', 'capability', 'implemented']));
      expect(() => failure.fields.clear(), throwsUnsupportedError);
    }
  });
}
