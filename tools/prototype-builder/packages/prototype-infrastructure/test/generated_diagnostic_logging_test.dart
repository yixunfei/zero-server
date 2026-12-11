import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_infrastructure/src/generated_diagnostic_logging.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

/// 日志贡献只修改应用根依赖并保留来源台账。
void main() {
  test('adds exactly two pinned runtime dependencies to application root', () {
    final result = withDiagnosticLogging('''<project>
<dependencyManagement><dependencies><dependency><artifactId>managed</artifactId></dependency></dependencies></dependencyManagement>
<dependencies><dependency><groupId>example</groupId><artifactId>driver</artifactId></dependency></dependencies>
</project>''');
    final project = XmlDocument.parse(result).rootElement;
    final entries =
        project.getElement('dependencies')!.findElements('dependency').toList();
    expect(entries.length, 3);
    for (final entry in entries.skip(1)) {
      expect(entry.getElement('version')!.innerText, diagnosticLoggingVersion);
      expect(entry.getElement('scope')!.innerText, 'runtime');
    }
    expect(
        project
            .getElement('dependencyManagement')!
            .findAllElements('dependency')
            .length,
        1);
  });

  test(
      'rejects missing application dependencies and duplicate logging contribution',
      () {
    expect(() => withDiagnosticLogging('<project/>'),
        throwsA(isA<ProjectGenerationException>()));
    final once = withDiagnosticLogging('<project><dependencies/></project>');
    expect(() => withDiagnosticLogging(once),
        throwsA(isA<ProjectGenerationException>()));
  });

  test('preserves source manifest and app versions in dependency lock', () {
    final lock = jsonDecode(withDiagnosticDependencyLock(jsonEncode({
      'source': 'reports/repository-source.json',
      'applicationVersions': {'netty': 'existing'},
      'externalDependencies': [],
    }))) as Map;
    expect(lock['source'], 'reports/repository-source.json');
    expect(lock['applicationVersions'], {'netty': 'existing'});
    expect(lock['runtimeDependencies'], diagnosticLoggingDependencies);
  });

  test('rejects reviewed alternative bindings before adding the simple binding',
      () {
    for (final coordinate in [
      ['ch.qos.logback', 'logback-classic'],
      ['org.apache.logging.log4j', 'log4j-slf4j-impl'],
      ['org.apache.logging.log4j', 'log4j-slf4j2-impl'],
    ]) {
      expect(
          () => withDiagnosticLogging('<project><dependencies><dependency>'
              '<groupId>${coordinate[0]}</groupId><artifactId>${coordinate[1]}</artifactId>'
              '<version>test</version></dependency></dependencies></project>'),
          throwsA(isA<ProjectGenerationException>()));
    }
  });
}
