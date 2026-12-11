import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 使用跨模块共享驱动的真实装配形状，验证版本和排除规则不会被覆盖。
void main() {
  const driver = RepositoryDependency(
      'example', 'driver', '1', 'driver.version',
      exclusions: ['a:b', 'c:d']);
  const base =
      RepositoryModule('zero-base', [], externalDependencies: [driver]);
  const equivalent = RepositoryDependency(
      'example', 'driver', '1', 'driver.version',
      exclusions: ['c:d', 'a:b']);

  test(
      'equivalent shared drivers preserve first declaration and immutable output',
      () {
    const snapshot = RepositorySourceSnapshot([
      base,
      RepositoryModule('zero-feature', ['zero-base'],
          externalDependencies: [equivalent]),
    ], [], '{}');
    expect(snapshot.externalDependencies, [driver]);
    expect(driver.exclusions, ['a:b', 'c:d']);
    expect(() => snapshot.externalDependencies.clear(), throwsUnsupportedError);
  });

  for (final conflict in const [
    RepositoryDependency('example', 'driver', '2', 'driver.version',
        exclusions: ['a:b', 'c:d']),
    RepositoryDependency('example', 'driver', '1', 'other.version',
        exclusions: ['a:b', 'c:d']),
    RepositoryDependency('example', 'driver', '1', 'driver.version',
        exclusions: ['a:b']),
  ]) {
    final feature = RepositoryModule('zero-feature', ['zero-base'],
        externalDependencies: [conflict]);
    test(
        'conflict ${conflict.toJson()} is rejected by snapshot and loader before IO',
        () async {
      final expected = isA<ProjectGenerationException>()
          .having((e) => e.message, 'coordinate', contains('example:driver'))
          .having((e) => e.message, 'owner', contains('zero-feature'));
      final snapshot = RepositorySourceSnapshot([base, feature], [], '{}');
      expect(() => snapshot.externalDependencies, throwsA(expected));
      await expectLater(
          RepositorySourceLoader(modules: [base, feature])
              .load('unread-source-fixture', selected: ['zero-feature']),
          throwsA(expected));
    });
  }

  test(
      'different coordinates remain independent even with the same artifact name',
      () {
    const other = RepositoryDependency('other', 'driver', '2', 'other.version');
    const snapshot = RepositorySourceSnapshot([
      base,
      RepositoryModule('zero-feature', [], externalDependencies: [other]),
    ], [], '{}');
    expect(snapshot.externalDependencies, [driver, other]);
  });
}
