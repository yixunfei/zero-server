import 'package:prototype_domain/prototype_domain.dart';
import 'rpc_query_generation.dart';
import 'rpc_monitor_generation.dart';
import 'network_rpc_query_generation.dart';
import 'network_rpc_monitor_generation.dart';
import 'network_rpc_config_generation.dart';
import 'network_rpc_config_monitor_generation.dart';

/// 已接线的RPC组合根所声明的服务；不把仅存在目录选项当作实际消费者。
/// 配置解析器独立接受服务ID，自定义通信装配接通后复用同一参数合同。
Set<String> rpcRuntimeServiceIds(BlueprintDocument blueprint) => {
      if (usesRpcQuery(blueprint)) rpcQueryOwner.id,
      if (usesRpcMonitor(blueprint)) rpcMonitorOwner.id,
      if (usesNetworkRpcQuery(blueprint)) networkRpcQueryOwner.id,
      if (usesNetworkRpcMonitor(blueprint)) networkRpcMonitorOwner.id,
      if (usesNetworkRpcConfig(blueprint)) networkRpcConfigOwner.id,
      if (usesNetworkRpcConfigMonitor(blueprint))
        networkRpcConfigMonitorOwner.id,
    };
