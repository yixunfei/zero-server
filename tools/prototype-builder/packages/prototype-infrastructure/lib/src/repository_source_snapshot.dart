import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:xml/xml.dart';

import 'foundation_sources.dart' show foundationConfig;

/// 一个已审查模块的生产依赖；新增模块必须同时接入配置与验收。
class RepositoryModule {
  /// 仓库中的模块目录和 Maven artifactId。
  final String id;

  /// 生产依赖模块；不包含测试或可选工具。
  final List<String> dependencies;

  /// 仅在已审查的源码子集不再使用某依赖时排除它。
  final List<String> excludedDependencies;

  /// 与上述依赖一同排除的 Java 子目录，路径相对仓库根目录。
  final List<String> excludedSourceSubtrees;

  /// 已审查外部依赖；固定版本与来源属性必须同时匹配。
  final List<RepositoryDependency> externalDependencies;

  const RepositoryModule(this.id, this.dependencies,
      {this.externalDependencies = const [],
      this.excludedDependencies = const [],
      this.excludedSourceSubtrees = const []});
}

/// 独立工程所需的外部 Maven 制品，记录来源属性并固定生成版本。
class RepositoryDependency {
  final String group;
  final String artifact;
  final String version;
  final String property;

  /// 直接编译所选源码仍需要该依赖，Maven 不把它传递给下游消费者。
  final bool optional;

  /// 已审查的传递依赖排除，必须与来源 POM 精确一致并写入生成 POM。
  final List<String> exclusions;
  const RepositoryDependency(
      this.group, this.artifact, this.version, this.property,
      {this.optional = false, this.exclusions = const []});
  Map<String, Object> toJson() => {
        'groupId': group,
        'artifactId': artifact,
        'version': version,
        'sourceProperty': property,
        if (optional) 'optional': true,
        if (exclusions.isNotEmpty) 'exclusions': exclusions,
      };
}

/// 当前房间实现的源码闭包；不能据此声称其他模块已经支持生成。
const roomRepositoryModules = [
  RepositoryModule('zero-core', []),
  RepositoryModule('zero-actor', ['zero-core']),
  RepositoryModule('zero-room', ['zero-actor']),
];

/// 工程直接编译协议源码，包括 NativeMemoryZeroBuffer。声明 JNA 不会启用原生缓冲区。
/// 依赖此模块的配方共用这份声明，纯房间或监控工程无需额外引入 JNA。
const protocolRepositoryModule = RepositoryModule('zero-protocol', ['zero-core'],
    externalDependencies: [
      RepositoryDependency('net.java.dev.jna', 'jna', '5.19.1', 'jna.version',
          optional: true),
    ]);

const _redisDataRepositoryModule = RepositoryModule('zero-data-redis', [
  'zero-data',
  'zero-cache'
], externalDependencies: [
  RepositoryDependency('redis.clients', 'jedis', '8.0.2', 'jedis.version'),
]);

/// 认证与房间实现闭包；模块来自所选工作树，驱动来自固定 Maven 坐标。
const accountRepositoryModules = [
  ...roomRepositoryModules,
  protocolRepositoryModule,
  RepositoryModule('zero-data', ['zero-core', 'zero-protocol']),
  RepositoryModule('zero-cache', ['zero-core']),
  RepositoryModule('zero-auth', ['zero-data']),
  RepositoryModule('zero-data-postgresql', [
    'zero-data'
  ], externalDependencies: [
    RepositoryDependency('com.zaxxer', 'HikariCP', '7.1.0', 'hikari.version'),
    RepositoryDependency(
        'org.postgresql', 'postgresql', '42.7.13', 'postgresql.jdbc.version'),
  ]),
  _redisDataRepositoryModule,
  RepositoryModule('zero-auth-redis', ['zero-auth', 'zero-data-redis']),
];

/// 通用 JSON 文档 CRUD 所需源码闭包；只包含已审查的 data envelope 与 JSON API。
const jsonDataRepositoryModules = [
  RepositoryModule('zero-core', []),
  protocolRepositoryModule,
  RepositoryModule('zero-data', ['zero-core', 'zero-protocol']),
  RepositoryModule('zero-data-json', [
    'zero-data'
  ], externalDependencies: [
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
];

/// 通用 PostgreSQL JSON CRUD 所需源码闭包；复用 JSON API 与 JDBC envelope store。
const postgresqlDataRepositoryModules = [
  RepositoryModule('zero-core', []),
  protocolRepositoryModule,
  RepositoryModule('zero-data', ['zero-core', 'zero-protocol']),
  RepositoryModule('zero-data-json', [
    'zero-data'
  ], externalDependencies: [
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
  RepositoryModule('zero-data-postgresql', [
    'zero-data'
  ], externalDependencies: [
    RepositoryDependency('com.zaxxer', 'HikariCP', '7.1.0', 'hikari.version'),
    RepositoryDependency(
        'org.postgresql', 'postgresql', '42.7.13', 'postgresql.jdbc.version'),
  ]),
];

/// 通用Mongo来源声明；无业务模块/源码排除，两类真实装配复用。
const mongoProviderRepositoryModule = RepositoryModule('zero-data-mongo', [
  'zero-data',
  'zero-data-json'
], externalDependencies: [
  RepositoryDependency(
      'org.mongodb', 'mongodb-driver-sync', '5.9.2', 'mongodb.driver.version'),
]);

/// 通用Mongo JSON CRUD仅包含中立数据能力。
const mongoDataRepositoryModules = [
  RepositoryModule('zero-core', []),
  protocolRepositoryModule,
  RepositoryModule('zero-data', ['zero-core', 'zero-protocol']),
  RepositoryModule('zero-data-json', [
    'zero-data'
  ], externalDependencies: [
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
  mongoProviderRepositoryModule,
];

/// 通用 Redis JSON CRUD 的源码闭包，缓存 SPI 由 Redis 模块传递引入。
const redisDataRepositoryModules = [
  RepositoryModule('zero-core', []),
  protocolRepositoryModule,
  RepositoryModule('zero-data', ['zero-core', 'zero-protocol']),
  RepositoryModule('zero-data-json', [
    'zero-data'
  ], externalDependencies: [
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
  RepositoryModule('zero-cache', ['zero-core']),
  _redisDataRepositoryModule,
];

/// 保持 NIO 源码、独立房间模板及其依赖锁版本一致，升级时也要复核制品摘要。
const repositoryNettyVersion = '4.2.19.Final';

/// 四种存储共用的 HTTP 源码闭包；明确生成 NIO，不启用原仓库 linux-native profile。
const networkRuntimeRepositoryModules = [
  RepositoryModule('zero-event', ['zero-core']),
  RepositoryModule('zero-security', ['zero-core']),
  RepositoryModule('zero-runtime', ['zero-core']),
  RepositoryModule('zero-runtime-bootstrap', ['zero-runtime']),
  RepositoryModule('zero-net', [
    'zero-core',
    'zero-protocol',
    'zero-event',
    'zero-security'
  ], externalDependencies: [
    RepositoryDependency('io.netty', 'netty-transport-classes-epoll',
        repositoryNettyVersion, 'netty.version'),
    RepositoryDependency(
        'io.netty', 'netty-transport', repositoryNettyVersion, 'netty.version'),
    RepositoryDependency(
        'io.netty', 'netty-codec', repositoryNettyVersion, 'netty.version'),
    RepositoryDependency(
        'io.netty', 'netty-handler', repositoryNettyVersion, 'netty.version'),
    RepositoryDependency(
        'io.netty', 'netty-codec-http', repositoryNettyVersion, 'netty.version'),
  ]),
];

/// 通用RPC传输的共享来源声明；Query与自定义Service共用，不引入固定Query运行入口。
const kafkaRpcRepositoryModules = [
  RepositoryModule('zero-rpc-common', ['zero-core']),
  RepositoryModule('zero-rpc',
      ['zero-rpc-common', 'zero-security', 'zero-actor', 'zero-protocol']),
  RepositoryModule('zero-rpc-kafka', [
    'zero-rpc',
    'zero-security'
  ], externalDependencies: [serviceKafkaClientDependency]),
];

const serviceKafkaClientDependency = RepositoryDependency(
    'org.apache.kafka', 'kafka-clients', '4.2.0', 'kafka.clients.version');

const serviceQuartzDependencies = [
  RepositoryDependency('org.quartz-scheduler', 'quartz', '2.5.1',
      'generated.quartz.version', exclusions: ['org.slf4j:slf4j-api']),
  RepositoryDependency('org.slf4j', 'slf4j-api', '2.0.17',
      'generated.slf4j.version'),
  RepositoryDependency('org.slf4j', 'slf4j-simple', '2.0.17',
      'generated.slf4j.version'),
];

const _logRepositoryModule =
    RepositoryModule('zero-log', ['zero-core', 'zero-monitor']);
const _monitorRepositoryModule =
    RepositoryModule('zero-monitor', ['zero-core']);

/// 按职责选择的有限来源目录；实际输出由能力贡献的requiredModules取闭包。
/// 排行经actor依赖core，聊天/好友和Boss均不依赖房间、数据库或网络。
const _kcpRepositoryModule = RepositoryModule('zero-net-kcp', [
  'zero-net'
], externalDependencies: [
  RepositoryDependency(
      'com.github.l42111996', 'kcp-base', '1.6.2', 'java-kcp.version',
      exclusions: ['io.netty:*', 'org.slf4j:*', 'org.jctools:*']),
]);

const serviceRepositoryModules = [
  _kcpRepositoryModule,
  ...jsonDataRepositoryModules,
  mongoProviderRepositoryModule,
  ...networkRuntimeRepositoryModules,
  ...kafkaRpcRepositoryModules,
  ...ownedServiceRepositoryModules,
  ...discoveryRepositoryModules,
  _redisDataRepositoryModule,
  _logRepositoryModule,
  _monitorRepositoryModule,
  foundationConfig,
  RepositoryModule('zero-log-otlp-http', [
    'zero-log'
  ], externalDependencies: [
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
  RepositoryModule('zero-state-sync', []),
  RepositoryModule('zero-actor', ['zero-core']),
  RepositoryModule('zero-cache', ['zero-core']),
  RepositoryModule('zero-social', ['zero-core']),
  RepositoryModule('zero-boss', ['zero-core']),
  RepositoryModule('zero-ranking', ['zero-actor']),
];

/// 生成的 gRPC 适配器所选依赖，保持 shaded Netty 与框架的 Netty 版本隔离。
const serviceGrpcDependencies = [
  RepositoryDependency(
      'io.grpc', 'grpc-netty-shaded', '1.85.1', 'grpc.version'),
  RepositoryDependency('io.grpc', 'grpc-protobuf', '1.85.1', 'grpc.version'),
  RepositoryDependency('io.grpc', 'grpc-stub', '1.85.1', 'grpc.version'),
];

/// 既有 owner 目录和通用服务共同审查同一个中立发现、Nacos SDK 源码闭包。
const discoveryRepositoryModules = [
  RepositoryModule('zero-discovery', ['zero-core']),
  RepositoryModule('zero-discovery-nacos', [
    'zero-discovery',
    'zero-core'
  ], externalDependencies: [
    RepositoryDependency(
        'com.alibaba.nacos', 'nacos-client', '3.2.3', 'nacos.client.version')
  ]),
];

/// 状态租约/提交端口的同一来源元数据，固定原型与自定义组合共用。
const ownershipRepositoryModules = [
  RepositoryModule('zero-ownership', ['zero-core']),
  RepositoryModule('zero-ownership-rpc', ['zero-ownership', 'zero-rpc']),
  RepositoryModule('zero-ownership-postgresql', [
    'zero-ownership'
  ], externalDependencies: [
    RepositoryDependency(
        'org.postgresql', 'postgresql', '42.7.13', 'postgresql.jdbc.version'),
  ]),
];

/// 通用服务自行选择池，不引入旧owner prototype的Kafka或发现组合。
const ownedServiceRepositoryModules = [
  ...ownershipRepositoryModules,
  RepositoryModule('zero-data-postgresql', [
    'zero-data'
  ], externalDependencies: [
    RepositoryDependency('com.zaxxer', 'HikariCP', '7.1.0', 'hikari.version'),
    RepositoryDependency(
        'org.postgresql', 'postgresql', '42.7.13', 'postgresql.jdbc.version'),
  ]),
];

/// HTTP 适配层共享已审查的 NIO 闭包。
const documentHttpRepositoryModules = [
  ...networkRuntimeRepositoryModules,
  RepositoryModule(
      'zero-data-json-http', ['zero-data-json', 'zero-net', 'zero-security']),
];

/// 无数据域依赖的诊断源码闭包。
const networkProbeRepositoryModules = [
  RepositoryModule('zero-core', []),
  protocolRepositoryModule,
  ...networkRuntimeRepositoryModules,
  RepositoryModule('zero-protocol-json', [
    'zero-protocol'
  ], externalDependencies: [
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
  _kcpRepositoryModule,
  RepositoryModule(
      'zero-net-probe', ['zero-net', 'zero-net-kcp', 'zero-protocol-json']),
];

/// 玩家档案与结算所需的认证、房间、玩家和 MongoDB 模块依赖闭包。
const mongoGameRepositoryModules = [
  ...accountRepositoryModules,
  RepositoryModule('zero-rpc-common', ['zero-core']),
  RepositoryModule('zero-security', ['zero-core']),
  RepositoryModule('zero-rpc',
      ['zero-rpc-common', 'zero-security', 'zero-actor', 'zero-protocol']),
  RepositoryModule('zero-game', ['zero-rpc', 'zero-core', 'zero-actor']),
  RepositoryModule('zero-player',
      ['zero-core', 'zero-actor', 'zero-game', 'zero-data', 'zero-cache']),
  RepositoryModule('zero-game-persistence', ['zero-player', 'zero-room']),
  RepositoryModule('zero-data-json', [
    'zero-data'
  ], externalDependencies: [
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
  mongoProviderRepositoryModule,
  RepositoryModule('zero-game-persistence-mongo', [
    'zero-game-persistence'
  ], externalDependencies: [
    RepositoryDependency('org.mongodb', 'mongodb-driver-sync', '5.9.2',
        'mongodb.driver.version'),
  ]),
  RepositoryModule('zero-outbox-kafka', [
    'zero-game-persistence',
    'zero-log',
    'zero-monitor'
  ], externalDependencies: [
    RepositoryDependency(
        'org.apache.kafka', 'kafka-clients', '4.2.0', 'kafka.clients.version'),
    RepositoryDependency(
        'com.google.code.gson', 'gson', '2.13.2', 'gson.version'),
  ]),
  _logRepositoryModule,
  _monitorRepositoryModule,
];

/// 已读取的不可变快照；输出中不包含来源机器的绝对目录。
class RepositorySourceSnapshot {
  /// 依赖顺序排列的模块清单。
  final List<RepositoryModule> modules;

  /// 当前工作树的精确源码和来源 POM；UTF-8 文本保留换行。
  final List<GeneratedProjectFile> files;

  /// 文件摘要、许可证和构建适配说明。
  final String manifest;

  final List<RepositoryDependency> generatedDependencies;

  const RepositorySourceSnapshot(this.modules, this.files, this.manifest,
      {this.generatedDependencies = const []});

  /// 外部依赖按坐标去重并保持首次出现顺序；冲突不能由后来的模块覆盖。
  /// 返回不可变列表，不修改来源；版本、来源属性、可选性或排除规则冲突时拒绝生成。
  List<RepositoryDependency> get externalDependencies =>
      _collectExternalDependencies(modules, generatedDependencies);
}

/// 共享来源准入：仅检查实际选中的闭包，未选能力不影响当前工程。
/// exclusions 是集合语义；比较时排序副本，保留输出与调用方数据的顺序。
List<RepositoryDependency> _collectExternalDependencies(
    Iterable<RepositoryModule> modules,
    [List<RepositoryDependency> generated = const []]) {
  final values = <String, RepositoryDependency>{};
  final declarations = <String, String>{};
  final owners = <String, String>{};
  for (final module in [
    ...modules,
    if (generated.isNotEmpty)
      RepositoryModule('generated-adapters', const [],
          externalDependencies: generated),
  ]) {
    for (final item in module.externalDependencies) {
      final key = '${item.group}:${item.artifact}';
      final exclusions = item.exclusions.toSet().toList()..sort();
      final declaration = jsonEncode([item.version, item.property, item.optional, exclusions]);
      if (declarations.containsKey(key) && declarations[key] != declaration) {
        throw ProjectGenerationException(
            '组合来源依赖冲突：$key（${owners[key]} 与 ${module.id}），'
            '请统一版本、来源属性、可选性与排除规则后重新审查。');
      }
      declarations[key] = declaration;
      owners.putIfAbsent(key, () => module.id);
      values.putIfAbsent(key, () => item);
    }
  }
  return List.unmodifiable(values.values);
}

/// 只读取声明的 Java 源码闭包，拒绝链接、依赖漂移和未支持的资源。
class RepositorySourceLoader {
  /// 注册实现可用模块；未知模块不会隐式加入输出。
  final List<RepositoryModule> modules;

  const RepositorySourceLoader({this.modules = roomRepositoryModules});

  /// 从明确选择的仓库读取快照，不构建、不写文件、不修改全局环境。
  /// 返回确定性只读快照；缺文件、越界、依赖漂移或超预算时抛出异常。
  Future<RepositorySourceSnapshot> load(String repositoryRoot,
      {List<String> selected = const ['zero-room'],
      List<RepositoryDependency> generatedDependencies = const []}) async {
    final root = path.normalize(path.absolute(repositoryRoot));
    final reader = _SourceReader(root);
    final ordered = _closure(selected);
    final dependencies =
        _collectExternalDependencies(ordered, generatedDependencies);
    final files = <GeneratedProjectFile>[];
    final records = <Map<String, Object>>[];
    final rootPom = await reader.read('pom.xml');
    final document = XmlDocument.parse(rootPom).rootElement;
    if (_text(document, 'groupId') != 'group.zn.zero' ||
        _text(document, 'artifactId') != 'zero-server') {
      throw const ProjectGenerationException('请选择 zeroServer 仓库根目录。');
    }
    final version = _text(document, 'version');
    if (version.isEmpty) throw const ProjectGenerationException('来源 POM 缺少版本。');
    void add(String origin, String output, String contents) {
      final digest = sha256.convert(utf8.encode(contents)).toString();
      records
          .add({'sourcePath': origin, 'outputPath': output, 'sha256': digest});
      files.add(GeneratedProjectFile(
          path: output, contents: contents, sourceRef: 'repository:$origin'));
    }

    add('pom.xml', 'provenance/repository/pom.xml', rootPom);
    _validateDependencies(document, const [], version);
    add('LICENSE', 'vendor/LICENSE', await reader.read('LICENSE'));
    for (final parent in ['zero-parent', 'zero-bom']) {
      final contents = await reader.read('$parent/pom.xml');
      final parentDocument = XmlDocument.parse(contents).rootElement;
      _validateDependencies(parentDocument, const [], version);
      if (parent == 'zero-parent') {
        for (final dependency in [
          ...ordered.expand((module) => module.externalDependencies),
          ...generatedDependencies.where((item) => item == serviceKafkaClientDependency),
        ]) {
          if (parentDocument
                  .getElement('properties')
                  ?.getElement(dependency.property)
                  ?.innerText
                  .trim() !=
              dependency.version) {
            throw ProjectGenerationException(
                '外部依赖 ${dependency.artifact} 版本已变化，需要重新审查。');
          }
        }
      }
      add('$parent/pom.xml', 'provenance/repository/$parent/pom.xml', contents);
    }
    for (final module in ordered) {
      await _readModule(reader, module, version, add);
    }
    records.sort((a, b) =>
        (a['sourcePath'] as String).compareTo(b['sourcePath'] as String));
    final manifest = const JsonEncoder.withIndent('  ').convert({
      'schema': 'zero.prototype.repository-source',
      'schemaVersion': '1.0.0',
      'source': 'selected-local-working-tree',
      'version': version,
      'snapshotSha256':
          sha256.convert(utf8.encode(jsonEncode(records))).toString(),
      'license': 'vendor/LICENSE',
      'externalDependencies': [
        for (final dependency in dependencies) dependency.toJson(),
      ],
      'modules': [
        for (final module in ordered)
          {
            'id': module.id,
            'dependencies': module.dependencies,
            if (module.excludedDependencies.isNotEmpty)
              'excludedDependencies': module.excludedDependencies,
            if (module.excludedSourceSubtrees.isNotEmpty)
              'excludedSourceSubtrees': module.excludedSourceSubtrees,
            'coordinate': 'group.zn.zero:${module.id}:$version',
            'sourceRoot': 'vendor/${module.id}/src/main/java',
          }
      ],
      'buildAdaptation':
          'Declared module source roots compile in the generated application; '
              'original POMs are provenance only. No inherited repository plugins or local artifacts.',
      'files': records,
    });
    return RepositorySourceSnapshot(
        List.unmodifiable(ordered), List.unmodifiable(files), manifest,
        generatedDependencies: List.unmodifiable(generatedDependencies));
  }

  Future<void> _readModule(_SourceReader reader, RepositoryModule module,
      String version, void Function(String, String, String) add) async {
    final pom = await reader.read('${module.id}/pom.xml');
    final document = XmlDocument.parse(pom).rootElement;
    final parent = document.getElement('parent');
    if (_text(document, 'artifactId') != module.id ||
        parent == null ||
        _text(parent, 'groupId') != 'group.zn.zero' ||
        _text(parent, 'artifactId') != 'zero-parent' ||
        _text(parent, 'version') != version) {
      throw ProjectGenerationException('${module.id} 的坐标或父版本与已审查来源不一致。');
    }
    _validateDependencies(document, module.dependencies, version,
        external: module.externalDependencies,
        excludedDependencies: module.excludedDependencies,
        nettyNio: module.id == 'zero-net');
    add('${module.id}/pom.xml', 'provenance/repository/${module.id}/pom.xml',
        pom);
    final sourceRoot = '${module.id}/src/main/java';
    final javaFiles = await reader.javaFiles(sourceRoot,
        excludedSubtrees: module.excludedSourceSubtrees);
    if (javaFiles.isEmpty)
      throw ProjectGenerationException('${module.id} 没有 Java 源码。');
    if (await FileSystemEntity.type(
            path.join(reader.root, module.id, 'src', 'main', 'resources'),
            followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw ProjectGenerationException('${module.id} 新增了资源目录，需要先声明资源生成规则。');
    }
    for (final source in javaFiles) {
      add(source, 'vendor/$source', await reader.read(source));
    }
  }

  List<RepositoryModule> _closure(List<String> selected) {
    final byId = <String, RepositoryModule>{};
    for (final module in modules) {
      if (!RegExp(r'^zero-[a-z][a-z0-9-]*$').hasMatch(module.id) ||
          byId.containsKey(module.id)) {
        throw const ProjectGenerationException('实现模块 ID 非法或重复。');
      }
      byId[module.id] = module;
    }
    final visiting = <String>{};
    final visited = <String>{};
    final result = <RepositoryModule>[];
    void visit(String id) {
      if (visited.contains(id)) return;
      final module = byId[id];
      if (module == null) throw ProjectGenerationException('模块 $id 未注册实现来源。');
      if (!visiting.add(id)) throw ProjectGenerationException('模块依赖存在环：$id。');
      for (final dependency in [...module.dependencies]..sort()) {
        visit(dependency);
      }
      visiting.remove(id);
      visited.add(id);
      result.add(module);
    }

    for (final id in [...selected]..sort()) {
      visit(id);
    }
    if (result.isEmpty) throw const ProjectGenerationException('必须选择实现模块。');
    return result;
  }

  void _validateDependencies(
      XmlElement pom, List<String> expected, String version,
      {List<RepositoryDependency> external = const [],
      List<String> excludedDependencies = const [],
      bool nettyNio = false}) {
    if (nettyNio) {
      _validateNettyNativeProfile(pom);
    } else if (pom
            .getElement('profiles')
            ?.findAllElements('dependencies')
            .isNotEmpty ??
        false) {
      throw const ProjectGenerationException('来源新增了 profile 依赖，需要重新审查实现闭包。');
    }
    final actual = <String>[];
    final actualExternal = <String>[];
    for (final dependency
        in pom.getElement('dependencies')?.findElements('dependency') ??
            <XmlElement>[]) {
      if (_text(dependency, 'scope') == 'test') continue;
      final registered = external
          .where((item) =>
              item.group == _text(dependency, 'groupId') &&
              item.artifact == _text(dependency, 'artifactId'))
          .toList();
      final isExternal = registered.length == 1;
      // 未声明 optional 的坐标必须继续省略它，不能因为协议支持 JNA 就放宽全部模块。
      final optional = dependency.findElements('optional').toList();
      final expectsOptional = isExternal && registered.single.optional;
      if (expectsOptional
          ? optional.length != 1 || optional.single.innerText.trim() != 'true'
          : optional.isNotEmpty) {
        throw ProjectGenerationException(
            '依赖 ${_text(dependency, 'artifactId')} 的 optional 声明与来源审查不一致。');
      }
      final exclusions = dependency
              .getElement('exclusions')
              ?.findElements('exclusion')
              .map((e) => '${_text(e, 'groupId')}:${_text(e, 'artifactId')}')
              .toList() ??
          <String>[];
      final reviewedExclusions =
          isExternal ? [...registered.single.exclusions] : <String>[];
      exclusions.sort();
      reviewedExclusions.sort();
      if (jsonEncode(exclusions) != jsonEncode(reviewedExclusions)) {
        throw const ProjectGenerationException('传递依赖排除与审查清单不一致。');
      }
      final allowedVersions = isExternal
          ? [
              registered.single.version,
              '\${' + registered.single.property + '}'
            ]
          : [version, r'${project.version}'];
      if ((!isExternal && _text(dependency, 'groupId') != 'group.zn.zero') ||
          _text(dependency, 'scope').isNotEmpty ||
          dependency.getElement('classifier') != null ||
          (dependency.getElement('version') != null &&
              !allowedVersions.contains(_text(dependency, 'version'))) ||
          (isExternal && dependency.getElement('version') == null) ||
          dependency.getElement('type') != null) {
        throw const ProjectGenerationException('来源出现未声明的外部依赖或依赖类型，请先补齐生成规则。');
      }
      if (isExternal) {
        actualExternal
            .add('${registered.single.group}:${registered.single.artifact}');
      } else {
        actual.add(_text(dependency, 'artifactId'));
      }
    }
    actual.sort();
    final reviewedModules = [...expected, ...excludedDependencies]..sort();
    if (jsonEncode(actual) != jsonEncode(reviewedModules)) {
      throw const ProjectGenerationException('来源模块依赖已变化，需要重新审查实现闭包。');
    }
    actualExternal.sort();
    if (jsonEncode(actualExternal) !=
        jsonEncode(
            external.map((item) => '${item.group}:${item.artifact}').toList()
              ..sort())) {
      throw const ProjectGenerationException('外部依赖清单与声明不一致。');
    }
  }

  /// 只排除已审查的原生运行库，其他 profile 漂移仍阻断；生成物固定 NIO。
  void _validateNettyNativeProfile(XmlElement pom) {
    final profiles =
        pom.getElement('profiles')?.findElements('profile').toList() ?? [];
    final expected = {
      'groupId': 'io.netty',
      'artifactId': 'netty-transport-native-epoll',
      'version': r'${netty.version}',
      'scope': 'runtime',
    };
    if (profiles.length != 1 ||
        _text(profiles.single, 'id') != 'linux-native' ||
        profiles.single.childElements.any((element) =>
            !{'id', 'dependencies'}.contains(element.name.local))) {
      throw const ProjectGenerationException(
          'Netty profile 已变化，需要重新审查 NIO 闭包。');
    }
    final dependencies = profiles.single
            .getElement('dependencies')
            ?.findElements('dependency')
            .toList() ??
        [];
    final classifiers = <String>[];
    for (final dependency in dependencies) {
      if (dependency.childElements.length != 5 ||
          expected.entries
              .any((entry) => _text(dependency, entry.key) != entry.value)) {
        throw const ProjectGenerationException('Netty 原生依赖已变化，需要重新审查。');
      }
      classifiers.add(_text(dependency, 'classifier'));
    }
    classifiers.sort();
    if (jsonEncode(classifiers) !=
        jsonEncode(['linux-aarch_64', 'linux-x86_64'])) {
      throw const ProjectGenerationException('Netty 原生平台清单已变化，需要重新审查。');
    }
  }

  String _text(XmlElement element, String name) =>
      element.getElement(name)?.innerText.trim() ?? '';
}

/// 有界文件读取；逐层拒绝链接，避免通过模块目录或中间路径逃逸。
class _SourceReader {
  static const _maxFileBytes = 2 * 1024 * 1024;
  static const _maxTotalBytes = 32 * 1024 * 1024;
  static const _maxFiles = 2000;

  final String root;
  int _bytes = 0;
  int _files = 0;
  _SourceReader(this.root);

  Future<void> _check(String relative, FileSystemEntityType expected) async {
    if (path.isAbsolute(relative) || path.split(relative).contains('..')) {
      throw const ProjectGenerationException('实现来源路径不安全。');
    }
    final target = path.join(root, relative);
    var current = path.rootPrefix(target);
    final segments = path.split(target).skip(1).toList();
    for (var i = 0; i < segments.length; i++) {
      current = path.join(current, segments[i]);
      final type = await FileSystemEntity.type(current, followLinks: false);
      final wanted =
          i == segments.length - 1 ? expected : FileSystemEntityType.directory;
      if (type != wanted)
        throw ProjectGenerationException('来源文件缺失、类型不符或含链接：$relative。');
    }
    final resolvedRoot = await Directory(root).resolveSymbolicLinks();
    final resolved = await File(target).resolveSymbolicLinks();
    if (!path.isWithin(resolvedRoot, resolved)) {
      throw const ProjectGenerationException('来源路径超出所选仓库。');
    }
  }

  Future<String> read(String relative) async {
    await _check(relative, FileSystemEntityType.file);
    if (++_files > _maxFiles) {
      throw const ProjectGenerationException('实现来源超过文件大小或数量预算。');
    }
    final file = File(path.join(root, relative));
    final remainingBytes = _maxTotalBytes - _bytes;
    final limit = min(_maxFileBytes, remainingBytes);
    final input = BytesBuilder(copy: false);
    // 实际读到上限加一个探测字节，文件增长也不能扩大读取预算。
    await for (final chunk in file.openRead(0, limit + 1)) {
      input.add(chunk);
    }
    if (input.length > _maxFileBytes) {
      throw const ProjectGenerationException('实现来源超过文件大小或数量预算。');
    }
    if (input.length > remainingBytes) {
      throw const ProjectGenerationException('实现来源超过总大小预算。');
    }
    _bytes += input.length;
    final bytes = input.takeBytes();
    var contents = utf8.decode(bytes);
    if (bytes.length >= 3 &&
        bytes[0] == 239 &&
        bytes[1] == 187 &&
        bytes[2] == 191) {
      contents = '\uFEFF$contents';
    }
    return contents;
  }

  Future<List<String>> javaFiles(String relative,
      {List<String> excludedSubtrees = const []}) async {
    await _check(relative, FileSystemEntityType.directory);
    final result = <String>[];
    await for (final entry in Directory(path.join(root, relative))
        .list(recursive: true, followLinks: false)) {
      if (entry is Link) throw const ProjectGenerationException('源码目录中包含链接。');
      if (entry is! File) continue;
      if (!entry.path.endsWith('.java')) {
        throw const ProjectGenerationException('Java 源码目录出现未声明的文件类型。');
      }
      final source =
          path.relative(entry.path, from: root).replaceAll('\\', '/');
      if (excludedSubtrees.any((subtree) => path.isWithin(
          path.normalize(path.join(root, subtree)), entry.path))) {
        continue;
      }
      result.add(source);
      if (result.length > _maxFiles)
        throw const ProjectGenerationException('源码文件数量超过预算。');
    }
    result.sort();
    return result;
  }
}
