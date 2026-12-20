import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';
import 'package:xml/xml.dart';

BlueprintDocument baseBlueprint() => const AccountAccessRequirementUseCase()
    .addTo(const RoomLifecycleRequirementUseCase().addTo(BlueprintDocument(
        project: ProjectSpec(
            id: 'w5-composition-test', name: 'W5 composition test'))));

/// 生成一个变体工程，返回按路径索引的文件内容与 profile。
Future<({String profileId, Map<String, String> files})> render(
    {required bool config}) async {
  final root = Directory.current.parent.parent.parent.parent;
  final snapshot = await RepositorySourceLoader(
          modules: config
              ? accountRoomConfigMonitorModules
              : accountRoomMonitorModules)
      .load(root.path,
          selected: accountRoomCompositionSelection(config: config));
  final blueprint = const AccountRoomCompositionRequirementUseCase()
      .apply(baseBlueprint(), config: config);
  final catalog = builtInCatalog();
  final plan = const PrototypeComposer()
      .compose(CompositionInput(blueprint: blueprint, catalog: catalog));
  final project = AccountRoomCompositionProjectRenderer(snapshot)
      .render(blueprint, plan, catalog);
  final files = <String, String>{
    for (final file in project.files) file.path: file.contents
  };
  expect(files.length, project.files.length, reason: '生成计划不能包含重复路径');
  expect(files.values.any((contents) => contents.contains(root.path)), isFalse,
      reason: '生成内容不能泄漏来源绝对目录');
  return (profileId: project.profileId, files: files);
}

void main() {
  test('config variant renders monitor, room rules and capacity glue',
      () async {
    final result = await render(config: true);
    final files = result.files;
    expect(result.profileId, accountRoomConfigMonitorProfileId);

    // 构建与来源
    expect(files['pom.xml'], contains('commons-csv'));
    expect(files['pom.xml'], contains('vendor/zero-monitor/src/main/java'));
    expect(files['pom.xml'], contains('vendor/zero-hot-update/src/main/java'));
    expect(files['pom.xml'],
        contains('vendor/zero-runtime-bootstrap/src/main/java'));
    expect(files['pom.xml'], contains('<id>quality</id>'));
    expect(files['pom.xml'], contains('generated-spotbugs'));
    expect(files['pom.xml'], contains('<failThreshold>High</failThreshold>'));
    expect(files['pom.xml'], contains('<includeTests>true</includeTests>'));
    expect(files['pom.xml'],
        contains('<include>group/zn/zero/prototype/**/*.class</include>'));

    // 启动配置
    expect(files['config-schema.json'], contains('"maxPlayers"'));
    expect(files['config-schema.json'], contains('"reconnectWindowMillis"'));
    expect(files['config/roomrules.csv'],
        'mode,maxPlayers,reconnectWindowMillis\r\n"default","2","30000"\r\n');
    expect(files['src/main/java/group/zn/zero/prototype/config/RoomRules.java'],
        contains('MAX_PLAYERS = 8'));
    expect(
        files[
            'src/main/java/group/zn/zero/prototype/config/RoomRulesTable.java'],
        contains('room rules require the default row'));
    expect(
        files['src/main/java/group/zn/zero/prototype/config/GameConfig.java'],
        contains('loadOnManagedIo'));

    // 监控
    expect(files['monitor-schema.json'], contains('sampleIntervalMillis'));
    expect(
        files['src/main/java/group/zn/zero/prototype/monitor/GameMonitor.java'],
        contains('ZERO_GAME_MONITOR_BEARER_TOKEN'));
    expect(files['observability/prometheus.yml.example'], isNotNull);
    expect(files['observability/rules.yml'], contains('ZeroMonitorNotReady'));

    // 容量与结算
    final room = files['src/main/java/group/zn/zero/prototype/Room.java']!;
    expect(room, contains('public static Room recover('));
    expect(room, contains('checkpoint.recoveryState()'));
    expect(room, contains('candidate.channels.putAll(channels)'));
    expect(room,
        contains('public Room candidate(long version, long capturedAtMillis)'));
    expect(room, contains('players.size() >= capacity'));
    expect(room, contains('response.put("capacity", capacity)'));
    expect(room, contains('sender.accept(channel, response)'));
    expect(room,
        contains('public String disconnected(Channel channel, long now)'));
    expect(room, contains('completed(backend.reconnect(id, playerId, now))'));
    expect(room, contains('response.putArray("disconnected")'));
    expect(
        room,
        contains(
            'public ObjectNode settlementRejection(String playerId, long now)'));
    expect(room, contains('OPPONENT_RECONNECTING'));
    final service =
        files['src/main/java/group/zn/zero/prototype/RoomService.java']!;
    expect(service, contains('SETTLEMENT_REQUIRES_TWO'));
    expect(service,
        contains('room.settlementRejection(player, clock.getAsLong())'));
    expect(service,
        contains('durableFinish(command, channel, identity, profile, token)'));
    expect(
        service, contains('return commitAdmittedFinish(candidate, channel);'));
    expect(service, contains('owner.<ObjectNode>submitCompletion(() -> {'));
    expect(service, contains('finally { releaseDurable(candidate.key()); }'));
    expect(
        service,
        isNot(contains(
            'handle(command, channel, token, identity, profile, committed.id())')));
    expect(
        service,
        contains(
            'new Room(roomId, player, rules.maxPlayers(), rules.reconnectWindowMillis(), clock)'));
    expect(service, contains('ROOM_DISCONNECT_REJECTED'));
    expect(service, contains('addListener(ignored -> disconnected(channel))'));

    // 启动与关闭顺序
    final server =
        files['src/main/java/group/zn/zero/prototype/PrototypeServer.java']!;
    expect(server.indexOf('rules = loadRules()'),
        lessThan(server.indexOf('GameMonitor.fromEnvironment')));
    expect(server.indexOf('monitor.start()'),
        lessThan(server.indexOf('endpoint.start')));
    expect(server, contains('GAME_MONITOR_ERROR'));
    expect(server, contains('CONFIG_ERROR'));
    expect(server, contains('GameMonitor.DEFAULT_PORT'));

    // 契约、运行画像与清单
    final contract =
        jsonDecode(files['contracts/identity-access.json']!) as Map;
    expect(contract['profile'], accountRoomConfigMonitorProfileId);
    expect(
        (contract['monitor'] as Map)['businessMetrics'], 'game-ingress-only');
    expect(((contract['monitor'] as Map)['ingress'] as Map)['series'], 6);
    expect(
        files[
            'src/main/java/group/zn/zero/prototype/monitor/GameIngressMetrics.java'],
        contains('requestFinished'));
    expect(files['src/main/java/group/zn/zero/prototype/ServerEndpoint.java'],
        contains('metrics.requestStarted()'));
    expect(server, contains('new ServerEndpoint(ingress)'));
    expect(
        server, contains('GameMonitor.fromEnvironment(monitorPort, ingress)'));
    expect(files['observability/dashboard.json'],
        contains('zero_game_requests_total'));
    expect((contract['roomRules'] as Map)['env'], 'ZERO_GAME_CONFIG_ROOT');
    expect((contract['roomReconnect'] as Map)['settlementGate'],
        'blocked-while-opponent-reconnectable');
    expect((contract['roomReconnect'] as Map)['settlementOutcome'],
        'finished-only');
    final runtime =
        jsonDecode(files['configuration/runtime-profile.json']!) as Map;
    expect(runtime['closeOrder'], [
      'endpoint',
      'monitor',
      'rooms',
      'owner',
      'auth',
      'tokens',
      'persistence'
    ]);
    expect((runtime['roomRules'] as Map)['reload'], 'restart-required');
    expect((runtime['roomReconnect'] as Map)['settlementOutcome'],
        'finished-only');
    final manifest =
        jsonDecode(files['reports/account-room-composition-manifest.json']!)
            as Map;
    expect(manifest['profile'], accountRoomConfigMonitorProfileId);
    expect((manifest['contract'] as Map)['failurePolicy'],
        containsPair('settlementGate', 'reject-while-opponent-reconnectable'));
    expect((manifest['config'] as Map)['appliesTo'], 'new-rooms-only');
    expect(
        manifest['gaps'], contains(contains('reconnect expiry sweep is lazy')));
    expect((manifest['diagnosticLogging'] as Map)['provider'],
        'org.slf4j:slf4j-simple');
    expect(manifest['gaps'],
        isNot(contains(contains('slf4j-api without a provider'))));
    expect(manifest['gaps'],
        contains(contains('active-match disconnects keep the seat')));
    expect(manifest['gaps'], contains(contains('no distinct forfeit result')));
    expect(manifest['gaps'], isNot(contains(contains('quality profile'))));
    expect(manifest['quality'], generatedQualityManifest);

    // 验收计划把已实测的启动失败类别逐条写明，避免用户漏掉凭据缺失
    final clientPlan =
        jsonDecode(files['verification/minimal-protocol-client-plan.json']!)
            as Map;
    expect(clientPlan['status'], 'requires-real-dependencies');
    expect(
        clientPlan['startupFailures'],
        containsAll(<String>[
          'CONFIG_ERROR <code>: malformed, missing or out-of-range room rules',
          'GAME_MONITOR_ERROR <code>: invalid bearer token or occupied port',
          'GAME_SERVER_ERROR ENDPOINT_START_FAILED: business port unavailable',
          'GAME_SERVER_ERROR START_FAILED: missing or unreadable runtime '
              'credentials, for example ZERO_GAME_REDIS_URI'
        ]));

    // 所有权清单覆盖除自身外的全部文件
    final owned = jsonDecode(files['reports/file-ownership.json']!) as Map;
    expect((owned['files'] as List).length, files.length - 1);
    final ownedPaths = (owned['files'] as List)
        .map((item) => (item as Map)['path'] as String)
        .toSet();
    expect(ownedPaths.contains('reports/file-ownership.json'), isFalse);
    expectQualityFiles(files, ownedPaths);
    expect(
        ownedPaths.contains(
            'src/main/java/group/zn/zero/prototype/monitor/GameMonitor.java'),
        isTrue);
    expect(files['README.md'], contains('GAME_MONITOR_ERROR'));
    expect(files['README.md'], contains('ROOM_DISCONNECT_REJECTED'));
    expect(files['README.md'], contains('OPPONENT_RECONNECTING'));
    expect(files['README.md'], contains('最近一次采样成功且未过期'));
    expect(files['README.md'], contains('房间/资产/结算指标仍未提供'));
    expect(files['README.md'], contains('非 `/ws` 的 HTTP 请求不会被处理'));
    expect(files['README.md'], contains('必须按 `requestId` 关联响应'));
    expect(
        files['README.md'], contains('固定包含 SLF4J API 与 slf4j-simple 1.7.36'));
    expect(files['src/test/java/group/zn/zero/prototype/RoomCapacityTest.java'],
        contains('configuredCapacityLimitsNewRooms'));
    final reconnect =
        files['src/test/java/group/zn/zero/prototype/RoomReconnectTest.java']!;
    expect(reconnect, contains('reconnectingWithinWindowRestoresMembership'));
    expect(reconnect, contains('expiredSeatIsReleasedOnNextCommand'));
    expect(reconnect, contains('closedConnectionIsRegisteredThroughOwner'));
    expect(reconnect, contains('finishingIsRejectedWhileOpponentCanReconnect'));
    expect(reconnect, contains('expiredOpponentAllowsSettlement'));
    final compositionContract = files[
        'src/test/java/group/zn/zero/prototype/CompositionContractTest.java']!;
    expect(compositionContract, contains('rootsCloseSafelyBeforeStart'));
    expect(compositionContract,
        contains('commandsWithoutPersistenceReportUnavailable'));
    expect(compositionContract, contains('failureMappingUsesStableCodes'));
    expect(compositionContract,
        contains('configExposesStableSchemaHashAndTables'));
    final endpointContract = files[
        'src/test/java/group/zn/zero/prototype/ServerEndpointContractTest.java']!;
    expect(
        endpointContract, contains('rejectsInvalidJsonAndIncompleteEnvelope'));
    expect(endpointContract,
        contains('enforcesSingleInFlightRequestPerConnection'));
    expect(endpointContract, contains('webSocket.request(1)'));
    expect(endpointContract, isNot(contains('ZERO_GAME_CONFIG_ROOT')));
  });

  test('monitor variant drops the configuration package and CSV closure',
      () async {
    final result = await render(config: false);
    final files = result.files;
    expect(result.profileId, accountRoomMonitorProfileId);
    expect(files.containsKey('config-schema.json'), isFalse);
    expect(files.containsKey('config/roomrules.csv'), isFalse);
    expect(
        files.containsKey(
            'src/main/java/group/zn/zero/prototype/config/GameConfig.java'),
        isFalse);
    expect(
        files.containsKey(
            'src/main/java/group/zn/zero/prototype/config/RoomRulesTable.java'),
        isFalse);
    expect(files['src/main/java/group/zn/zero/prototype/config/RoomRules.java'],
        isNotNull);
    expect(files['pom.xml'], isNot(contains('commons-csv')));
    expect(files['pom.xml'], isNot(contains('zero-hot-update')));
    expectQualityFiles(files);
    final monitorManifest =
        jsonDecode(files['reports/account-room-composition-manifest.json']!)
            as Map;
    expect(monitorManifest['quality'], generatedQualityManifest);
    final monitorContract = files[
        'src/test/java/group/zn/zero/prototype/CompositionContractTest.java']!;
    expect(monitorContract, contains('rootsCloseSafelyBeforeStart'));
    expect(monitorContract, isNot(contains('GameConfig')));
    expect(
        files[
            'src/test/java/group/zn/zero/prototype/ServerEndpointContractTest.java'],
        contains('mapsThrownHandlerFailureToStableCode'));
    final runtime =
        jsonDecode(files['configuration/runtime-profile.json']!) as Map;
    expect((runtime['roomRules'] as Map)['source'], 'fixed-default');
    expect(files['src/test/java/group/zn/zero/prototype/RoomCapacityTest.java'],
        isNot(contains('GameConfig')));
  });

  test('renderer refuses a blueprint whose monitor schema was widened',
      () async {
    final root = Directory.current.parent.parent.parent.parent;
    final snapshot = await const RepositorySourceLoader(
            modules: accountRoomConfigMonitorModules)
        .load(root.path,
            selected: accountRoomCompositionSelection(config: true));
    final blueprint =
        const AccountRoomCompositionRequirementUseCase().apply(baseBlueprint());
    final json = blueprint.toJson();
    final architecture = json['architecture'] as Map<String, dynamic>;
    final component =
        (architecture['components'] as List).single as Map<String, dynamic>;
    final attributes =
        Map<String, dynamic>.from(component['attributes'] as Map);
    attributes['schema'] = {
      'sampleIntervalMillis': 1000,
      'heapWarningRatio': 0.8,
      'alertHoldSeconds': 30,
      'extra': true
    };
    component['attributes'] = attributes;
    final broken = BlueprintDocument.fromJson(json);
    final catalog = builtInCatalog();
    final plan = const PrototypeComposer()
        .compose(CompositionInput(blueprint: broken, catalog: catalog));
    expect(
        () => AccountRoomCompositionProjectRenderer(snapshot)
            .render(broken, plan, catalog),
        throwsA(isA<ProjectGenerationException>()));
  });
}

/// 两个变体共享同一质量门禁：规则文本只来自 infrastructure 内部贡献。
void expectQualityFiles(Map<String, String> files, [Set<String>? ownedPaths]) {
  expect(
      files['config/checkstyle/zero-checkstyle.xml'], generatedCheckstyleRules);
  expect(files['config/pmd/zero-pmd-ruleset.xml'], generatedPmdRules);
  final pom = files['pom.xml']!;
  expect(pom, contains('<artifactId>slf4j-simple</artifactId>'));
  expect(files['src/main/resources/simplelogger.properties'],
      contains('logFile=System.err'));
  final lock = jsonDecode(files['verification/dependency-lock.json']!) as Map;
  expect((lock['runtimeDependencies'] as List).length, 2);
  expect(files['src/main/java/group/zn/zero/prototype/LoginServer.java'],
      contains('ShutdownActions.run'));
  expect(files['src/main/java/group/zn/zero/prototype/PrototypeServer.java'],
      contains('game lifecycle is not new'));
  expect(
      files[
          'src/test/java/group/zn/zero/prototype/CompositionProcessProbe.java'],
      contains('COMPOSITION_STOPPED'));
  final profiles = XmlDocument.parse(pom).rootElement.getElement('profiles')!;
  expect(profiles.findElements('profile').single.getElement('id')?.innerText,
      'quality');
  expect(pom, isNot(contains('<include>group.zn.zero.prototype.*</include>')));
  expect(pom, isNot(contains('file://')));
  if (ownedPaths != null) {
    for (final path in [
      'config/checkstyle/zero-checkstyle.xml',
      'config/pmd/zero-pmd-ruleset.xml'
    ]) {
      expect(ownedPaths.contains(path), isTrue, reason: path);
    }
  }
  for (final entry in files.entries) {
    if (!entry.key.startsWith('src/') || !entry.key.endsWith('.java')) continue;
    expect(entry.value,
        isNot(contains(RegExp(r'^import .+\.\*;$', multiLine: true))),
        reason: entry.key);
  }
}
