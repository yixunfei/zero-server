import 'dart:io';
import 'package:prototype_infrastructure/src/service_runtime_network_java.dart';
import 'package:prototype_infrastructure/src/service_runtime_support_java.dart';
import 'service_subscription_authorization_fixture_java.dart';

/// 显式生成受控传输外壳fixture；不调用Maven、不启动端口，不代表真实Netty验收。
Future<void> main(List<String> args) async {
  if (args.length != 2) {
    throw ArgumentError('usage: <repository-root> <new-output-directory>');
  }
  final root = Directory(args[0]).absolute;
  final output = Directory(args[1]).absolute;
  if (!File('${root.path}/zero-net/pom.xml').existsSync()) {
    throw ArgumentError('repository missing');
  }
  if (output.existsSync()) throw StateError('refuse existing output');
  final files = <String, String>{
    'group/zn/zero/prototype/ServiceNetwork.java': serviceNetworkJava(true),
    'group/zn/zero/prototype/ServiceProtocol.java': serviceProtocolJava,
    'group/zn/zero/prototype/ServiceJson.java': serviceJsonJava,
    ...subscriptionAuthorizationFixtureJava,
  };
  for (final entry in files.entries) {
    final file = File('${output.path}/sources/${entry.key}');
    await file.parent.create(recursive: true);
    await file.writeAsString(entry.value);
  }
  for (final entry in {
    'zero-net': [
      'group/zn/zero/net/BoundedFrameHandler.java',
      'group/zn/zero/net/ServerFrameHandler.java',
      'group/zn/zero/net/RequestDeadline.java',
      'group/zn/zero/net/ServerOptions.java',
      'group/zn/zero/net/NetworkTuning.java',
      'group/zn/zero/net/error/NetErrorCode.java',
      'group/zn/zero/net/ConnectionInitialization.java',
      'group/zn/zero/net/netty/NettyInitializationOptions.java',
      'group/zn/zero/net/netty/NettyPartialReadOptions.java',
      'group/zn/zero/net/netty/NettyOutboundPolicy.java',
      'group/zn/zero/net/netty/OutboundBudget.java',
      'group/zn/zero/net/netty/NettyConnectionAdmission.java',
    ],
    'zero-runtime-bootstrap': [
      'group/zn/zero/runtime/bootstrap/ZeroRuntimeExecutors.java',
      'group/zn/zero/runtime/bootstrap/ExecutorShutdown.java',
    ],
    'zero-state-sync': [
      'group/zn/zero/statesync/BoundedTopicSnapshots.java',
      'group/zn/zero/statesync/TopicSnapshot.java',
      'group/zn/zero/statesync/TopicSnapshotException.java',
    ],
  }.entries) {
    for (final relative in entry.value) {
      final source = File('${root.path}/${entry.key}/src/main/java/$relative');
      final target = File('${output.path}/sources/$relative');
      await target.parent.create(recursive: true);
      await source.copy(target.path);
    }
  }
  // 无推送版本也须编译；独立目录避免同名类互相掩盖。
  final plain = File(
      '${output.path}/without-push/group/zn/zero/prototype/ServiceNetwork.java');
  await plain.parent.create(recursive: true);
  await plain.writeAsString(serviceNetworkJava(false));
  stdout.writeln('CONTROLLED_TRANSPORT_FIXTURE_PREPARED networkPorts=false');
}
