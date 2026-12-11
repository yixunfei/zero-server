import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 从空白工程显式选择诊断传输，不读取机器秘密。
Future<void> main(List<String> args) async {
  if (args.length != 3)
    throw ArgumentError(
        'repository output tcp|websocket|udp|kcp|comma-separated-transports|both|all');
  final transports = args[2] == 'both'
      ? ['tcp', 'websocket']
      : args[2] == 'all'
          ? ['tcp', 'websocket', 'udp', 'kcp']
          : args[2].split(',');
  final blueprint = const NetworkProbeRequirementUseCase().apply(
      const BlueprintDocument(
          project: ProjectSpec(id: 'network-probe', name: 'Network probe')),
      transports);
  await RepositoryGenerationService().generate(
      repositoryRoot: args[0],
      outputDirectory: args[1],
      blueprint: blueprint,
      catalog: builtInCatalog());
  stdout.writeln('GENERATED ${args[2]}');
}
