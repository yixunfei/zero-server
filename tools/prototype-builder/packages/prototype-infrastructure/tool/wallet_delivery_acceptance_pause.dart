import 'account_wallet_acceptance_project.dart';
import 'account_wallet_acceptance_session.dart';
import 'network_acceptance_docker_fault.dart';

/// 已选择的publish故障边界；创建/认证发生在pause前，恢复finally完整等待。
/// 调用者拥有session、fault及材料保护；此方法不创建或删除topic/钱包意图。
Future<void> runWalletDeliveryKafkaPause({
  required AccountWalletSession session,
  required AccountWalletProject project,
  required Map<String, String> environment,
  required String fixtureClasspath,
  required NetworkDockerPauseFault fault,
}) async {
  await fault.validate();
  final child = await session.start(
      javaExecutable,
      [
        '-cp',
        fixtureClasspath,
        'group.zn.zero.outbox.kafka.WalletDeliverySafety',
        'pause-controlled'
      ],
      workingDirectory: project.root,
      environment: environment,
      purpose: 'warmed-publisher-exact-kafka-fault');
  await session.line(
      child, 'DELIVERY_PAUSE_READY publisher=authenticated-warmed');
  await fault.withPaused(() async {
    try {
      child.managed.process.stdin.writeln('dispatch');
      await child.managed.process.stdin.flush();
      await session.line(
          child, 'DELIVERY_PAUSE_UNKNOWN wallet=committed result=unknown');
    } on Object {
      if (session.cancelled) throw const NetworkDockerFaultCancelled();
      rethrow;
    }
  },
      actionTimeout: fault.timeout < const Duration(seconds: 30)
          ? fault.timeout
          : const Duration(seconds: 30));
  child.managed.process.stdin.writeln('recover');
  await child.managed.process.stdin.flush();
  await session.line(child,
      'DELIVERY_PAUSE_RECOVERED originalEvent=published walletReissued=false');
  requireAccountWallet(await session.finish(child) == 0,
      'warmed publisher did not close naturally after recovery');
}
