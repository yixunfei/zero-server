import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'network_acceptance_config.dart';
import 'rpc_acceptance_config.dart';

/// 双角色只读专项设置；沿用S6的外部材料/故障目标格式，不接受秘密或任意命令。
class NetworkRpcAcceptanceSettings {
  final RpcAcceptanceConfig rpc;
  final String? providerConfigRoot;
  final String? callerConfigRoot;
  final NetworkRpcUserScenario? user;
  const NetworkRpcAcceptanceSettings(this.rpc,
      {this.providerConfigRoot, this.callerConfigRoot, this.user});

  static Future<NetworkRpcAcceptanceSettings> load(String file) async {
    final json = jsonDecode(await readNetworkText(file, 65536));
    if (json is! Map<String, dynamic>) {
      throw const NetworkAcceptanceFailure('settings must be an object');
    }
    return NetworkRpcAcceptanceSettings.fromJson(json);
  }

  factory NetworkRpcAcceptanceSettings.fromJson(Map<String, dynamic> json) {
    final common = Map<String, dynamic>.from(json);
    final provider = common.remove('providerConfigRoot');
    final caller = common.remove('callerConfigRoot');
    final user = common.remove('user');
    return NetworkRpcAcceptanceSettings(RpcAcceptanceConfig.fromJson(common),
        providerConfigRoot:
            provider == null ? null : absoluteNetworkPath(provider),
        callerConfigRoot: caller == null ? null : absoluteNetworkPath(caller),
        user: user == null ? null : NetworkRpcUserScenario.fromJson(user));
  }
}

/// 可选双端用户Main按默认role/CSV/monitor参数契约启动；不接受额外JVM或shell参数。
class NetworkRpcUserScenario {
  final String providerMainClass;
  final String callerMainClass;
  final String request;
  final String expectedResponse;
  final String? controlledResponsePrefix;
  const NetworkRpcUserScenario(this.providerMainClass, this.callerMainClass,
      this.request, this.expectedResponse,
      {this.controlledResponsePrefix});

  factory NetworkRpcUserScenario.fromJson(Object? value) {
    const keys = {
      'providerMainClass',
      'callerMainClass',
      'request',
      'expectedResponse',
      'controlled'
    };
    if (value is! Map ||
        value.keys.toSet().difference(keys).isNotEmpty ||
        !value.keys.toSet().containsAll(keys.difference({'controlled'}))) {
      throw const NetworkAcceptanceFailure('invalid user scenario fields');
    }
    final request = value['request'];
    final response = value['expectedResponse'];
    if (request is! String ||
        response is! String ||
        utf8.encode(request).length > 4093 ||
        utf8.encode(response).length > 4096) {
      throw const NetworkAcceptanceFailure(
          'user scenario exceeds business text budget');
    }
    final controlled = value['controlled'];
    String? prefix;
    if (controlled != null) {
      if (controlled is! Map ||
          controlled.length != 1 ||
          !controlled.containsKey('responsePrefix') ||
          controlled['responsePrefix'] is! String ||
          (controlled['responsePrefix'] as String).isEmpty ||
          utf8.encode(controlled['responsePrefix'] as String).length > 512 ||
          RegExp(r'[\r\n\x00]')
              .hasMatch(controlled['responsePrefix'] as String)) {
        throw const NetworkAcceptanceFailure(
            'invalid controlled user scenario');
      }
      prefix = controlled['responsePrefix'] as String;
      if (response != 'OK\n$prefix$request') {
        throw const NetworkAcceptanceFailure(
            'controlled user response prefix differs');
      }
    }
    return NetworkRpcUserScenario(
        networkUserMainClass(value['providerMainClass']) ??
            (throw const NetworkAcceptanceFailure(
                'provider user class required')),
        networkUserMainClass(value['callerMainClass']) ??
            (throw const NetworkAcceptanceFailure(
                'caller user class required')),
        request,
        response,
        controlledResponsePrefix: prefix);
  }
}

/// 变化点仅为所选能力与默认入口；四组合的准入仍使用应用层唯一规则。
class NetworkRpcAcceptanceProfile {
  final String id;
  final String mainClass;
  final List<String> transports;
  final bool config;
  final bool monitor;
  const NetworkRpcAcceptanceProfile(this.id, this.mainClass, this.transports,
      {this.config = false, this.monitor = false});

  static NetworkRpcAcceptanceProfile resolve(
      String id, BlueprintDocument blueprint) {
    final descriptor = _profiles[id];
    if (descriptor == null)
      throw const NetworkAcceptanceFailure('unsupported network RPC profile');
    final plan = const PrototypeComposer().compose(
        CompositionInput(blueprint: blueprint, catalog: builtInCatalog()));
    final ready = const GenerationReadinessUseCase()
        .check(blueprint: blueprint, plan: plan);
    if (!ready.ready || ready.profileId != id)
      throw const NetworkAcceptanceFailure(
          'blueprint failed shared RPC profile readiness');
    final selected = blueprint.requirements.nodes
        .where((node) => node.attributes['transports'] is List)
        .toList();
    if (selected.length != 1)
      throw const NetworkAcceptanceFailure(
          'one selected transport declaration required');
    final transports =
        (selected.single.attributes['transports'] as List).cast<String>();
    if (transports.isEmpty ||
        transports.any((t) => t != 'tcp' && t != 'websocket') ||
        transports.toSet().length != transports.length) {
      throw const NetworkAcceptanceFailure(
          'invalid business transport selection');
    }
    return NetworkRpcAcceptanceProfile(
        id, descriptor.mainClass, List.unmodifiable(transports),
        config: descriptor.config, monitor: descriptor.monitor);
  }

  List<String> arguments(String role, String configRoot,
          {int monitorPort = 0}) =>
      [role, if (config) configRoot, if (monitor) '$monitorPort'];
}

const _profiles = {
  networkRpcQueryProfileId: NetworkRpcAcceptanceProfile(
      networkRpcQueryProfileId,
      'group.zn.zero.prototype.NetworkRpcQueryMain', []),
  networkRpcMonitorProfileId: NetworkRpcAcceptanceProfile(
      networkRpcMonitorProfileId,
      'group.zn.zero.prototype.NetworkRpcMonitorMain',
      [],
      monitor: true),
  networkRpcConfigProfileId: NetworkRpcAcceptanceProfile(
      networkRpcConfigProfileId,
      'group.zn.zero.prototype.NetworkRpcConfigMain',
      [],
      config: true),
  networkRpcConfigMonitorProfileId: NetworkRpcAcceptanceProfile(
      networkRpcConfigMonitorProfileId,
      'group.zn.zero.prototype.NetworkRpcConfigMonitorMain',
      [],
      config: true,
      monitor: true),
};
