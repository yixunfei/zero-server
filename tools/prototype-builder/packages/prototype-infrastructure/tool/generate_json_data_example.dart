import 'dart:io';

import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) throw ArgumentError('source-root output-directory');
  final blueprint = BlueprintDocument(
    project: const ProjectSpec(id: 'json-documents', name: 'JSON Documents'),
    architecture: const ArchitectureBlueprint(
      regions: [
        BlueprintObject(
          id: 'region.local',
          kind: 'region',
          name: 'Local',
          scope: ScopeKind.realm,
        ),
      ],
      components: [
        BlueprintObject(
          id: 'component.memory',
          kind: 'component',
          name: 'Embedded bounded memory store',
          scope: ScopeKind.component,
          attributes: {'runtime': 'embedded', 'health': 'in-process'},
        ),
      ],
      dataDomains: [
        BlueprintObject(
          id: 'data.players',
          kind: 'dataDomain',
          name: 'Players',
          scope: ScopeKind.dataDomain,
          attributes: {
            'store': 'json',
            'provider': 'json.memory',
            'generationMode': 'runtime',
            'implementationRef': 'zero-data-json',
            'componentRef': 'component.memory',
            'regionScope': 'global',
            'regions': ['region.local'],
            'writeRegion': 'region.local',
          },
        ),
      ],
    ),
  );
  await RepositoryGenerationService().generate(
    repositoryRoot: args[0],
    outputDirectory: args[1],
    blueprint: blueprint,
    catalog: builtInCatalog(),
  );
  stdout.writeln('GENERATED ${args[1]}');
}
