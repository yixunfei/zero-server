import 'package:prototype_domain/prototype_domain.dart';

String serviceRequirementModeLabel(ServiceRequirementMode mode) =>
    switch (mode) {
      ServiceRequirementMode.capabilityAcceptance => '记录已选能力与验收计划',
      ServiceRequirementMode.runtimeRule => '新增或改变运行规则',
    };

/// 只读展示事实：在线需求、文字需求与本地能力分别计数，不合成“总需求”。
/// 文字需求的 decision 不用于推断在线能力已确认或运行能力已完成。
class BlueprintRequirementSummary {
  final int? onlineCount;
  final bool invalidBoundary;
  final int textCount;
  final int confirmedTextCount;
  final int localKinds;
  final int localAssignments;
  final int invalidServices;

  const BlueprintRequirementSummary._({
    required this.onlineCount,
    required this.invalidBoundary,
    required this.textCount,
    required this.confirmedTextCount,
    required this.localKinds,
    required this.localAssignments,
    required this.invalidServices,
  });

  factory BlueprintRequirementSummary.fromBlueprint(
    BlueprintDocument blueprint,
  ) {
    int? onlineCount;
    var invalidBoundary = false;
    try {
      onlineCount = RuntimeBoundary.read(
        blueprint.extensions,
      )?.onlineCapabilities.length;
    } on FormatException {
      invalidBoundary = true;
    }
    final local = <OnlineCapability>{};
    var assignments = 0;
    var invalidServices = 0;
    for (final role in blueprint.architecture.roles) {
      try {
        final service = ServiceDesign.read(role);
        if (service != null && !service.remote) {
          local.addAll(service.features);
          assignments += service.features.length;
        }
      } on FormatException {
        invalidServices++;
      }
    }
    return BlueprintRequirementSummary._(
      onlineCount: onlineCount,
      invalidBoundary: invalidBoundary,
      textCount: blueprint.requirements.nodes.length,
      confirmedTextCount: blueprint.requirements.nodes
          .where((node) => node.decision == DecisionState.confirmed)
          .length,
      localKinds: local.length,
      localAssignments: assignments,
      invalidServices: invalidServices,
    );
  }

  String get online => invalidBoundary
      ? '待修正'
      : onlineCount == null
      ? '未声明'
      : '$onlineCount 项';
  String get text => '$textCount 条 · $confirmedTextCount 条已确认';
  String get local =>
      invalidServices == 0 ? '$localKinds 种' : '$localKinds 种 · 有待修正服务';
  String get explanation =>
      '在线需求：$online（来自运行边界）。\n'
      '文字需求：$text（仅统计需求意图与责任的确认，不代表实现或验收）。\n'
      '本地能力：$local，$localAssignments 项模块职责分配。\n'
      '能力选择与分配不表示来源已核验或运行已验收。';
}
