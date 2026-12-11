import 'package:prototype_domain/prototype_domain.dart';

/// 通用组合计划只知道“契约尚无绑定”；精确运行方案的来源阶段由审查解释补充。
/// 输出与既有计划JSON相同，不声明provider已实现、已核验或已运行。
GapTask unboundProviderGapFor(CapabilityContract contract) => GapTask(
      id: 'gap.${contract.id}',
      contractRef: contract.id,
      title: '为 ${contract.id} 提供实现绑定',
      reason: '当前目录尚未绑定对应的实现、模块或模板；业务契约会保留在计划中，但目前无法生成可运行代码。',
      prerequisites: [contract.requirementRef],
    );

/// 只识别本工厂产生的完整规范记录；自定义reason/status/前置不得被来源提示遮盖。
bool isUnboundProviderGapFor(GapTask gap, CapabilityContract contract) {
  final expected = unboundProviderGapFor(contract);
  return gap.id == expected.id &&
      gap.contractRef == expected.contractRef &&
      gap.title == expected.title &&
      gap.reason == expected.reason &&
      gap.status == expected.status &&
      gap.prerequisites.length == 1 &&
      gap.prerequisites.single == contract.requirementRef;
}
