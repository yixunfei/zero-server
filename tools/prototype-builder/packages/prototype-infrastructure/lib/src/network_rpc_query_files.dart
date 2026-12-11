import 'package:prototype_application/prototype_application.dart';
import 'generated_diagnostic_logging.dart';
import 'network_handler_java.dart';
import 'rpc_query_templates.dart';
import 'network_rpc_query_java.dart';
import 'network_rpc_query_test_java.dart';

/// 原网络RPC组合共用的有序文件贡献，不改变内容或资源行为。
List<GeneratedProjectFile> networkRpcQueryFiles(List<String> transports,
        GeneratedProjectFile Function(String, String) file) =>
    [
      file(
          'src/main/resources/simplelogger.properties',
          diagnosticLoggingProperties.replaceFirst(
              'defaultLogLevel=info', 'defaultLogLevel=warn')),
      file(
          'src/main/java/group/zn/zero/prototype/handler/GreetingProtocol.java',
          greetingProtocolJava),
      file(
          'src/main/java/group/zn/zero/prototype/handler/NetworkQueryHandler.java',
          networkQueryHandlerJava),
      file(
          'src/main/java/group/zn/zero/prototype/handler/QueryHandlerServer.java',
          queryHandlerServerJava(transports)),
      file('src/main/java/group/zn/zero/prototype/EchoQueryService.java',
          rpcQueryService),
      file('src/main/java/group/zn/zero/prototype/RpcQueryMain.java',
          rpcQueryMain),
      file('src/test/java/group/zn/zero/prototype/QueryContractTest.java',
          rpcQueryTest),
      file('src/main/java/group/zn/zero/prototype/NetworkRpcQueryMain.java',
          networkRpcQueryMainJava),
      file(
          'src/test/java/group/zn/zero/prototype/NetworkRpcQueryContractTest.java',
          networkRpcQueryTestJava),
      file('src/test/java/group/zn/zero/prototype/NetworkRpcLifecycleTest.java',
          networkRpcLifecycleTestJava),
    ];
