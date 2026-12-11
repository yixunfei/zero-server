import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'acceptance_managed_project.dart';
import 'data_domain_acceptance_config.dart';
import 'network_acceptance_config.dart';

/// Reuses the production pipeline and its source/managed-write refusal rules.
/// An optional independently reviewed design is explicit; sources are never
/// silently cleared, rebound or upgraded by this acceptance entry point.
Future<void> main(List<String> args) async {
  try {
    if (args.length != 2 && args.length != 3) {
      throw const FormatException(
          'repository generated-directory [reviewed-blueprint]');
    }
    await regenerateDataDomain(args[0], args[1],
        reviewedBlueprint: args.length == 3 ? args[2] : null);
    stdout.writeln('DATA_DOMAIN_REGENERATED');
  } on Object catch (failure) {
    stderr.writeln('DATA_DOMAIN_REGENERATION_FAILED ${failure.runtimeType}');
    exitCode = 1;
  }
}

Future<void> regenerateDataDomain(String repository, String generated,
    {String? reviewedBlueprint, RepositoryGenerationService? service}) async {
  final root = absoluteNetworkPath(generated);
  final (ownership, _) = await verifyAcceptanceOwnership(root);
  final saved = const BlueprintCodec().decode(await readNetworkText(
      (await acceptanceInsideFile(root, 'blueprint.json')).path,
      4 * 1024 * 1024));
  DataDomainAcceptanceProfile.resolve(ownership.profileId, saved);
  final next = reviewedBlueprint == null
      ? saved
      : const BlueprintCodec().decode(await readNetworkText(
          absoluteNetworkPath(reviewedBlueprint), 4 * 1024 * 1024));
  if (next.project.id != ownership.projectId) {
    throw const NetworkAcceptanceFailure('reviewed design project mismatch');
  }
  final catalog = builtInCatalog();
  final readiness = const GenerationReadinessUseCase().check(
      blueprint: next,
      plan: const PrototypeComposer()
          .compose(CompositionInput(blueprint: next, catalog: catalog)));
  if (!readiness.ready || readiness.profileId == null) {
    throw const NetworkAcceptanceFailure(
        'reviewed data design is not runnable');
  }
  DataDomainAcceptanceProfile.resolve(readiness.profileId!, next);
  await (service ?? RepositoryGenerationService()).generate(
      repositoryRoot: absoluteNetworkPath(repository),
      outputDirectory: root,
      blueprint: next,
      catalog: catalog);
}
