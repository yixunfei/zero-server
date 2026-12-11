import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 通过与桌面相同的门禁生成账号闭环；不把运行凭据写入工程。
Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 3)
    throw ArgumentError('source-root output-directory [ttl-ms]');
  final base = BlueprintDocument(
      project: const ProjectSpec(id: 'account-room', name: 'Account Room'),
      configuration: args.length == 3
          ? [
              ConfigValue(
                  path: 'auth.sessions[].ttl',
                  type: 'duration',
                  value: '${int.parse(args[2])}ms',
                  source: 'user',
                  scope: ScopeKind.project,
                  changeMode: 'startup')
            ]
          : const []);
  final blueprint = const AccountAccessRequirementUseCase()
      .addTo(const RoomLifecycleRequirementUseCase().addTo(base));
  await RepositoryGenerationService().generate(
      repositoryRoot: args[0],
      outputDirectory: args[1],
      blueprint: blueprint,
      catalog: builtInCatalog());
  stdout.writeln('GENERATED ${args[1]}');
}
