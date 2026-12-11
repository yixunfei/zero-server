import 'dart:convert';
import 'dart:io';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 仓库外复现入口：真实生成用例与来源绑定，输出目录必须全新；不执行Maven或启动服务。
Future<void> main(List<String> args) async {
  if (args.length != 2)
    throw ArgumentError(
        'usage: dart run tool/run_service_generation.dart <repository> <new-output-root>');
  final output = Directory(args[1]).absolute;
  if (await FileSystemEntity.type(output.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw StateError('output must not exist');
  }
  const editing = ServiceDesignEditing();
  final results = <Map<String, Object?>>[];
  for (final online in [true, false]) {
    var blueprint = BlueprintDocument(
        project: ProjectSpec(
            id: online ? 'online' : 'offline',
            name: online ? '本地玩法在线辅助' : '本地状态模块'),
        extensions: {
          RuntimeBoundary.extensionKey: (online
                  ? RuntimeBoundary.localOnline().copyWith(onlineCapabilities: [
                      OnlineCapability.userData,
                      OnlineCapability.statePush
                    ])
                  : RuntimeBoundary.offline())
              .toJson()
        });
    blueprint = editing.save(
        blueprint,
        ServiceDesign(
            role: const BlueprintObject(
                id: 'service.players',
                kind: 'role',
                name: '玩家数据与通知',
                scope: ScopeKind.role),
            location: online
                ? ServiceRuntimeLocation.server
                : ServiceRuntimeLocation.local,
            features: [OnlineCapability.userData, OnlineCapability.statePush]));
    blueprint = editing.addDefaultDataDomain(blueprint, 'service.players');
    if (online) {
      blueprint = editing.placeInProcess(blueprint,
          roleId: 'service.players', processId: 'process.main');
      for (final transport in ['tcp', 'websocket']) {
        blueprint = editing.configureEndpoint(blueprint,
            roleId: 'service.players', transport: transport, enabled: true);
      }
    }
    final destination = '${output.path}/${online ? 'online' : 'offline'}';
    final report = await RepositoryGenerationService().generate(
        repositoryRoot: args[0],
        outputDirectory: destination,
        blueprint: blueprint,
        catalog: builtInCatalog());
    results.add({
      'scenario': online ? 'online' : 'offline',
      'output': report.outputDirectory,
      'created': report.created.length,
      'phase': 'generated-not-runtime-verified'
    });
  }
  await File('${output.path}/generation-result.json')
      .writeAsString(const JsonEncoder.withIndent('  ').convert(results));
  stdout.writeln(jsonEncode(results));
}
