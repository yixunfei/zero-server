import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

void main() {
  test(
      'real source closure and ownership cover all fifteen transport combinations',
      () async {
    final root = Directory('../../../..').absolute.path;
    for (final transports in [
      ['tcp'],
      ['websocket'],
      ['tcp', 'websocket'],
      ['udp'],
      ['tcp', 'udp'],
      ['websocket', 'udp'],
      ['tcp', 'websocket', 'udp'],
      ['kcp'],
      ['tcp', 'kcp'],
      ['websocket', 'kcp'],
      ['udp', 'kcp'],
      ['tcp', 'websocket', 'kcp'],
      ['tcp', 'udp', 'kcp'],
      ['websocket', 'udp', 'kcp'],
      ['tcp', 'websocket', 'udp', 'kcp']
    ]) {
      final writer = _Writer();
      final blueprint = const NetworkProbeRequirementUseCase().apply(
          const BlueprintDocument(
              project: ProjectSpec(id: 'probe', name: 'Probe')),
          transports);
      await RepositoryGenerationService(writer: writer).generate(
          repositoryRoot: root,
          outputDirectory: '${Directory.systemTemp.path}/zero-network-unit',
          blueprint: blueprint,
          catalog: builtInCatalog());
      final project = writer.project!;
      final files = {for (final f in project.files) f.path: f.contents};
      expect(project.profileId, networkProbeProfileId);
      expect(
          files.keys.any((p) => p.contains('vendor/zero-net-probe/')), isTrue);
      expect(files.keys.any((p) => p.contains('vendor/zero-protocol-json/')),
          isTrue);
      expect(files.keys.any((p) => p.contains('vendor/zero-data')), isFalse);
      expect(files['pom.xml'],
          isNot(contains('<artifactId>zero-net-probe</artifactId>')));
      expect(
          files['src/main/java/group/zn/zero/prototype/NetworkProbeMain.java'],
          contains(
              'Map.of(${transports.map((t) => 'ProbeTransport.${t.toUpperCase()}, 0').join(', ')})'));
      final report = jsonDecode(files['reports/network-implementation.json']!);
      expect(report['transports'], transports);
      final hasHandler = transports.any((t) => t == 'tcp' || t == 'websocket');
      expect(
          files.containsKey(
              'src/main/java/group/zn/zero/prototype/handler/HandlerServer.java'),
          hasHandler);
      expect(report.containsKey('businessExample'), hasHandler);
      expect(files['pom.xml']!.contains('<id>quality</id>'),
          transports.every((t) => t == 'tcp' || t == 'websocket'));
      if (hasHandler) {
        expect(report['businessExample']['inFlight'], 64);
        expect(report['businessExample']['transports'],
            transports.where((t) => t == 'tcp' || t == 'websocket').toList());
      }

      if (transports.contains('udp')) {
        expect(report['udp']['datagramBytes'], 1200);
        expect(report['udp']['inFlight'], 64);
      } else {
        expect(report.containsKey('udp'), isFalse);
      }
      if (transports.contains('kcp')) {
        expect(report['kcp']['controlConnections'], 64);
        expect(files['tools/init-probe-security.ps1'],
            contains('RandomNumberGenerator'));
        expect(files['tools/init-probe-security.ps1'],
            contains('SetAccessRuleProtection'));
        final kcp = XmlDocument.parse(files['pom.xml']!)
            .findAllElements('dependency')
            .singleWhere(
                (d) => d.getElement('artifactId')?.innerText == 'kcp-base');
        expect(
            kcp.findAllElements('exclusion').map((e) =>
                "${e.getElement('groupId')!.innerText}:${e.getElement('artifactId')!.innerText}"),
            unorderedEquals(['io.netty:*', 'org.slf4j:*', 'org.jctools:*']));
        expect(report['kcp']['secretEnvironmentNames'],
            contains('ZERO_PROBE_TOKEN_FILE'));
        expect(report['kcp']['protection'], 'ChaCha20-Poly1305');
      }
      expect(report['gaps'], isNot(contains('UDP/KCP')));
      final ownership =
          jsonDecode(files['reports/file-ownership.json']!)['files'] as List;
      expect(ownership.map((item) => item['path']).toSet(),
          files.keys.where((p) => p != 'reports/file-ownership.json').toSet());
      final bound = jsonDecode(files['blueprint.json']!);
      expect(bound['bindings'][0]['moduleId'], 'zero-net-probe');
      expect(bound['composition']['contracts'][0]['failurePolicy']['recovery'],
          'not-supported');
    }
  });

  test('transport switches remove business example and preserve user extension',
      () async {
    final output =
        await Directory.systemTemp.createTemp('zero-network-switch-');
    addTearDown(() => output.delete(recursive: true));
    Future<void> generate(List<String> transports) =>
        RepositoryGenerationService().generate(
            repositoryRoot: Directory('../../../..').absolute.path,
            outputDirectory: output.path,
            blueprint: const NetworkProbeRequirementUseCase().apply(
                const BlueprintDocument(
                    project: ProjectSpec(id: 'switch', name: 'Switch')),
                transports),
            catalog: builtInCatalog());
    final user = File('${output.path}/src/main/java/example/MyGreeting.java');
    await user.parent.create(recursive: true);
    await user.writeAsString('user owned');
    for (final selected in [
      ['tcp'],
      ['tcp', 'websocket'],
      ['udp'],
      ['websocket']
    ]) {
      await generate(selected);
      final hasHandler = !selected.contains('udp');
      expect(
          await File(
                  '${output.path}/src/main/java/group/zn/zero/prototype/handler/HandlerServer.java')
              .exists(),
          hasHandler);
      expect(
          await File(
                  '${output.path}/src/test/java/group/zn/zero/prototype/handler/HandlerContractTest.java')
              .exists(),
          hasHandler);
      expect(
          await File('${output.path}/config/pmd/zero-pmd-ruleset.xml').exists(),
          hasHandler);
      expect(await user.readAsString(), 'user owned');
      final manifest = jsonDecode(
          await File('${output.path}/reports/network-implementation.json')
              .readAsString());
      expect(manifest['transports'], selected);
    }
    final managed = File(
        '${output.path}/src/main/java/group/zn/zero/prototype/handler/GreetingService.java');
    await managed.writeAsString('modified managed interface');
    await expectLater(
        generate(['udp']), throwsA(isA<ProjectGenerationException>()));
    expect(await managed.readAsString(), 'modified managed interface');
    expect(await user.readAsString(), 'user owned');
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('unsupported transport never reaches writer', () async {
    final writer = _Writer();
    final blueprint = const NetworkProbeRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'probe', name: 'Probe')),
        ['quic']);
    await expectLater(
        RepositoryGenerationService(writer: writer).generate(
            repositoryRoot: Directory('../../../..').absolute.path,
            outputDirectory:
                '${Directory.systemTemp.path}/zero-network-invalid',
            blueprint: blueprint,
            catalog: builtInCatalog()),
        throwsA(isA<ProjectGenerationException>()));
    expect(writer.project, isNull);
  });
}

class _Writer implements ProjectWriterPort {
  GeneratedProject? project;
  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}
