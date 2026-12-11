import 'package:prototype_application/prototype_application.dart';
import 'foundation_files.dart';
import 'network_rpc_query_files.dart';
import 'network_rpc_monitor_java.dart';
import 'network_rpc_monitor_test_java.dart';
import 'rpc_monitor_java.dart';
import 'rpc_monitor_test_java.dart';
import 'monitor_java.dart';

/// 网络RPC与监控的共用有序贡献；来源归调用方，不创建运行时资源。
List<GeneratedProjectFile> networkRpcMonitorFiles(
        List<String> transports,
        MonitorSchema monitor,
        GeneratedProjectFile Function(String, String) file) =>
    [
      ...networkRpcQueryFiles(transports, (p, c) => file(p, c)),
      file('src/main/java/group/zn/zero/prototype/NetworkRpcMonitorMain.java',
          networkRpcMonitorMainJava),
      file(
          'src/main/java/group/zn/zero/prototype/RpcMonitorMain.java',
          rpcMonitorJava(monitor).replaceFirst('包内测试可注入生命周期边界；业务入口始终使用真实查询。',
              '包内会话装配；组合入口持有真实查询或网络查询会话，关闭顺序由本owner保证。')),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkRpcMonitorContractTest.java',
          networkRpcMonitorTestJava),
      file('src/test/java/group/zn/zero/prototype/RpcMonitorContractTest.java',
          rpcMonitorTest),
      file(
          'src/test/java/group/zn/zero/prototype/monitor/MonitorContractTest.java',
          monitorContractTest),
      file('monitor-schema.json', monitor.toText()),
      ...monitorCapabilityFiles(monitor, file),
    ];
