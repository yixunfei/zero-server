import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 生成带 Kafka outbox 投递与幂等观察消费者的独立账号工程。
Future<void> main(List<String> args) async {
  if (args.length != 2) throw ArgumentError('source-root output-directory');
  final base = const BlueprintDocument(
    project: ProjectSpec(
        id: 'account-wallet-delivery', name: 'Account Wallet Delivery'),
  );
  var blueprint = const RoomLifecycleRequirementUseCase().addTo(base);
  blueprint = const AccountAccessRequirementUseCase().addTo(blueprint);
  blueprint = const WalletLedgerRequirementUseCase().addTo(blueprint);
  blueprint = const WalletOutboxDeliveryRequirementUseCase().addTo(blueprint);
  await RepositoryGenerationService().generate(
    repositoryRoot: args[0],
    outputDirectory: args[1],
    blueprint: blueprint,
    catalog: builtInCatalog(),
  );
  stdout.writeln('GENERATED ${args[1]}');
}
