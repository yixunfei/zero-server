import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/src/service_runtime_support_java.dart';

/// 单次参数合同验证。仅写新的证据目录，不装配provider，不证明网络/资源生效。
Future<void> main(List<String> arguments) async {
  if (arguments.length != 2) {
    stderr.writeln(
        'Usage: dart run tool/verify_service_parameter_contract.dart '
        '<repository> <new evidence directory under repository/.tmp-evidence>');
    exitCode = 64;
    return;
  }
  final repository = p.normalize(p.absolute(arguments[0]));
  final output = p.normalize(p.absolute(arguments[1]));
  if (!File(p.join(repository, 'pom.xml')).existsSync() ||
      !p.isWithin(p.join(repository, '.tmp-evidence'), output) ||
      FileSystemEntity.typeSync(output, followLinks: false) !=
          FileSystemEntityType.notFound) {
    throw ArgumentError(
        'existing repository and unique isolated evidence output required');
  }
  var ancestor = p.dirname(output);
  while (p.isWithin(repository, ancestor)) {
    if (FileSystemEntity.typeSync(ancestor, followLinks: false) ==
        FileSystemEntityType.link) {
      throw ArgumentError('linked evidence ancestor rejected');
    }
    ancestor = p.dirname(ancestor);
  }
  final evidence = Directory(output)..createSync(recursive: true);
  final runner = _Verification(repository, evidence.path);
  try {
    await runner.run();
  } catch (failure) {
    runner.writeJson('failure.json', {
      'status': 'failed',
      'failure': failure.toString(),
      'sharedSourceChanged': false,
      'providerOrNetworkClaim': false,
    });
    stderr.writeln(failure);
    exitCode = 1;
  }
}

const _prefix = 'role.runtime.contract';
const _families = {
  'chat': OnlineCapability.chat,
  'friends': OnlineCapability.friends,
  'ranking': OnlineCapability.ranking,
  'boss': OnlineCapability.worldBoss,
  'topics': OnlineCapability.statePush,
};
const _classes = {
  'chat': 'group.zn.zero.social.chat.ChatLimits',
  'friends': 'group.zn.zero.social.friends.FriendshipLimits',
  'ranking': 'group.zn.zero.ranking.RankingLimits',
  'boss': 'group.zn.zero.boss.BossLimits',
  'topics': 'group.zn.zero.statesync.BoundedTopicSnapshots\$Config',
};
const _covers = <String, Map<String, int>>{
  'chat': {
    'maxChannels': 8,
    'maxSubjects': 128,
    'maxMessagesPerChannel': 20,
    'maxMessagesTotal': 160,
    'maxMessageBytes': 512,
    'maxWindowBytesPerChannel': 10240,
    'maxWindowBytesTotal': 81920,
    'maxReceiptsPerChannel': 512,
    'maxReceiptsTotal': 4096,
    'maxSendsPerWindow': 5,
    'rateWindowMillis': 250,
    'maxQueryMessages': 10
  },
  'friends': {
    'maxSubjects': 32,
    'maxPairs': 128,
    'maxPairsPerSubject': 8,
    'maxPendingPerSubject': 2,
    'maxFriendsPerSubject': 4,
    'maxReceiptsPerSubject': 16,
    'maxReceiptsTotal': 256,
    'maxPageSize': 4
  },
  'ranking': {
    'maxBoards': 8,
    'maxEntriesPerBoard': 500,
    'maxEntriesTotal': 4000,
    'maxReceiptsPerBoard': 1000,
    'maxReceiptsTotal': 8000,
    'maxQueryEntries': 20,
    'maxIdentifierLength': 64
  },
  'boss': {
    'maxBosses': 4,
    'maxSubjects': 100,
    'maxOpenAttempts': 64,
    'maxOpenAttemptsPerSubject': 2,
    'maxReceipts': 1024,
    'maxReceiptsPerSubject': 32,
    'maxInflight': 8,
    'maxEvidenceActions': 16,
    'attemptTtlMillis': 5000,
    'minIssueIntervalMillis': 50,
    'minSubmitMillis': 25
  },
};
const _javaSources = [
  'zero-social/src/main/java/group/zn/zero/social/chat/ChatLimits.java',
  'zero-social/src/main/java/group/zn/zero/social/friends/FriendshipLimits.java',
  'zero-social/src/main/java/group/zn/zero/social/internal/SocialInputs.java',
  'zero-social/src/main/java/group/zn/zero/social/SocialError.java',
  'zero-ranking/src/main/java/group/zn/zero/ranking/RankingLimits.java',
  'zero-boss/src/main/java/group/zn/zero/boss/BossLimits.java',
  'zero-boss/src/main/java/group/zn/zero/boss/BossInputs.java',
  'zero-boss/src/main/java/group/zn/zero/boss/BossErrorCode.java',
  'zero-core/src/main/java/group/zn/zero/core/error/ErrorCode.java',
  'zero-core/src/main/java/group/zn/zero/core/error/ErrorCategory.java',
  'zero-core/src/main/java/group/zn/zero/core/error/ZeroException.java',
  'zero-state-sync/src/main/java/group/zn/zero/statesync/BoundedTopicSnapshots.java',
  'zero-state-sync/src/main/java/group/zn/zero/statesync/TopicSnapshot.java',
  'zero-state-sync/src/main/java/group/zn/zero/statesync/TopicSnapshotException.java',
];

class _Verification {
  final String repository;
  final String output;
  final _parameters = {
    for (final parameter in serviceRuntimeParameters) parameter.path: parameter
  };
  final _cases = <Map<String, Object?>>[];
  final _checks = <String>[];
  _Verification(this.repository, this.output);

  void writeJson(String name, Object value) =>
      File(p.join(output, name)).writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(value)}\n');
  void check(bool condition, String name) {
    if (!condition) throw StateError('Parameter contract mismatch: $name');
    _checks.add(name);
  }

  ServiceDesign service(Iterable<OnlineCapability> features,
          {bool remote = true,
          bool localCache = false,
          bool discovery = false}) =>
      ServiceDesign(
        role: BlueprintObject(
            id: _prefix,
            kind: 'service',
            name: 'contract',
            scope: ScopeKind.project,
            attributes: {
              if (localCache) ServiceDesign.localCacheAttribute: true,
              if (discovery) ServiceDesign.discoveryAttribute: true,
            }),
        location: remote
            ? ServiceRuntimeLocation.server
            : ServiceRuntimeLocation.local,
        features: features,
      );

  ServiceConfiguration resolve(
          ServiceDesign owner, List<ConfigValue> configuration,
          {String? family}) =>
      const ServiceConfigurationResolver().resolve(
          BlueprintDocument(
              project: const ProjectSpec(id: 'contract', name: 'contract'),
              architecture: ArchitectureBlueprint(
                roles: [owner.toRole()],
                dataDomains: [
                  if (family == 'state')
                    BlueprintObject(
                        id: 'data.contract',
                        kind: 'dataDomain',
                        name: 'State fixture',
                        scope: ScopeKind.project,
                        attributes: {
                          'purpose': ServiceStateDomain.purpose,
                          'ownerRef': owner.id
                        }),
                ],
                links: [
                  if (family == 'rpc')
                    BlueprintObject(
                        id: 'link.contract',
                        kind: 'link',
                        name: 'Kafka fixture',
                        scope: ScopeKind.project,
                        attributes: {
                          'kind': 'serviceCall',
                          'transport': ServiceCallTransport.kafka.name,
                          'semantics': ServiceOperationSemantics.readOnly.name,
                          'retryReadOnly': true,
                          'sourceRef': owner.id,
                          'targetRef': 'role.contract.peer',
                        }),
                ],
              ),
              configuration: configuration),
          owner);

  ConfigValue config(String path, Object value,
          {ScopeKind scope = ScopeKind.project, bool allowOverride = false}) =>
      ConfigValue(
          path: path,
          type: 'int',
          value: value,
          unit: _parameters[path]?.unit,
          source: 'contract-fixture',
          scope: scope,
          scopeRef: scope == ScopeKind.role ? _prefix : null,
          allowOverride: allowOverride);

  Map<String, int> effective(ServiceConfiguration configuration) => {
        for (final entry in configuration.values.entries)
          if (entry.value.value case final int value) entry.key: value
      };
  bool accepted(ServiceConfiguration configuration) =>
      !configuration.diagnostics.any((d) => d.blocking);

  void addCase(
      String id, String family, Map<String, int> overrides, bool expected,
      {bool defaults = false}) {
    final feature = _families[family];
    final owner = service([if (feature != null) feature],
        localCache: family == 'localCache', discovery: family == 'discovery');
    final base = resolve(owner, [], family: family);
    final outcome = resolve(owner,
        [for (final entry in overrides.entries) config(entry.key, entry.value)],
        family: family);
    final values = {...effective(base), ...overrides};
    final actual = accepted(outcome);
    final item = <String, Object?>{
      'id': id,
      'family': family,
      'expected': expected,
      'dartAccepted': actual,
      'values': values,
      'diagnostics': outcome.diagnostics
          .map((d) => {'path': d.path, 'code': d.code, 'blocking': d.blocking})
          .toList()
    };
    _cases.add(item);
    writeJson('dart-cases.json', _cases);
    check(actual == expected, '$id Dart accepted=$actual expected=$expected');
    if (expected)
      check(
          effective(outcome)
              .entries
              .every((entry) => values[entry.key] == entry.value),
          '$id effective values');
    final fields = <String, String>{
      'id': id,
      'family': family,
      if (_classes[family] case final className?) 'class': className,
      'expected': '$expected',
      'prefix': _prefix,
      'defaults': '$defaults',
      for (final entry in values.entries)
        'value.$_prefix.${entry.key}': '${entry.value}'
    };
    properties(
        p.join(output, 'cases',
            '${_cases.length.toString().padLeft(3, '0')}-$id.properties'),
        fields);
  }

  void buildCases() {
    check(_parameters.length == serviceRuntimeParameters.length,
        'no duplicate parameter path');
    check(
        serviceRuntimeParameters
            .every((parameter) => parameter.accepts(parameter.defaultValue)),
        'current catalog defaults match the declared parameter types and ranges');
    final newParameters = serviceRuntimeParameters
        .where((parameter) => _covers.keys
            .any((family) => parameter.path.startsWith('runtime.$family.')))
        .toList();
    check(newParameters.length == 38, '38 real online Limits parameters');
    final identifier = _parameters['runtime.ranking.maxIdentifierLength']!;
    check(identifier.unit == '个' && identifier.description.contains('UTF-16'),
        'identifier length is UTF-16 units, not bytes');
    buildFamilyCases(newParameters);
    for (final parameter in serviceRuntimeParameters.where(
        (value) => value.path.startsWith(serviceReadRetryParameterPrefix))) {
      final key = parameter.path.split('.').last;
      addCase('read-retry-$key-low', 'rpc',
          {parameter.path: parameter.minimum! - 1}, false);
      addCase('read-retry-$key-high', 'rpc',
          {parameter.path: parameter.maximum! + 1}, false);
    }
    addCase('local-cache-default', 'localCache', {}, true, defaults: true);
    for (final parameter in serviceRuntimeParameters.where(
        (value) => value.path.startsWith(serviceLocalCacheParameterPrefix))) {
      final key = parameter.path.split('.').last;
      addCase('local-cache-$key-low', 'localCache',
          {parameter.path: parameter.minimum! - 1}, false);
      addCase('local-cache-$key-high', 'localCache',
          {parameter.path: parameter.maximum! + 1}, false);
    }
    final unselected = resolve(service(const []), []);
    check(
        unselected.values.keys
            .every((key) => !key.startsWith(serviceLocalCacheParameterPrefix)),
        'unselected service has no local-cache budgets');
    addCase('discovery-default', 'discovery', {}, true, defaults: true);
    for (final parameter in discoveryRuntimeParameters) {
      final key = parameter.path.split('.').last;
      addCase('discovery-$key-low', 'discovery',
          {parameter.path: parameter.minimum! - 1}, false);
      addCase('discovery-$key-high', 'discovery',
          {parameter.path: parameter.maximum! + 1}, false);
    }
    check(
        unselected.values.keys
            .every((key) => !key.startsWith(serviceDiscoveryParameterPrefix)),
        'unselected service has no discovery budgets');
    buildRelations();
    buildScopeAndFileCases();
  }

  void buildFamilyCases(List<ServiceRuntimeParameter> newParameters) {
    for (final family in _covers.keys) {
      final owner = service([_families[family]!]);
      final baseline = resolve(owner, []);
      final selected = {
        family == 'boss' ? 'worldBoss' : family,
        'network',
        if (family == 'boss' || family == 'chat') 'topics'
      };
      final expectedPaths = serviceRuntimeParameters
          .where((p) => selected.contains(p.appliesTo))
          .map((p) => p.path)
          .toSet();
      check(
          accepted(baseline) &&
              baseline.values.keys.toSet().difference(expectedPaths).isEmpty &&
              expectedPaths.difference(baseline.values.keys.toSet()).isEmpty,
          '$family outputs only selected family/network and inferred topics');
      addCase('$family-default', family, {}, true, defaults: true);
      addCase(
          '$family-cover',
          family,
          {
            for (final entry in _covers[family]!.entries)
              'runtime.$family.${entry.key}': entry.value
          },
          true);
      final parameters =
          newParameters.where((p) => p.path.startsWith('runtime.$family.'));
      for (final parameter in parameters) {
        final minimum = parameter.minimum!;
        for (final value in {-1, 0, minimum - 1, parameter.maximum! + 1}) {
          addCase(
              '$family-${parameter.path.split('.').last}-${value < 0 ? 'negative' : value == 0 ? 'zero' : value < minimum ? 'below' : 'above'}',
              family,
              {parameter.path: value},
              false);
        }
      }
    }
  }

  void buildRelations() {
    for (var index = 0; index < serviceRuntimeConstraints.length; index++) {
      final constraint = serviceRuntimeConstraints[index];
      final family = constraint.smaller.split('.')[1];
      final feature = _families[family];
      final values = feature == null
          ? effective(resolve(service([]), [], family: family))
          : {
              for (final parameter in serviceRuntimeParameters.where((p) =>
                  p.type == 'int' && p.path.startsWith('runtime.$family.')))
                parameter.path: parameter.minimum!
            };
      final leftMin = _parameters[constraint.smaller]!.minimum!;
      final rightMin = _parameters[constraint.larger]!.minimum!;
      final right = leftMin > rightMin ? leftMin : rightMin;
      final overrides = {
        if (feature != null) ...values,
        constraint.larger: right,
        constraint.smaller: constraint.strict ? right : right + 1,
      };
      values.addAll(overrides);
      check(
          overrides.entries
              .every((entry) => _parameters[entry.key]!.accepts(entry.value)),
          'relation $index individual values are within their ranges');
      final conflicts = serviceRuntimeConstraints
          .where((c) =>
              values.containsKey(c.smaller) &&
              values.containsKey(c.larger) &&
              c.violated(values[c.smaller]!, values[c.larger]!))
          .length;
      check(conflicts == 1, 'relation $index isolated from other conflicts');
      addCase('relation-${index.toString().padLeft(2, '0')}', family, overrides,
          false);
    }
    addCase('topics-default', 'topics', {}, true);
  }

  void buildScopeAndFileCases() {
    final unselected = resolve(
        service([], remote: false), [config('runtime.chat.maxChannels', 7)]);
    check(accepted(unselected) && unselected.values.isEmpty,
        'unselected local service outputs no budgets');
    final owner = service([OnlineCapability.chat]);
    final precedence = resolve(owner, [
      config('runtime.chat.maxChannels', 8, allowOverride: true),
      config('runtime.chat.maxChannels', 4, scope: ScopeKind.role)
    ]);
    check(
        accepted(precedence) &&
            precedence['runtime.chat.maxChannels'] == 4 &&
            precedence.values['runtime.chat.maxChannels']!.sourceChain.length ==
                3,
        'catalog project role precedence and source chain');
    final locked = resolve(owner, [
      config('runtime.chat.maxChannels', 8),
      config('runtime.chat.maxChannels', 4, scope: ScopeKind.role)
    ]);
    check(!accepted(locked), 'forbidden role override rejected');
    check(!accepted(resolve(owner, [config('runtime.chat.unknown', 1)])),
        'unknown runtime key rejected by Dart');
    check(!accepted(resolve(owner, [config('runtime.chat.maxChannels', '01')])),
        'non-integer blueprint value rejected');
    writeJson('dart-checks.json',
        {'passed': _checks, 'scope': 'resolver only; no provider acquisition'});
    writeJson('metadata.json', {
      'parameters': [
        for (final parameter in serviceRuntimeParameters)
          {
            'path': parameter.path,
            'appliesTo': parameter.appliesTo,
            'default': parameter.defaultValue,
            'min': parameter.minimum,
            'max': parameter.maximum,
            'unit': parameter.unit,
            'description': parameter.description
          }
      ],
      'constraints': [
        for (final constraint in serviceRuntimeConstraints)
          {
            'smaller': constraint.smaller,
            'larger': constraint.larger,
            'strict': constraint.strict
          }
      ]
    });
    final combined =
        resolve(service(_covers.keys.map((key) => _families[key]!)), []);
    check(accepted(combined), 'combined selected default configuration valid');
    properties(p.join(output, 'classes', 'service-runtime.properties'), {
      for (final entry in combined.values.entries)
        '$_prefix.${entry.key}': '${entry.value.value}'
    });
    properties(p.join(output, 'override.properties'),
        {'$_prefix.runtime.boss.maxEvidenceActions': '16'});
    properties(p.join(output, 'unknown.properties'),
        {'$_prefix.runtime.boss.unknown': '1'});
    properties(p.join(output, 'unselected.properties'),
        {'$_prefix.runtime.memory.records': '1'});
    properties(p.join(output, 'conflict.properties'),
        {'$_prefix.runtime.boss.minSubmitMillis': '30000'});
    File(p.join(output, 'duplicate.properties')).writeAsStringSync(
        '$_prefix.runtime.boss.maxEvidenceActions=16\n$_prefix.runtime.boss.maxEvidenceActions=17\n');
  }

  void properties(String path, Map<String, String> values) {
    File(path).parent.createSync(recursive: true);
    File(path).writeAsStringSync(
        '${values.entries.map((entry) => '${entry.key}=${entry.value}').join('\n')}\n');
  }

  Future<void> run() async {
    buildCases();
    final source = Directory(p.join(output, 'src'))..createSync();
    File(p.join(source.path, 'ServiceSettings.java')).writeAsStringSync(
        serviceSettingsJava(
            traceParameters: true,
            readRetryServices: const [_prefix],
            localCacheServices: const [_prefix],
            discoveryServices: const [_prefix]));
    File(p.join(source.path, 'ParameterContractFixture.java'))
        .writeAsStringSync(_javaFixture);
    final sourceManifest = <Map<String, Object>>[];
    for (final relative in _javaSources) {
      final original = File(p.join(repository, relative));
      final copied = File(p.join(source.path, p.basename(relative)));
      copied.writeAsBytesSync(original.readAsBytesSync());
      sourceManifest.add({
        'source': relative,
        'snapshot': p.relative(copied.path, from: output),
        'sha256': sha256.convert(copied.readAsBytesSync()).toString(),
        'kind': 'actual repository Java source'
      });
    }
    for (final relative in [
      'tools/prototype-builder/packages/prototype-catalog/lib/src/service_runtime_parameters.dart',
      'tools/prototype-builder/packages/prototype-application/lib/src/service_configuration.dart',
      'tools/prototype-builder/packages/prototype-application/lib/src/online_capability_contribution.dart',
      'tools/prototype-builder/packages/prototype-infrastructure/lib/src/service_runtime_support_java.dart',
      'tools/prototype-builder/packages/prototype-infrastructure/tool/verify_service_parameter_contract.dart'
    ]) {
      final file = File(p.join(repository, relative));
      sourceManifest.add({
        'source': relative,
        'sha256': sha256.convert(file.readAsBytesSync()).toString(),
        'kind': 'actual Dart source'
      });
    }
    for (final generated in [
      'ServiceSettings.java',
      'ParameterContractFixture.java'
    ]) {
      final file = File(p.join(source.path, generated));
      sourceManifest.add({
        'source': 'src/$generated',
        'sha256': sha256.convert(file.readAsBytesSync()).toString(),
        'kind': generated == 'ServiceSettings.java'
            ? 'actual rendered template'
            : 'isolated verification fixture'
      });
    }
    writeJson('source-manifest.json', sourceManifest);
    final javaSources = source
        .listSync()
        .whereType<File>()
        .map((file) => file.path)
        .toList()
      ..sort();
    await command('javac', [
      '--release',
      '21',
      '-encoding',
      'UTF-8',
      '-proc:none',
      '-classpath',
      p.join(output, 'classes'),
      '-d',
      p.join(output, 'classes'),
      ...javaSources
    ]);
    await command('java', [
      '-ea',
      '-cp',
      p.join(output, 'classes'),
      'group.zn.zero.prototype.ParameterContractFixture',
      output
    ]);
    writeJson('result.json', {
      'status': 'parameter-contract-passed',
      'caseCount': _cases.length,
      'newLimitsParameters': 38,
      'metadataCount': serviceRuntimeParameters.length,
      'relations': serviceRuntimeConstraints.length,
      'dartChecks': _checks.length,
      'javaSourceOnly': true,
      'externalDependencies': false,
      'providerResourcesOrNetworkVerified': false,
      'runtimeGapRemoved': false,
      'productionReady': false,
      'ownedProcessesRemaining': 0,
      'sourceManifest': 'source-manifest.json'
    });
    stdout.writeln(
        'PASS parameter contract: ${_cases.length} cases; actual Java source; provider/resources/network=false');
  }

  Future<void> command(String executable, List<String> arguments) async {
    final started = DateTime.now().toUtc();
    // 固定源码fixture不运行注解处理器、插件或子命令，不继承隐式JVM注入/类路径。
    const excluded = {
      'CLASSPATH',
      'JAVA_TOOL_OPTIONS',
      '_JAVA_OPTIONS',
      'JDK_JAVA_OPTIONS'
    };
    final environment = Map<String, String>.fromEntries(Platform
        .environment.entries
        .where((entry) => !excluded.contains(entry.key.toUpperCase())));
    final process = await Process.start(executable, arguments,
        workingDirectory: repository,
        environment: environment,
        includeParentEnvironment: false);
    final sink = File(p.join(output, '$executable.log')).openWrite();
    var bytes = 0;
    var overflow = false;
    var forced = false;
    Future<void> collect(Stream<List<int>> stream) async {
      await for (final chunk in stream) {
        bytes += chunk.length;
        if (bytes > 1048576) {
          overflow = true;
          forced = true;
          process.kill(ProcessSignal.sigkill);
        } else {
          sink.add(chunk);
        }
      }
    }

    final drains = [collect(process.stdout), collect(process.stderr)];
    int? code;
    String? failure;
    try {
      code = await process.exitCode.timeout(const Duration(seconds: 45));
      await Future.wait(drains).timeout(const Duration(seconds: 5));
    } on TimeoutException {
      forced = true;
      process.kill(ProcessSignal.sigkill);
      failure = 'bounded command deadline exceeded';
      code = await process.exitCode.timeout(const Duration(seconds: 5));
      await Future.wait(drains).timeout(const Duration(seconds: 5));
    } finally {
      await sink.close().timeout(const Duration(seconds: 5));
      writeJson('$executable.json', {
        'executable': executable,
        'arguments': arguments,
        'cwd': repository,
        'pid': process.pid,
        'started': started.toIso8601String(),
        'ended': DateTime.now().toUtc().toIso8601String(),
        'exitCode': code,
        'forcedTermination': forced,
        'outputBytes': bytes,
        'outputBudgetExceeded': overflow,
        'failure': failure
      });
    }
    if (code != 0 || forced || overflow || failure != null)
      throw StateError('$executable failed; see $executable.json/log');
  }
}

const _javaFixture = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.RecordComponent;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Properties;
import java.util.Set;

/** 参数合同fixture；只构造真实Limits，不创建业务provider、网络或执行器。 */
public final class ParameterContractFixture {
    private static final String PREFIX = "role.runtime.contract";
    private static int checks;
    private ParameterContractFixture() { }
    public static void main(String[] arguments) throws Exception {
        Path root = Path.of(arguments[0]); int cases = 0;
        try (var files = Files.list(root.resolve("cases"))) {
            for (Path file : files.sorted().toList()) { verifyCase(file); cases++; }
        }
        verifyFiles(root);
        System.out.println("PASS actual Java parameter contracts: cases=" + cases + ", checks=" + checks + "; provider/resources/network=false");
    }
    private static void verifyCase(Path file) throws Exception {
        Properties input = load(file); String name = input.getProperty("id"), family = input.getProperty("family");
        String prefix = input.getProperty("prefix"); boolean expected = Boolean.parseBoolean(input.getProperty("expected"));
        Map<String, String> values = new HashMap<>();
        for (String key : input.stringPropertyNames()) if (key.startsWith("value.")) values.put(key.substring(6), input.getProperty(key));
        boolean settingsAccepted = true;
        try { ServiceSettings.checked(values); } catch (IllegalArgumentException failure) { settingsAccepted = false; }
        check(settingsAccepted == expected, name + " generated Settings accepted=" + settingsAccepted + " expected=" + expected);
        String className = input.getProperty("class");
        if (className == null) {
            System.out.println("CASE " + name + " Settings=" + settingsAccepted + " scope=startup-only");
            return;
        }
        Class<?> type = Class.forName(className); RecordComponent[] components = type.getRecordComponents();
        check(components != null, name + " uses actual record class");
        Object[] constructorValues = new Object[components.length]; Class<?>[] constructorTypes = new Class<?>[components.length];
        Set<String> metadataFields = new HashSet<>(); String parameterPrefix = prefix + ".runtime." + family + ".";
        for (String key : values.keySet()) if (key.startsWith(parameterPrefix)) metadataFields.add(key.substring(parameterPrefix.length()));
        for (int index = 0; index < components.length; index++) {
            String field = components[index].getName();
            if (family.equals("topics")) field = switch (field) {
                case "maxSubscriptionsPerTopic" -> "maxSubscribersPerTopic";
                case "maxSubscriptionsTotal" -> "maxSubscriptions";
                default -> field;
            };
            check(metadataFields.remove(field), name + " metadata contains exact record field " + field);
            constructorValues[index] = Integer.parseInt(values.get(parameterPrefix + field)); constructorTypes[index] = int.class;
        }
        check(metadataFields.isEmpty(), name + " no unused family metadata");
        boolean limitsAccepted = true; Object limits = null;
        try { limits = type.getConstructor(constructorTypes).newInstance(constructorValues); }
        catch (InvocationTargetException failure) {
            if (!(failure.getCause() instanceof IllegalArgumentException)) throw failure;
            limitsAccepted = false;
        }
        check(limitsAccepted == expected, name + " actual Limits accepted=" + limitsAccepted + " expected=" + expected);
        if (Boolean.parseBoolean(input.getProperty("defaults"))) {
            Object defaults = type.getMethod("defaults").invoke(null);
            check(defaults.equals(limits), name + " catalog defaults equal actual Limits.defaults");
        }
        System.out.println("CASE " + name + " Settings=" + settingsAccepted + " Limits=" + limitsAccepted);
    }
    private static void verifyFiles(Path root) throws Exception {
        ServiceSettings defaults = ServiceSettings.load(null); String key = PREFIX + ".runtime.boss.maxEvidenceActions";
        check(defaults.number(key) == 64, "actual classpath defaults");
        ServiceSettings overridden = ServiceSettings.load(root.resolve("override.properties"));
        check(overridden.number(key) == 16, "external file overrides generated defaults");
        check(overridden.number(PREFIX + ".runtime.chat.maxChannels") == defaults.number(PREFIX + ".runtime.chat.maxChannels"), "unrelated values retained");
        for (String file : new String[]{"unknown.properties", "unselected.properties", "conflict.properties", "duplicate.properties"}) {
            boolean rejected = false; try { ServiceSettings.load(root.resolve(file)); } catch (IllegalArgumentException expected) { rejected = true; }
            check(rejected, "override rejected: " + file);
        }
        check(ServiceSettings.checked(Map.of()).snapshot().isEmpty(), "no selected family requires no budgets");
        check(defaults.number(PREFIX + ".runtime.boss.minSubmitMillis") == 25, "service ID containing .runtime. parses last prefix occurrence");
        var invalid = new HashMap<>(defaults.snapshot()); invalid.put(PREFIX + ".runtime.boss.unknown", "1");
        boolean unknownRejected = false; try { ServiceSettings.checked(invalid); } catch (IllegalArgumentException expected) { unknownRejected = true; }
        check(unknownRejected, "unknown runtime key rejected");
        for (String value : new String[]{"01", "-1", "+1", "1.0", " 1", "2147483648"}) {
            var malformed = new HashMap<>(defaults.snapshot()); malformed.put(key, value);
            boolean rejected = false; try { ServiceSettings.checked(malformed); } catch (IllegalArgumentException expected) { rejected = true; }
            check(rejected, "configuration integer syntax rejected");
        }
    }
    private static Properties load(Path file) throws IOException {
        var result = new Properties(); try (var input = Files.newInputStream(file)) { result.load(input); } return result;
    }
    private static void check(boolean condition, String name) { checks++; if (!condition) throw new AssertionError(name); }
}
''';
