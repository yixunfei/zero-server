import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 仓库源码生成的独立身份/房间闭环；只在输出目录调用 JDK/Maven。
Future<void> main(List<String> arguments) async {
  if (arguments.isEmpty || arguments.length > 2) {
    throw ArgumentError('source-root [explicit-controlled-maven-cache-seed]');
  }
  final parent =
      await Directory.systemTemp.createTemp('zero-repository-acceptance-');
  final output = '${parent.path}/generated';
  final room = const RoomLifecycleRequirementUseCase().addTo(
      const BlueprintDocument(
          project: ProjectSpec(id: 'repository-room', name: 'Repository Room'),
          configuration: [
        ConfigValue(
            path: 'auth.sessions[].ttl',
            type: 'duration',
            value: '3min',
            source: 'user',
            scope: ScopeKind.project)
      ]));
  final blueprint = const IdentityAccessRequirementUseCase().addTo(room);
  final generator = RepositoryGenerationService();
  final catalog = builtInCatalog();
  await generator.generate(
      repositoryRoot: arguments.first,
      outputDirectory: output,
      blueprint: blueprint,
      catalog: catalog);
  stdout.writeln('GENERATED $output');
  if (arguments.length == 2) {
    final seed = Directory(arguments[1]);
    if (!await seed.exists()) throw ArgumentError('显式缓存种子不存在。');
    await for (final entry in seed.list(recursive: true, followLinks: false)) {
      if (entry is! File) continue;
      final suffix = entry.path.substring(seed.path.length);
      final target = File('$output/verification/maven-repository$suffix');
      await target.parent.create(recursive: true);
      await entry.copy(target.path);
    }
  }
  final report = await FirstBatchAcceptanceDriver(
    mavenExecutable: Platform.environment['MAVEN_EXECUTABLE'],
    identityProfile: true,
    serverJvmArguments: const ['-Dprototype.session.ttlMillis=2500'],
  ).run(output);
  var conflict = false;
  try {
    await generator.generate(
        repositoryRoot: arguments.first,
        outputDirectory: output,
        blueprint: blueprint,
        catalog: catalog);
  } on ProjectGenerationException catch (error) {
    if (!error.message.contains('用户修改了生成文件')) rethrow;
    conflict = true;
  }
  if (!conflict) throw StateError('修改业务代码后重生成没有被阻断。');
  final reportPath = '$output/verification/repository-acceptance-report.json';
  await File(reportPath)
      .writeAsString(const JsonEncoder.withIndent('  ').convert({
    ...report.toJson(),
    'repositoryImplementation': 'zero-room + zero-actor + zero-core',
    'sourceManifest': 'reports/repository-source.json',
    'userModificationConflict': 'passed',
    'generatedDefaultTtlMillis': 180000,
    'cache': arguments.length == 2
        ? 'explicit-controlled-cache-seed'
        : 'empty-isolated-cache',
  }));
  stdout.writeln('REPOSITORY_ACCEPTANCE_PASSED $reportPath');
}
