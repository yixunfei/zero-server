import 'dart:io';

import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 使用已有通用数据域与显式 HTTP 绑定，生成独立验收工程。
Future<void> main(List<String> args) async {
  if (args.length != 3)
    throw ArgumentError(
        'source-root output-directory json|postgresql|mongo|redis');
  final module = switch (args[2]) {
    'json' => 'zero-data-json',
    'postgresql' => 'zero-data-postgresql',
    'mongo' => 'zero-data-mongo',
    'redis' => 'zero-data-redis',
    _ => throw ArgumentError('unsupported provider'),
  };
  final blueprint = BlueprintDocument(
    project:
        ProjectSpec(id: '${args[2]}-http-documents', name: 'HTTP Documents'),
    architecture: ArchitectureBlueprint(
      regions: const [
        BlueprintObject(
            id: 'region.local',
            kind: 'region',
            name: 'Local',
            scope: ScopeKind.realm)
      ],
      components: const [
        BlueprintObject(
            id: 'component.data',
            kind: 'component',
            name: 'Store',
            scope: ScopeKind.component,
            attributes: {'runtime': 'external', 'health': 'tcp'})
      ],
      dataDomains: [
        BlueprintObject(
            id: 'data.players',
            kind: 'dataDomain',
            name: 'Players',
            scope: ScopeKind.dataDomain,
            attributes: {
              'store': args[2],
              'provider': '${args[2]}.primary',
              'generationMode': 'runtime',
              'implementationRef': module,
              'componentRef': 'component.data',
              'regionScope': 'global',
              'regions': ['region.local'],
              'writeRegion': 'region.local',
              'httpApiRef': 'zero-data-json-http',
              'httpAuthentication': 'service-bearer',
            })
      ],
    ),
  );
  await RepositoryGenerationService().generate(
      repositoryRoot: args[0],
      outputDirectory: args[1],
      blueprint: blueprint,
      catalog: builtInCatalog());
  stdout.writeln('GENERATED ${args[2]} HTTP');
}
