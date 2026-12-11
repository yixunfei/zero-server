import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

/// 捕获统一生成服务的文件交付，避免仅测试绕过来源和绑定的 renderer。
class _Writer implements ProjectWriterPort {
  /// 本次实际交付。
  GeneratedProject? project;

  @override
  Future<ProjectWriteReport> write(
      String outputDirectory, GeneratedProject project) async {
    this.project = project;
    return ProjectWriteReport(outputDirectory: outputDirectory);
  }
}

/// 无监控变体必须完整交付业务、质量门禁与验收，且不偷偷启用监控资源。
void main() {
  for (final config in [false, true]) {
    test('optional assembly generates without monitor config=$config',
        () async {
      final base = const AccountAccessRequirementUseCase().addTo(
          const RoomLifecycleRequirementUseCase().addTo(const BlueprintDocument(
              project: ProjectSpec(
                  id: 'optional-assembly', name: 'Optional assembly'))));
      final blueprint = const AccountRoomCompositionRequirementUseCase()
          .apply(base, config: config, monitoring: false);
      final writer = _Writer();
      await RepositoryGenerationService(writer: writer).generate(
          repositoryRoot: Directory('../../../..').absolute.path,
          outputDirectory: Directory.systemTemp.path + '/optional-assembly',
          blueprint: blueprint,
          catalog: builtInCatalog());
      final files = {for (final f in writer.project!.files) f.path: f.contents};
      expect(writer.project!.profileId,
          config ? accountRoomConfigProfileId : accountRoomCoreProfileId);
      expect(
          files.keys.any((p) =>
              p.startsWith('observability/') || p == 'monitor-schema.json'),
          isFalse);
      expect(files.keys.any((p) => p.contains('prototype/monitor/')), isFalse);
      expect(
          files.keys.any((p) => p.contains('zero-runtime-bootstrap')), config);
      final server =
          files['src/main/java/group/zn/zero/prototype/PrototypeServer.java']!;
      expect(server, isNot(contains('GameMonitor')));
      expect(server, isNot(contains('GameIngressMetrics')));
      expect(server, isNot(contains('ZERO_GAME_MONITOR')));
      expect(server, contains('void start(int port)'));
      expect(files['src/main/java/group/zn/zero/prototype/ServerEndpoint.java'],
          isNot(contains('metrics.')));
      expect(files.containsKey('config/roomrules.csv'), config);
      expect(files.containsKey('config-schema.json'), config);
      expect(server.contains('ZERO_GAME_CONFIG_ROOT'), config);
      expect(files['pom.xml'], contains('<id>quality</id>'));
      expect(files['README.md'], contains('监控未启用'));
      for (final report in [
        'contracts/identity-access.json',
        'configuration/runtime-profile.json',
        'reports/account-room-composition-manifest.json'
      ]) {
        final json = jsonDecode(files[report]!) as Map;
        expect(json.containsKey('monitor'), isFalse, reason: report);
        expect(json['closeOrder'] ?? [], isNot(contains('monitor')));
      }
      final client =
          jsonDecode(files['verification/minimal-protocol-client-plan.json']!)
              as Map;
      expect(
          (client['startupFailures'] as List)
              .any((v) => v.toString().startsWith('CONFIG_ERROR')),
          config);
      expect(client.toString(), isNot(contains('GAME_MONITOR_ERROR')));
      expect(
          files[
              'src/test/java/group/zn/zero/prototype/CompositionProcessProbe.java'],
          contains('server.start(port);'));
    });
  }
}
