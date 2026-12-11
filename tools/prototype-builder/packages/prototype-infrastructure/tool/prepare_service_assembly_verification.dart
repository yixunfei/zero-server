import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/src/generated_project_quality.dart';
import 'package:prototype_infrastructure/src/repository_source_snapshot.dart';
import 'package:prototype_infrastructure/src/service_project_renderer.dart';
import 'package:prototype_infrastructure/src/service_runtime_java.dart';
import 'package:prototype_infrastructure/src/service_runtime_online_test_java.dart';
import 'package:prototype_infrastructure/src/service_runtime_test_java.dart';

/// 开发期显式装配夹具：只渲染真实下层源码供Java验证，不改变产品准入。
/// 输出不是正式生成/交付结果；正式入口的runtimeGap必须另以完整运行证据解除。
Future<void> main(List<String> args) async {
  if (args.length != 3) {
    throw ArgumentError(
        'usage: dart run tool/prepare_service_assembly_verification.dart '
        '<repository> <new outside output root> <combined|chat|friends|ranking|boss>');
  }
  final repository = p.normalize(p.absolute(args[0]));
  final output = p.normalize(p.absolute(args[1]));
  final choices = <String, List<OnlineCapability>>{
    'combined': OnlineCapability.values,
    'chat': [OnlineCapability.chat],
    'friends': [OnlineCapability.friends],
    'ranking': [OnlineCapability.ranking],
    'boss': [OnlineCapability.worldBoss],
  };
  final features = choices[args[2]];
  if (features == null ||
      !File(p.join(repository, 'pom.xml')).existsSync() ||
      p.equals(repository, output) ||
      p.isWithin(repository, output) ||
      FileSystemEntity.typeSync(output, followLinks: false) !=
          FileSystemEntityType.notFound) {
    throw ArgumentError(
        'existing repository, known scope, and fresh outside output required');
  }
  for (var ancestor = p.dirname(output);;) {
    if (FileSystemEntity.typeSync(ancestor, followLinks: false) ==
        FileSystemEntityType.link) {
      throw ArgumentError('linked output ancestor rejected');
    }
    final parent = p.dirname(ancestor);
    if (parent == ancestor) break;
    ancestor = parent;
  }
  final blueprint = _blueprint(features);
  final plan = ServiceAssemblyPlan.resolve(blueprint);
  _checkDesign(plan, features);
  final snapshot =
      await const RepositorySourceLoader(modules: serviceRepositoryModules)
          .load(repository, selected: plan.requiredModules.toList());
  await _writeFixture(repository, output, args[2], blueprint, plan, snapshot);
}

BlueprintDocument _blueprint(List<OnlineCapability> features) {
  const editing = ServiceDesignEditing();
  const id = 'service.support';
  var blueprint = BlueprintDocument(
      project: const ProjectSpec(id: 'assembly-contract', name: '在线能力装配验证'),
      extensions: {
        RuntimeBoundary.extensionKey: RuntimeBoundary.localOnline()
            .copyWith(onlineCapabilities: features)
            .toJson(),
      });
  blueprint = editing.save(
      blueprint,
      ServiceDesign(
          role: const BlueprintObject(
              id: id, kind: 'role', name: '在线辅助', scope: ScopeKind.role),
          location: ServiceRuntimeLocation.server,
          features: features));
  if (features.contains(OnlineCapability.userData)) {
    blueprint = editing.addDefaultDataDomain(blueprint, id);
  }
  blueprint =
      editing.placeInProcess(blueprint, roleId: id, processId: 'process.main');
  blueprint = editing.configureEndpoint(blueprint,
      roleId: id, transport: 'tcp', enabled: true);
  return blueprint;
}

void _checkDesign(ServiceAssemblyPlan plan, List<OnlineCapability> features) {
  final allowedGaps = {
    for (final feature in features)
      if (onlineCapabilityContribution(feature).runtimeGap
          case final String gap)
        '${feature.label}属于本轮必做功能，${gap}不能生成未接通的入口。'
  };
  final unexpected = plan.diagnostics.where((d) =>
      d.blocking &&
      !(d.code == 'SERVICE-ASSEMBLY-01' &&
          d.path == 'architecture.roles.service.support.serviceFeatures' &&
          allowedGaps.contains(d.explanation)));
  if (unexpected.isNotEmpty) {
    throw StateError(
        'Non-runtime-gap design refusal: ${unexpected.map((d) => '${d.path}: ${d.explanation}').join('; ')}');
  }
}

Future<void> _writeFixture(
    String repository,
    String output,
    String scope,
    BlueprintDocument blueprint,
    ServiceAssemblyPlan plan,
    RepositorySourceSnapshot snapshot) async {
  final files = <String, String>{
    'pom.xml': withGeneratedQualityProfile(serviceProjectPom(snapshot)),
    'config/checkstyle/zero-checkstyle.xml': generatedCheckstyleRules,
    'config/pmd/zero-pmd-ruleset.xml': generatedPmdRules,
    'src/main/resources/service-runtime.properties':
        serviceRuntimeProperties(plan),
    ...serviceRuntimeJavaFiles(plan, projectId: blueprint.project.id),
    'src/test/java/group/zn/zero/prototype/ServiceRuntimeContractTest.java':
        serviceRuntimeTestJava(plan),
    'src/test/java/group/zn/zero/prototype/ServiceOnlineAssemblyTest.java':
        serviceRuntimeOnlineTestJava(plan),
    for (final file in snapshot.files) file.path: file.contents,
    'reports/repository-source.json': snapshot.manifest,
    'reports/input-blueprint.json':
        const JsonEncoder.withIndent('  ').convert(blueprint.toJson()),
    'README.md': '# 开发期装配验证夹具\n\n非正式生成工程，不代表runtimeGap已经解除。'
        '\n当前源码直接编译，使用既有quality门槛。JDK21/Maven；无默认凭据。'
        '\n命令：mvn -B -Pquality clean verify dependency:copy-dependencies。'
        '\n正式交付仍需UI/CLI准入、仓库外真实业务、扩展与再生成。\n',
  };
  final manifest = <Map<String, Object>>[];
  for (final entry in files.entries) {
    final destination = File(p.join(output, entry.key));
    await destination.parent.create(recursive: true);
    final bytes = utf8.encode(entry.value);
    await destination.writeAsBytes(bytes);
    manifest.add({
      'path': entry.key,
      'bytes': bytes.length,
      'sha256': sha256.convert(bytes).toString()
    });
  }
  final report = {
    'kind': 'lower-level-development-contract-fixture',
    'formalGenerationVerified': false,
    'runtimeVerified': false,
    'productionReady': false,
    'repository': repository,
    'output': output,
    'scope': scope,
    'requiredModules': plan.requiredModules.toList(),
    'stillBlockingRuntimeGaps': plan.diagnostics
        .where((d) => d.blocking)
        .map((d) =>
            {'code': d.code, 'path': d.path, 'explanation': d.explanation})
        .toList(),
    'files': manifest,
  };
  await File(p.join(output, 'reports/assembly-verification-input.json'))
      .writeAsString('${const JsonEncoder.withIndent('  ').convert(report)}\n');
  stdout.writeln(jsonEncode({
    'output': output,
    'files': files.length,
    'status': 'prepared-not-executed',
    'formalGenerationVerified': false
  }));
}
