import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import '../tool/foundation_acceptance_runner.dart';

void main() {
  Future<ProcessResult> run(String project, String evidence,
          [String? seconds]) =>
      Process.run(Platform.resolvedExecutable, [
        'run',
        'tool/run_foundation_acceptance.dart',
        project,
        evidence,
        if (seconds != null) seconds
      ]);
  Future<Directory> temp() async {
    final d = await Directory.systemTemp.createTemp('foundation-cli-');
    addTearDown(() => d.delete(recursive: true));
    return d;
  }

  test('failed preflight preserves not-executed runtime and build evidence',
      () async {
    final d = await temp();
    final evidence = path.join(d.path, 'evidence');
    expect((await run(path.join(d.path, 'missing'), evidence)).exitCode, 1);
    final report = jsonDecode(
        await File(path.join(evidence, 'report.json')).readAsString());
    expect(report['status'], 'failed');
    expect(report['commands'], isEmpty);
    expect(report['checks']['ownership'], 'failed');
    expect(report['checks']['startup'], 'not-executed');
    expect(report['preconditions']['mavenMode'], 'not-executed');
    expect(report['preconditions']['quality'], 'not-assessed');
  });
  test(
      'existing evidence, contained evidence and invalid timeout are refused without writes',
      () async {
    final d = await temp();
    final project = await Directory(path.join(d.path, 'project')).create();
    final previous = File(path.join(d.path, 'report.json'));
    await previous.writeAsString('previous');
    expect((await run(project.path, d.path)).exitCode, 2);
    expect(await previous.readAsString(), 'previous');
    final inside = path.join(project.path, 'evidence');
    expect((await run(project.path, inside)).exitCode, 2);
    expect(await Directory(inside).exists(), isFalse);
    final outside = path.join(d.path, 'new-evidence');
    expect((await run(project.path, outside, '0')).exitCode, 2);
    expect(await Directory(outside).exists(), isFalse);
  });
  test(
      'actual generated project rejects missing build then managed edit before Java',
      () async {
    final d = await temp();
    final project = path.join(d.path, 'project');
    await RepositoryGenerationService().generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: project,
        blueprint: const ConfigMonitorRequirementUseCase().apply(
            const BlueprintDocument(
                project: ProjectSpec(id: 'test', name: 'Test')),
            ConfigCsvSchema.parse(configCsvExample),
            MonitorSchema.parse('{}')),
        catalog: builtInCatalog());
    final first = path.join(d.path, 'unbuilt');
    expect((await run(project, first)).exitCode, 1);
    final unbuilt =
        jsonDecode(await File(path.join(first, 'report.json')).readAsString());
    expect(unbuilt['checks']['ownership'], 'passed');
    expect(unbuilt['checks']['build-preconditions'], 'failed');
    expect(unbuilt['commands'], isEmpty);
    final readme = File(path.join(project, 'README.md'));
    await readme.writeAsString('user-modified');
    final second = path.join(d.path, 'modified');
    expect((await run(project, second)).exitCode, 1);
    final modified =
        jsonDecode(await File(path.join(second, 'report.json')).readAsString());
    expect(modified['checks']['ownership'], 'failed');
    expect(modified['checks']['build-preconditions'], 'not-executed');
    expect(modified['commands'], isEmpty);
    expect(await readme.readAsString(), 'user-modified');
  });
  test('explicit pre-cancellation writes cancelled report with no process',
      () async {
    final d = await temp();
    final runner = FoundationAcceptanceRunner(
        path.join(d.path, 'missing'), d, const Duration(seconds: 1));
    await runner.cancel();
    expect(await runner.execute(), 130);
    final report =
        jsonDecode(await File(path.join(d.path, 'report.json')).readAsString());
    expect(report['status'], 'cancelled');
    expect(report['commands'], isEmpty);
    expect(report['checks']['startup'], 'not-executed');
  });
}
