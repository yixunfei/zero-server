import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 通过与桌面相同的准入生成账号/房间组合；不把运行凭据写入工程。
///
/// 用法：`generate_account_room_composition <source-root> <output-dir>
/// [core|config-only|monitor|config] [ttl-ms]`
Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 4) {
    throw ArgumentError(
        'source-root output-directory [core|config-only|monitor|config] [ttl-ms]');
  }
  final variant = args.length > 2 ? args[2] : 'config';
  if (!['core', 'config-only', 'monitor', 'config'].contains(variant)) {
    throw ArgumentError('variant must be core, config-only, monitor or config');
  }
  final base = BlueprintDocument(
      project: const ProjectSpec(
          id: 'account-room-composition', name: 'Account Room Composition'),
      configuration: args.length > 3
          ? [
              ConfigValue(
                  path: 'auth.sessions[].ttl',
                  type: 'duration',
                  value: '${int.parse(args[3])}ms',
                  source: 'user',
                  scope: ScopeKind.project,
                  changeMode: 'startup')
            ]
          : const []);
  final account = const AccountAccessRequirementUseCase()
      .addTo(const RoomLifecycleRequirementUseCase().addTo(base));
  final blueprint = const AccountRoomCompositionRequirementUseCase().apply(
      account,
      config: ['config', 'config-only'].contains(variant),
      monitoring: ['config', 'monitor'].contains(variant));
  await RepositoryGenerationService().generate(
      repositoryRoot: args[0],
      outputDirectory: args[1],
      blueprint: blueprint,
      catalog: builtInCatalog());
  stdout.writeln('GENERATED ${args[1]}');
}
