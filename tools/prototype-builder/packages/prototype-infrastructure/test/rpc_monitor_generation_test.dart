import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  const empty = BlueprintDocument(
      project: ProjectSpec(id: 'rpc-monitor', name: 'RPC monitor'));
  final schema = MonitorSchema.parse('{}');
  final combined = const RpcMonitorRequirementUseCase().apply(empty, schema);
  final rpc = const RpcQueryRequirementUseCase().apply(empty);
  final monitor = const MonitorRequirementUseCase().apply(empty, schema);
  final source = Directory('../../../..').absolute.path;
  test('real source, switching, user preservation and managed conflict',
      () async {
    final output = await Directory.systemTemp.createTemp('zero-rpc-monitor-');
    addTearDown(() => output.delete(recursive: true));
    Future<void> generate(BlueprintDocument b) =>
        RepositoryGenerationService().generate(
            repositoryRoot: source,
            outputDirectory: output.path,
            blueprint: b,
            catalog: builtInCatalog());
    await generate(combined);
    final user = File('${output.path}/src/main/java/example/Extension.java');
    await user.parent.create(recursive: true);
    await user
        .writeAsString('package example; public final class Extension {}');
    for (final b in [rpc, monitor, combined]) {
      await generate(b);
      expect(await user.readAsString(), contains('Extension'));
      expect(
          await File(
                  '${output.path}/src/main/java/group/zn/zero/prototype/RpcMonitorMain.java')
              .exists(),
          b == combined);
      expect(await File('${output.path}/observability/rules.yml').exists(),
          b != rpc);
    }
    final readme = File('${output.path}/README.md');
    await readme.writeAsString('user edit');
    await expectLater(
        generate(rpc), throwsA(isA<ProjectGenerationException>()));
    expect(await readme.readAsString(), 'user edit');
    expect(await user.exists(), isTrue);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
