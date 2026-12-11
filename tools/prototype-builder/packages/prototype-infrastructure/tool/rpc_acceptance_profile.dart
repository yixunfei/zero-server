import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'network_acceptance_config.dart';

/// 独立查询的两个精确profile；仅入口参数/监控不同，场景和运行资源不另复制。
class RpcAcceptanceProfile {
  final String id;
  final String mainClass;
  final String errorMarker;
  final bool monitor;
  const RpcAcceptanceProfile(this.id, this.mainClass, this.errorMarker,
      {this.monitor = false});

  String get implementationReport => monitor
      ? 'reports/rpc-monitor-implementation.json'
      : 'reports/rpc-implementation.json';

  static RpcAcceptanceProfile resolve(String id, BlueprintDocument blueprint) {
    final profile = switch (id) {
      rpcQueryProfileId => const RpcAcceptanceProfile(rpcQueryProfileId,
          'group.zn.zero.prototype.RpcQueryMain', 'QUERY_FAILED'),
      rpcMonitorProfileId => const RpcAcceptanceProfile(rpcMonitorProfileId,
          'group.zn.zero.prototype.RpcMonitorMain', 'RPC_MONITOR_FAILED',
          monitor: true),
      _ =>
        throw const NetworkAcceptanceFailure('standalone RPC profile required')
    };
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final ready = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    if (!ready.ready || ready.profileId != id) {
      throw const NetworkAcceptanceFailure(
          'blueprint failed shared standalone RPC readiness');
    }
    return profile;
  }

  List<String> arguments(String role, {String? input}) =>
      [role, if (monitor) '0', if (input != null) input];
}
