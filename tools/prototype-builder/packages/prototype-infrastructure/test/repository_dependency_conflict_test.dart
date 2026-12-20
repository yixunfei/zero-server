import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:prototype_infrastructure/src/repository_pom.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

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

  test('keeps application dependencies and plugins out of nested sections', () {
    const snapshot = RepositorySourceSnapshot([base], [], '{}');
    const pom = '''<project>
      <dependencyManagement><dependencies/></dependencyManagement>
      <dependencies/>
      <build><pluginManagement><plugins/></pluginManagement><plugins/></build>
      <profiles><profile><id>other</id><dependencies/></profile></profiles>
    </project>''';
    final result = withRepositoryDependencies(pom, snapshot,
        vendorPlugin: '<plugin><artifactId>vendor</artifactId></plugin>');
    final output = withGeneratedQualityProfile(result);
    final root = XmlDocument.parse(output).rootElement;
    final driverNode =
        root.getElement('dependencies')!.getElement('dependency')!;
    expect(driverNode.getElement('artifactId')!.innerText, 'driver');
    expect(driverNode.findAllElements('exclusion'), hasLength(2));
    expect(
        root.getElement('dependencyManagement')!.findAllElements('dependency'),
        isEmpty);
    final build = root.getElement('build')!;
    expect(build.getElement('plugins')!.findElements('plugin'), hasLength(1));
    expect(build.getElement('pluginManagement')!.findAllElements('plugin'),
        isEmpty);
    final profiles =
        root.findElements('profiles').single.findElements('profile');
    expect(profiles.map((p) => p.getElement('id')?.innerText),
        ['other', 'quality']);
    expect(profiles.first.findAllElements('dependency'), isEmpty);
    expect(() => withRepositoryDependencies(result, snapshot),
        throwsA(isA<ProjectGenerationException>()));
    expect(() => withGeneratedQualityProfile(output),
        throwsA(isA<ProjectGenerationException>()));
  });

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
    RepositoryDependency('example', 'driver', '1', 'driver.version',
        optional: true, exclusions: ['a:b', 'c:d']),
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
