import 'package:prototype_infrastructure/src/service_runtime_boss_java.dart';
import 'package:test/test.dart';

void main() {
  test(
      'Boss adapter exposes only protocol, authorized subscription and initial state helpers',
      () {
    final publicMethods = RegExp(
      r'public (?:static )?(?:JsonObject|String|Map<String, byte\[\]>) (\w+)\(',
    )
        .allMatches(serviceBossOperationsJava)
        .map((match) => match.group(1))
        .toSet();
    expect(publicMethods, {
      'execute',
      'subscriptionTopic',
      'topic',
      'snapshotJson',
      'initialSnapshots',
    });
    // 发布/关闭不能成为客户端绕过状态owner的公共入口。
    expect(
        serviceBossOperationsJava, isNot(contains('implements AutoCloseable')));
  });

  test(
      'adapter source uses the existing package and has no unresolved renderer slots',
      () {
    expect(
        serviceBossOperationsJava
            .startsWith('package group.zn.zero.prototype;'),
        isTrue);
    expect(
        RegExp(r'@[A-Z][A-Z_]+@').hasMatch(serviceBossOperationsJava), isFalse);
    expect(serviceBossOperationsJava, isNot(contains('RoomService')));
  });
}
