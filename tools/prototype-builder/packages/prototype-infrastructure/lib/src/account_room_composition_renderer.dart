import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'account_project_renderer.dart';
import 'account_room_composition_java.dart';
import 'account_room_composition_readme.dart';
import 'account_room_composition_runtime.dart';
import 'account_room_lifecycle_support.dart';
import 'account_room_ingress_metrics.dart';
import 'account_room_ingress_tests.dart';
import 'account_room_delivery_tests.dart';
import 'generated_diagnostic_logging.dart';
import 'config_csv_java.dart';
import 'generated_project_quality.dart';
import 'monitor_assets.dart';
import 'repository_source_snapshot.dart';

/// 账号/房间组合装配：以账号配方为基座，追加配置、监控与容量规则。
///
/// 所有被替换的基线文件必须存在且只出现一次；缺少锚点直接失败，
/// 不输出“看起来完整”的半组合工程。
class AccountRoomCompositionProjectRenderer implements ProjectRendererPort {
  /// 写入前固定的真实生产源码及来源 POM。
  final RepositorySourceSnapshot snapshot;
  const AccountRoomCompositionProjectRenderer(this.snapshot);

  static const _source = 'repository.account-room-composition';

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final composition = AccountRoomCompositionPlan.resolve(blueprint);
    if (composition.blockers.isNotEmpty) {
      throw ProjectGenerationException(composition.blockers.first);
    }
    final monitor = composition.monitor;
    final profileId = composition.profileId!;
    final config = composition.hasConfig;
    _requireModules(composition.features);
    final base = AccountProjectRenderer(snapshot, compositionBase: true)
        .render(blueprint, plan, catalog);
    final ttl = const RuntimeProfileSupport().sessionTtlMillis(blueprint);
    final namespace = sha256
        .convert(utf8.encode(blueprint.project.id))
        .toString()
        .substring(0, 24);
    final refs = blueprint.requirements.nodes
        .map((node) => node.id)
        .toList(growable: false);
    GeneratedProjectFile file(String path, String contents,
            [String source = _source]) =>
        GeneratedProjectFile(
            path: path,
            contents: contents
                .replaceAll('@TTL@', '$ttl')
                .replaceAll('@NAMESPACE@', namespace),
            sourceRef: source,
            requirementRefs: refs);
    final replacements =
        _baseReplacements(blueprint, composition, ttl, namespace);
    final files = <GeneratedProjectFile>[];
    final seen = <String>{};
    void add(GeneratedProjectFile item) {
      if (!seen.add(item.path)) {
        throw ProjectGenerationException('账号/房间组合出现重复路径：${item.path}');
      }
      files.add(item);
    }

    for (final item in base.files) {
      if (item.path == 'reports/file-ownership.json') continue;
      final replacement = replacements.remove(item.path);
      if (replacement != null) {
        add(file(item.path, replacement));
        continue;
      }
      if (item.path == 'README.md') {
        add(file(item.path,
            '${item.contents}\n${accountRoomCompositionReadme(config: config, monitoring: composition.hasMonitor)}'));
        continue;
      }
      if (item.path == 'contracts/identity-access.json') {
        add(file(item.path,
            _identityContract(item.contents, profileId, monitor, config)));
        continue;
      }
      if (item.path == 'verification/dependency-lock.json') {
        add(file(item.path, withDiagnosticDependencyLock(item.contents)));
        continue;
      }
      if (item.path == 'pom.xml') {
        // 装配层只注入共享 quality profile，规则文本仍由 generated_project_quality 持有。
        add(file(item.path,
            withGeneratedQualityProfile(withDiagnosticLogging(item.contents))));
        continue;
      }
      add(item);
    }
    if (replacements.isNotEmpty) {
      throw ProjectGenerationException(
          '账号/房间组合缺少基线文件：${replacements.keys.join('、')}');
    }

    for (final item in _additionalFiles(blueprint, composition, file)) {
      add(item);
    }
    add(file('reports/file-ownership.json', _ownershipJson(files)));
    return GeneratedProject(
        projectId: blueprint.project.id, profileId: profileId, files: files);
  }

  /// 基础组合根替换由同一能力计划驱动，所有锚点仍必须在基座出现。
  Map<String, String> _baseReplacements(BlueprintDocument blueprint,
      AccountRoomCompositionPlan composition, int ttl, String namespace) {
    final config = composition.hasConfig;
    final monitor = composition.monitor;
    final profileId = composition.profileId!;
    return <String, String>{
      'src/main/java/group/zn/zero/prototype/LoginServer.java':
          accountRoomLoginLifecycleTemplate(),
      'src/main/java/group/zn/zero/prototype/ServerEndpoint.java': composition
              .hasMonitor
          ? accountRoomIngressEndpoint(accountRoomEndpointLifecycleTemplate())
          : accountRoomEndpointLifecycleTemplate(),
      'src/main/java/group/zn/zero/prototype/PrototypeServer.java':
          accountRoomCompositionServerTemplate(
              config: config, monitoring: composition.hasMonitor),
      'src/main/java/group/zn/zero/prototype/RoomService.java':
          accountRoomCapacityRoomServiceTemplate(),
      'src/main/java/group/zn/zero/prototype/Room.java':
          accountRoomCapacityRoomTemplate(),
      'configuration/runtime-profile.json': _runtimeProfile(
          blueprint, ttl, namespace, profileId, monitor, config),
      'verification/minimal-protocol-client-plan.json':
          _clientPlan(blueprint, composition),
    };
  }

  /// 追加配置、监控、诊断、关闭与验收贡献；不重复装配基线业务。
  List<GeneratedProjectFile> _additionalFiles(
      BlueprintDocument blueprint,
      AccountRoomCompositionPlan composition,
      GeneratedProjectFile Function(String, String) file) {
    final config = composition.hasConfig;
    final monitor = composition.monitor;
    final profileId = composition.profileId!;
    final files = <GeneratedProjectFile>[];
    final add = files.add;
    final schemaText = config ? accountRoomRulesSchema().toText() : null;
    final monitorText = monitor?.toText();
    add(file('src/main/resources/simplelogger.properties',
        diagnosticLoggingProperties));
    add(file('src/main/java/group/zn/zero/prototype/ShutdownActions.java',
        accountRoomShutdownTemplate));
    add(file(
        'src/test/java/group/zn/zero/prototype/CompositionProcessProbe.java',
        composition.hasMonitor
            ? accountRoomProcessProbeTemplate
            : accountRoomProcessProbeTemplate.replaceFirst(
                'server.start(port, 0);', 'server.start(port);')));
    add(file(
        'src/test/java/group/zn/zero/prototype/DeliveryContractTest.java',
        composition.hasMonitor
            ? accountRoomDeliveryTestTemplate
            : accountRoomDeliveryTestTemplate.replaceFirst(
                'game.start(0, 0)', 'game.start(0)')));
    if (monitor != null) files.addAll(_monitorFiles(monitor, file));
    add(file('src/main/java/group/zn/zero/prototype/StartupFailure.java',
        accountRoomStartupFailureTemplate));
    add(file('src/main/java/group/zn/zero/prototype/config/RoomRules.java',
        accountRoomRulesTemplate));
    add(file('src/test/java/group/zn/zero/prototype/RoomCapacityTest.java',
        accountRoomCapacityTestTemplate(config: config)));
    add(file('src/test/java/group/zn/zero/prototype/RoomReconnectTest.java',
        accountRoomReconnectTestTemplate));
    add(file(
        'src/test/java/group/zn/zero/prototype/CompositionContractTest.java',
        accountRoomCompositionContractTestTemplate(config: config)));
    add(file(
        'src/test/java/group/zn/zero/prototype/ServerEndpointContractTest.java',
        accountRoomCompositionEndpointContractTestTemplate()));
    if (composition.config != null)
      files.addAll(_configFiles(composition.config!, file));
    add(file('reports/account-room-composition-manifest.json',
        _manifest(blueprint, profileId, monitor, monitorText, schemaText)));
    appendGeneratedQualityFiles(files, file);
    return files;
  }

  /// 监控能力独占采样、接入计数、验收与外部观测资产；关闭时无此贡献。
  List<GeneratedProjectFile> _monitorFiles(MonitorSchema monitor,
      GeneratedProjectFile Function(String, String) file) {
    final files = <GeneratedProjectFile>[];
    final add = files.add;
    add(file('monitor-schema.json', monitor.toText()));
    add(file('src/main/java/group/zn/zero/prototype/monitor/GameMonitor.java',
        accountRoomGameMonitorTemplate(monitor.sampleIntervalMillis)));
    add(file(
        'src/main/java/group/zn/zero/prototype/monitor/GameIngressMetrics.java',
        accountRoomIngressMetricsTemplate));
    add(file(
        'src/test/java/group/zn/zero/prototype/GameIngressContractTest.java',
        accountRoomIngressTestTemplate));
    add(file(
        'src/test/java/group/zn/zero/prototype/monitor/GameMonitorContractTest.java',
        accountRoomGameMonitorTestTemplate));
    add(file('observability/prometheus.yml.example', monitorPrometheus));
    add(file('observability/rules.yml', monitorRules(monitor)));
    add(file('observability/rules-test.yml', monitorRuleTests(monitor)));
    add(file(
        'observability/dashboard.json', monitorDashboard(gameIngress: true)));
    add(file('observability/README.md', _observabilityReadme));
    return files;
  }

  /// 配置能力独占强类型表、加载器与样例，消费已验证的同一 schema。
  List<GeneratedProjectFile> _configFiles(ConfigCsvSchema schema,
      GeneratedProjectFile Function(String, String) file) {
    final files = <GeneratedProjectFile>[];
    final add = files.add;
    final schemaText = schema.toText();
    final rules = schema.tables.single;
    final hash = sha256.convert(utf8.encode(schemaText)).toString();
    const java = 'src/main/java/group/zn/zero/prototype/config';
    add(file('config-schema.json', schemaText));
    add(file('$java/GameConfig.java', configCsvAggregate(schema, hash)));
    add(file('$java/ConfigReferences.java', configCsvReferences));
    add(file('$java/RoomRulesTable.java', accountRoomRulesTableTemplate));
    add(file('$java/${rules.rowClass}.java', configCsvRecord(rules)));
    add(file('$java/${rules.rowClass}Csv.java',
        configCsvTableLoader(rules, schema)));
    add(file('config/${rules.file}', _roomRulesSample()));
    return files;
  }

  /// 所有权清单在全部贡献合并后生成，避免追加文件遗漏。
  String _ownershipJson(List<GeneratedProjectFile> files) =>
      const JsonEncoder.withIndent('  ').convert({
        'schema': 'zero.prototype.file-ownership',
        'schemaVersion': '1.0.0',
        'files': [
          for (final item in files)
            {
              'path': item.path,
              'owner': item.owner.name,
              'sourceRef': item.sourceRef,
              'requirementRefs': item.requirementRefs,
              'conflictPolicy': 'fail'
            }
        ],
      });

  // 装配前验证源码闭包，避免缺少真实运行依赖时输出工程。
  void _requireModules(AccountRoomFeatures features) {
    final required = {
      'zero-auth',
      'zero-auth-redis',
      'zero-data-postgresql',
      'zero-data-mongo',
      'zero-game-persistence',
      'zero-player',
      'zero-room',
      if (features.monitoring) 'zero-monitor',
      if (features.monitoring) 'zero-runtime',
      if (features.monitoring) 'zero-runtime-bootstrap',
      if (features.config) 'zero-hot-update',
      if (features.config) 'zero-log',
    };
    if (!snapshot.modules
        .map((module) => module.id)
        .toSet()
        .containsAll(required)) {
      throw const ProjectGenerationException('账号/房间组合缺少认证、数据库、房间、监控或配置源码闭包。');
    }
  }

  /// 身份契约增加组合事实；不重写已存在的账号字段。
  String _identityContract(
      String base, String profileId, MonitorSchema? monitor, bool config) {
    final json = Map<String, dynamic>.from(jsonDecode(base) as Map);
    json['profile'] = profileId;
    if (monitor != null)
      json['monitor'] = {
        'process': 'PrototypeServer',
        'endpoint': '127.0.0.1',
        'authorization': 'bearer-required-on-every-request',
        'sampleIntervalMillis': monitor.sampleIntervalMillis,
        'businessMetrics': 'game-ingress-only',
        'ingress': _ingressContract,
      };
    json['roomRules'] = config
        ? {
            'source': 'config/${accountRoomRulesTable.file}',
            'env': 'ZERO_GAME_CONFIG_ROOT',
            'appliesTo': 'new-rooms-only',
            'reload': 'restart-required',
          }
        : {
            'source': 'fixed-default',
            'maxPlayers': 2,
            'reconnectWindowMillis': accountRoomFixedReconnectWindowMillis
          };
    json['roomReconnect'] = {
      'disconnect': 'seat-retained-until-window-expiry',
      'resume': 'any-room-command-from-the-same-account-within-window',
      'expirySweep': 'on-next-owner-command',
      'activeRoom': 'marked-only-never-released',
      'settlementGate': 'blocked-while-opponent-reconnectable',
      'settlementOutcome': 'finished-only',
      'errorCodes': ['OPPONENT_RECONNECTING'],
      'responseFields': ['disconnected', 'resumed']
    };
    if (config) {
      json['settlement'] = 'requires-exactly-two-participants';
    }
    return const JsonEncoder.withIndent('  ').convert(json);
  }

  String _runtimeProfile(BlueprintDocument blueprint, int ttl, String namespace,
          String profileId, MonitorSchema? monitor, bool config) =>
      const JsonEncoder.withIndent('  ').convert({
        'profile': profileId,
        'sessionTtlMillis': ttl,
        'redisNamespace': namespace,
        'processes': ['LoginServer', 'PrototypeServer'],
        'accountStorage': 'postgresql',
        'tokenStorage': 'redis',
        'roomStorage': 'memory',
        'gameDataStorage': 'mongodb',
        if (config)
          'roomRules': {
            'source': 'config/${accountRoomRulesTable.file}',
            'env': 'ZERO_GAME_CONFIG_ROOT',
            'appliesTo': 'new-rooms-only',
            'reload': 'restart-required',
            'range': 'maxPlayers 2..8; reconnectWindowMillis 1000..3600000'
          }
        else
          'roomRules': {
            'source': 'fixed-default',
            'maxPlayers': 2,
            'reconnectWindowMillis': accountRoomFixedReconnectWindowMillis
          },
        'roomReconnect': {
          'disconnect': 'seat-retained-until-window-expiry',
          'resume': 'any-room-command-within-window',
          'expirySweep': 'next-owner-command',
          'activeRoom': 'marked-only-not-released',
          'settlementGate': 'blocked-while-opponent-reconnectable',
          'settlementOutcome': 'finished-only',
          'timer': 'none'
        },
        if (monitor != null)
          'monitor': {
            'process': 'PrototypeServer',
            'bind': '127.0.0.1',
            'defaultPort': 18082,
            'portArg': 'second-argument-or-ZERO_GAME_MONITOR_PORT',
            'credentialEnv': 'ZERO_GAME_MONITOR_BEARER_TOKEN',
            'endpoints': ['/metrics', '/health', '/ready'],
            'sampleIntervalMillis': monitor.sampleIntervalMillis,
            'authorization': 'bearer-required-on-every-request',
            'ingress': _ingressContract
          },
        'closeOrder': [
          'endpoint',
          if (monitor != null) 'monitor',
          'rooms',
          'owner',
          'auth',
          'tokens',
          'persistence'
        ],
        'selections':
            blueprint.selections.map((item) => item.toJson()).toList(),
      });

  String _clientPlan(BlueprintDocument blueprint,
          AccountRoomCompositionPlan composition) =>
      const JsonEncoder.withIndent('  ').convert({
        'profile': composition.profileId,
        'status': 'requires-real-dependencies',
        'cases': blueprint.requirements.acceptanceCases
            .map((item) => item.toJson())
            .toList(),
        'protocols': [
          'login: account.register/account.login/session.revoke over /ws',
          'game: session.status/player.*/room.*/match.status over /ws',
          'room: any room.* command resumes a disconnected member within the window; expired waiting-room seats are released',
          'room: room.finish is rejected with OPPONENT_RECONNECTING while the opponent can still reconnect; after the window it commits settlement outcome=finished (no distinct forfeit value)',
          if (composition.hasMonitor)
            'monitor: GET /metrics,/health,/ready with bearer token'
        ],
        'startupFailures': [
          if (composition.hasConfig)
            'CONFIG_ERROR <code>: malformed, missing or out-of-range room rules',
          if (composition.hasMonitor)
            'GAME_MONITOR_ERROR <code>: invalid bearer token or occupied port',
          'GAME_SERVER_ERROR ENDPOINT_START_FAILED: business port unavailable',
          'GAME_SERVER_ERROR START_FAILED: missing or unreadable runtime '
              'credentials, for example ZERO_GAME_REDIS_URI'
        ]
      });

  String _manifest(BlueprintDocument blueprint, String profileId,
          MonitorSchema? monitor, String? monitorText, String? schemaText) =>
      const JsonEncoder.withIndent('  ').convert({
        'profile': profileId,
        'requirementRef': accountRoomCompositionRequirementId,
        'contract': blueprint.requirements.nodes
            .firstWhere(
                (node) => node.id == accountRoomCompositionRequirementId)
            .attributes['contract'],
        if (monitor != null)
          'monitor': {
            'schemaFile': 'monitor-schema.json',
            'schemaSha256':
                sha256.convert(utf8.encode(monitorText!)).toString(),
            'process': 'PrototypeServer',
            'sampleIntervalMillis': monitor.sampleIntervalMillis,
            'job': monitorJob,
            'ingress': _ingressContract
          },
        if (schemaText != null)
          'config': {
            'schemaFile': 'config-schema.json',
            'schemaSha256': sha256.convert(utf8.encode(schemaText)).toString(),
            'table': accountRoomRulesTable.toJson(),
            'appliesTo': 'new-rooms-only',
            'reload': 'restart-required'
          },
        'modules': snapshot.modules.map((module) => module.id).toList(),
        'quality': generatedQualityManifest,
        'diagnosticLogging': diagnosticLoggingManifest,
        'generatedProcesses': ['LoginServer', 'PrototypeServer'],
        'closeOrder': [
          'endpoint',
          if (monitor != null) 'monitor',
          'rooms',
          'owner',
          'auth',
          'tokens',
          'persistence'
        ],
        'gaps': [
          if (monitor != null) 'room, asset and settlement metrics',
          if (monitor != null) 'remote monitor exposure/TLS/RBAC',
          'reconnect expiry sweep is lazy: only the next owner command on that room releases the seat',
          'active-match disconnects keep the seat even after the window; settlement after the window is recorded as finished because the persistence layer accepts only that outcome, so there is no distinct forfeit result',
          'waiting rooms that never receive another command keep their seats until the process stops',
          'durable settlement beyond exactly two participants',
          'room state recovery after restart'
        ]
      });
}

/// 生成的样例必须能被业务直接启动：主键为 default，容量与窗口取允许的默认值。
String _roomRulesSample() =>
    'mode,maxPlayers,reconnectWindowMillis\r\n"default","2","30000"\r\n';

const _observabilityReadme = '''# 组合工程的观测资产
本目录复用固定监控资产：将 `prometheus.yml.example` 的 target 替换为游戏进程输出的
`GAME_MONITOR_LISTEN 127.0.0.1:<port>`，并把 `credentials_file` 指向产物目录之外的私有 token 文件
（内容必须与 `ZERO_GAME_MONITOR_BEARER_TOKEN` 一致）。不要提交 token 文件。

`rules.yml` 与 `rules-test.yml` 由 `monitor-schema.json` 生成；采样与评估间隔均为 5 秒，抓取超时 2 秒。
可用 `promtool check rules rules.yml` 与 `promtool test rules rules-test.yml` 在本地校验。
`dashboard.json` 可直接导入 Grafana 并绑定 Prometheus 数据源。

游戏入口增加固定六序列：当前 TCP/WebSocket 连接数、已准入在途请求数、四类请求结果计数。
请求结果 outcome 仅允许 success/error/busy/invalid；只统计解码文本请求，ping/pong、原始 TCP 与解码前超限帧不计入。
所有计数随进程重启归零；断连只减少连接数，仍在执行的请求在处理完成后才减少在途。
面板新增连接、在途、四类结果速率及附加快照状态，不预设游戏生产告警阈值。
附加采样失败保留 JVM 指标，输出 zero_monitor_additional_metrics_up=0 与累计 failures_total；恢复后 up=1。
计数不携带玩家、房间、IP、token、requestId 等动态标签，不回读房间 owner 的可变状态。

限制：只有游戏进程有监控；登录进程没有监控端点。端点只监听回环、无 TLS/RBAC、无房间/资产/结算指标、
无跨进程聚合，也不提供 Alertmanager 路由或通知。监控 ready 只代表本进程采样新鲜且探针成功，
不代表 Redis/Mongo/PostgreSQL 可用，也不代表业务可接流量。
''';

/// 同一份固定接入契约供身份、运行画像和生成清单复用。
const _ingressContract = {
  'metrics': [
    'zero_game_connections',
    'zero_game_requests_in_flight',
    'zero_game_requests_total'
  ],
  'outcomes': ['success', 'error', 'busy', 'invalid'],
  'series': 6,
  'scope': 'game-process-only',
  'requestScope': 'decoded-text-with-single-outcome',
  'excluded': ['ping-pong', 'raw-tcp', 'oversize-before-decoding'],
  'reset': 'process-restart',
  'disconnect':
      'connection-decrements-request-remains-until-handler-completion',
  'additionalFailure': 'retain-jvm-up-zero-and-cumulative-failures',
  'readiness': 'unchanged-jvm-sampling-freshness',
};
