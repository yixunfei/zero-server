import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'acceptance_managed_project.dart';

/// 只接受实际桌面生成的单远端 data+push/TCP 工程；不调用生成器或修改受管文件。
class ServiceOnlineProject {
  final String root;
  final String service;
  final Map<String, String> managedHashes;
  final Map<String, String> properties;
  final Map<String, Object?> admission;
  ServiceOnlineProject._(this.root, this.service, this.managedHashes,
      this.properties, this.admission);

  static Future<ServiceOnlineProject> inspect(String supplied) async {
    final root = await Directory(supplied).resolveSymbolicLinks();
    final (ownership, managed) = await verifyAcceptanceOwnership(root);
    final blueprint = const BlueprintCodec()
        .decode(await File(path.join(root, 'blueprint.json')).readAsString());
    onlineRequire(blueprint.project.id == ownership.projectId,
        'project-identity-mismatch');
    final plan = ServiceAssemblyPlan.resolve(blueprint);
    onlineRequire(
        plan.valid && plan.services.length == 1, 'one-valid-service-required');
    final service = plan.services.single;
    onlineRequire(
        service.remote &&
            service.features.length == 2 &&
            service.features.contains(OnlineCapability.userData) &&
            service.features.contains(OnlineCapability.statePush),
        'remote-data-push-required');
    onlineRequire(
        plan.configurations[service.id]!['runtime.memory.records'] == 100,
        'desktop-effective-record-capacity-must-be-100');
    final endpoints = plan.endpoints[service.id]!;
    onlineRequire(
        endpoints.length == 1 &&
            endpoints.single.attributes['transport'] == 'tcp',
        'one-tcp-endpoint-required');
    final bind = endpoints.single.attributes['bind'] as Map;
    onlineRequire(bind['address'] == '127.0.0.1' && bind['port'] == 0,
        'explicit-loopback-ephemeral-endpoint-required');
    final assembly = jsonDecode(await (await acceptanceInsideFile(
            root, 'reports/service-assembly.json'))
        .readAsString()) as Map;
    final assembled = (assembly['services'] as List).single as Map;
    onlineRequire(
        assembly['productionReady'] == false &&
            assembled['id'] == service.id &&
            assembled['location'] == 'server' &&
            assembled['stateOwner'] == service.id &&
            (assembled['features'] as List)
                .toSet()
                .containsAll(['userData', 'statePush']),
        'service-assembly-mismatch');
    final configuration = assembled['configuration'] as Map;
    for (final entry in plan.configurations[service.id]!.values.entries) {
      onlineRequire(
          (configuration[entry.key] as Map)['value'] == entry.value.value,
          'service-assembly-configuration-mismatch');
    }
    final properties = <String, String>{};
    for (final line in await File(
            path.join(root, 'src/main/resources/service-runtime.properties'))
        .readAsLines()) {
      if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
      final separator = line.indexOf('=');
      onlineRequire(separator > 0, 'unsupported-generated-properties-line');
      onlineRequire(!properties.containsKey(line.substring(0, separator)),
          'duplicate-generated-property');
      properties[line.substring(0, separator)] = line.substring(separator + 1);
    }
    onlineRequire(
        properties['${service.id}.runtime.memory.records'] == '100' &&
            properties['${service.id}.tcp.port'] == '0',
        'generated-effective-properties-mismatch');
    final hashes = <String, String>{};
    for (final file in managed) {
      hashes[path.relative(file, from: root).replaceAll('\\', '/')] =
          sha256.convert(await File(file).readAsBytes()).toString();
    }
    hashes['.prototype-builder/ownership.json'] = sha256
        .convert(
            await File(path.join(root, '.prototype-builder/ownership.json'))
                .readAsBytes())
        .toString();
    return ServiceOnlineProject._(root, service.id, hashes, properties, {
      'projectId': blueprint.project.id,
      'serviceId': service.id,
      'recordCapacity': 100,
      'capacityScope':
          'whole private store including tombstones; fresh process per scenario',
      'stateOwner': assembled['stateOwner'],
      'modules': assembly['modules'],
      'quality': assembly['quality'],
      'managedFiles': hashes.length,
      'productionReady': false,
    });
  }

  Future<void> assertUnchanged() async {
    for (final entry in managedHashes.entries) {
      final file = await acceptanceInsideFile(root, entry.key);
      onlineRequire(
          sha256.convert(await file.readAsBytes()).toString() == entry.value,
          'managed-file-changed-during-acceptance');
    }
  }

  /// 新用户文件必须精确不存在；拒绝覆盖、受管重叠和符号链接逃逸。
  Future<Map<String, String>> addUserFiles(Map<String, String> files) async {
    for (final relative in files.keys) {
      onlineRequire(
          !managedHashes.containsKey(relative), 'user-file-is-managed');
      final target = path.normalize(path.join(root, relative));
      onlineRequire(
          path.isWithin(root, target) &&
              await FileSystemEntity.type(target, followLinks: false) ==
                  FileSystemEntityType.notFound,
          'user-file-must-not-exist');
      var ancestor = Directory(path.dirname(target));
      while (!await ancestor.exists()) {
        ancestor = ancestor.parent;
      }
      onlineRequire(
          path.equals(await ancestor.resolveSymbolicLinks(), root) ||
              path.isWithin(root, await ancestor.resolveSymbolicLinks()),
          'user-parent-escapes-project');
    }
    final hashes = <String, String>{};
    for (final entry in files.entries) {
      final file = File(path.join(root, entry.key));
      await file.parent.create(recursive: true);
      // 所有路径预检后仍逐项拒绝已存在目标；不复用或覆盖之前运行的文件。
      onlineRequire(
          !await file.exists(), 'user-file-appeared-during-preparation');
      await file.create(exclusive: true);
      await file.writeAsString(entry.value, flush: true);
      hashes[entry.key] = sha256.convert(await file.readAsBytes()).toString();
    }
    return hashes;
  }
}

void onlineRequire(bool condition, String reason) {
  if (!condition) throw StateError(reason);
}
