import 'package:prototype_application/prototype_application.dart';
import 'network_handler_java.dart';
import 'network_handler_test_java.dart';

/// 两种组合共用业务接口、接线及契约测试；不取得运行时资源。
List<GeneratedProjectFile> networkHandlerFiles(
    List<String> transports, GeneratedProjectFile Function(String, String) file,
    {required bool diagnosticSelfTest}) {
  return [
    file('src/main/java/group/zn/zero/prototype/handler/GreetingService.java',
        greetingServiceJava),
    file('src/main/java/group/zn/zero/prototype/handler/GreetingProtocol.java',
        greetingProtocolJava),
    file('src/main/java/group/zn/zero/prototype/handler/GreetingHandler.java',
        greetingHandlerJava),
    file('src/main/java/group/zn/zero/prototype/handler/HandlerServer.java',
        handlerServerJava(transports)),
    file(
        'src/test/java/group/zn/zero/prototype/handler/HandlerContractTest.java',
        networkHandlerTestJava(diagnosticSelfTest: diagnosticSelfTest)),
  ];
}
