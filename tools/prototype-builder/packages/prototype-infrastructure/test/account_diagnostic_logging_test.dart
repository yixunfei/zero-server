import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:prototype_infrastructure/src/generated_diagnostic_logging.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

import '../tool/acceptance_portfolio_cases.dart';

class _Capture implements ProjectWriterPort {
  GeneratedProject? project;
  @override
  Future<ProjectWriteReport> write(String root, GeneratedProject value) async {
    project = value;
    return ProjectWriteReport(outputDirectory: root);
  }
}

void main() {
  test(
      'all account families have one pinned diagnostic binding and coherent lock without composing it twice',
      () async {
    final repository = Directory('../../../..').absolute.path;
    final cases = acceptancePortfolioCases()
        .where((value) => value.profileId.startsWith('account-'))
        .toList();
    expect(cases, hasLength(7));
    for (final item in cases) {
      final writer = _Capture();
      await RepositoryGenerationService(writer: writer).generate(
          repositoryRoot: repository,
          outputDirectory:
              '${Directory.systemTemp.path}/account-logging-capture',
          blueprint: item.blueprint,
          catalog: builtInCatalog());
      final files = {
        for (final file in writer.project!.files) file.path: file.contents
      };
      final deps = XmlDocument.parse(files['pom.xml']!)
          .rootElement
          .getElement('dependencies')!
          .findElements('dependency')
          .where(
              (entry) => entry.getElement('groupId')?.innerText == 'org.slf4j')
          .toList();
      expect(
          deps
              .map((entry) => entry.getElement('artifactId')!.innerText)
              .toSet(),
          {'slf4j-api', 'slf4j-simple'},
          reason: item.profileId);
      expect(deps, hasLength(2), reason: item.profileId);
      expect(
          deps.every((entry) =>
              entry.getElement('version')?.innerText == '1.7.36' &&
              entry.getElement('scope')?.innerText == 'runtime'),
          isTrue);
      final lock =
          jsonDecode(files['verification/dependency-lock.json']!) as Map;
      expect(lock['runtimeDependencies'], diagnosticLoggingDependencies);
      expect(lock['source'], 'reports/repository-source.json');
      expect(lock['applicationVersions'], isNotEmpty);
      final logging = files['src/main/resources/simplelogger.properties']!;
      expect(
          logging, contains('org.slf4j.simpleLogger.defaultLogLevel=info\n'));
      expect(
          logging.contains('org.slf4j.simpleLogger.log.org.apache.kafka=warn'),
          item.profileId == 'account-wallet-outbox-kafka-v1');
      if (!item.profileId.startsWith('account-room-')) {
        final report =
            jsonDecode(files['reports/account-diagnostics.json']!) as Map;
        expect(report['profile'], item.profileId);
        expect(report['diagnosticLogging'], diagnosticLoggingManifest);
        expect(report['runtimeDependencies'], diagnosticLoggingDependencies);
      }
    }
  });
}
