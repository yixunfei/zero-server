import 'dart:io';

import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) throw ArgumentError('source-root output-directory');
  const blueprint = BlueprintDocument(
    project:
        ProjectSpec(id: 'redis-json-documents', name: 'Redis JSON Documents'),
    architecture: ArchitectureBlueprint(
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
          id: 'component.redis',
          kind: 'component',
          name: 'Redis',
          scope: ScopeKind.component,
          attributes: {'runtime': 'external', 'health': 'tcp'},
        ),
      ],
      dataDomains: [
        BlueprintObject(
          id: 'data.players',
          kind: 'dataDomain',
          name: 'Players',
          scope: ScopeKind.dataDomain,
          attributes: {
            'store': 'Redis',
            'provider': 'redis.primary',
            'generationMode': 'runtime',
            'implementationRef': 'zero-data-redis',
            'componentRef': 'component.redis',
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
