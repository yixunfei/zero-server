import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 生成带 Mongo 副本集钱包账本的独立账号工程；凭据只由运行环境提供。
Future<void> main(List<String> args) async {
  if (args.length < 2 || args.length > 3) {
    throw ArgumentError('source-root output-directory [ttl-ms]');
  }
  final base = BlueprintDocument(
    project: const ProjectSpec(id: 'account-wallet', name: 'Account Wallet'),
    configuration: args.length == 3
        ? [
            ConfigValue(
              path: 'auth.sessions[].ttl',
              type: 'duration',
              value: '${int.parse(args[2])}ms',
              source: 'user',
              scope: ScopeKind.project,
              changeMode: 'startup',
            ),
          ]
        : const [],
  );
  var blueprint = const RoomLifecycleRequirementUseCase().addTo(base);
  blueprint = const AccountAccessRequirementUseCase().addTo(blueprint);
  blueprint = const WalletLedgerRequirementUseCase().addTo(blueprint);
  await RepositoryGenerationService().generate(
    repositoryRoot: args[0],
    outputDirectory: args[1],
    blueprint: blueprint,
    catalog: builtInCatalog(),
  );
  stdout.writeln('GENERATED ${args[1]}');
}
