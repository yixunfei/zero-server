import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'account_ingress_acceptance.dart';
import 'account_wallet_acceptance_project.dart';
import 'account_wallet_acceptance_session.dart';
import 'account_wallet_acceptance_wire.dart';
import 'network_acceptance_docker_fault.dart';
import 'network_acceptance_config.dart';

/// Actual two-process account protocol; no build or implicit service lifecycle.
Future<void> main(List<String> args) => accountWalletMain(args,
    AccountWalletKind.account, (context) => _Acceptance(context).execute());

class _Acceptance {
  final AccountWalletContext context;
  _Acceptance(this.context);
  String get root => context.project.root;
  AccountWalletSession get session => context.session;
  bool get composition => context.project.composition;
  bool get withConfig => context.project.config;
  bool get withMonitor => context.project.monitoring;
  String get monitorBearer =>
      context.environment.values['ZERO_GAME_MONITOR_BEARER_TOKEN']!;
  List<String> get checks => context.checks;
  final List<AccountWalletServer> servers = [];
  final List<AccountWalletClient> clients = [];
  late AccountWalletServer login;
  late AccountWalletServer game;
  late AccountWalletClient loginClient;
  late String username;
  late String password;
  late String player;
  late String token;
  late String lastMatchId;
  late int playerUid;
  final String suffix = DateTime.now().microsecondsSinceEpoch.toRadixString(36);

  Future<void> execute() async {
    final ttl = context.project.ttlMillis;
    requireAccountWallet(ttl >= 8000 && ttl <= 30000,
        'account expiry fixture requires explicitly configured 8..30 second TTL');
    context.details.addAll({
      'sessionTtlMillis': ttl,
      'generatedConfiguredTtlTested': false,
      'generatedDefaultTtlTested': false,
      'roomRestartRecovery': 'not-implemented',
      'commitStageUnknown': 'not-executed',
      'productionReady': false
    });
    await context.stage('redis-exact-fault-preflight', prepareRedisFault);
    await context.stage('start-actual-mains', () async {
      login = await start('LoginServer', 'LOGIN_SERVER_READY');
      game = await start('PrototypeServer', 'GAME_SERVER_READY');
    });
    if (withMonitor)
      await context.stage('monitor-auth-and-initial-reset', verifyMonitor);
    if (composition && !withMonitor)
      await context.stage('unselected-monitor-no-resource', verifyNoMonitor);
    loginClient = await client(login.port);
    username = 'alice_$suffix';
    password = session.strongPassword();
    await context.stage('account-room-and-persistence', accountAndRoom);
    if (withConfig)
      await context.stage('csv-runtime-and-reconnect', verifyConfiguredRules);
    if (withMonitor) {
      await context.stage('monitor-ingress-real-outcomes', () async {
        final grant = await authenticate();
        await verifyIngressTraffic(game.port, game.monitorPort!,
            grant['sessionToken'] as String, session, monitorBearer);
        checks.add('composition-ingress-real-outcomes-and-connection-drain');
      });
    }
    await context.stage(
        'restart-persistence-and-configured-ttl', () => restartAndTtl(ttl));
    context.details['generatedConfiguredTtlTested'] = true;
    await context.stage('redis-exact-fault-and-recovery', redisFailure);
    await context.stage('shared-rate-limit', limits);
    await context.stage('natural-shutdown-and-port-release', close);
    checks.add('actual-main-natural-exit-and-ports-released');
  }

  Future<void> accountAndRoom() async {
    final registered = await loginClient
        .ok('account.register', {'username': username, 'password': password});
    player = registered['playerId'] as String;
    await loginClient.error(
        'account.register',
        {'username': username.toUpperCase(), 'password': password},
        'ACCOUNT_EXISTS');
    await loginClient.error(
        'account.login',
        {'username': username, 'password': 'incorrect-password'},
        'AUTH_FAILED');
    final granted = await authenticate();
    token = granted['sessionToken'] as String;
    final remaining = (granted['expiresAtEpochMillis'] as int) -
        DateTime.now().millisecondsSinceEpoch;
    if (remaining <= 0 || token.length != 43 || granted['playerId'] != player)
      throw StateError('invalid grant');
    final bobName = 'bob_$suffix';
    await loginClient
        .ok('account.register', {'username': bobName, 'password': password});
    final bob = await loginClient
        .ok('account.login', {'username': bobName, 'password': password});
    final first = await client(game.port);
    final second = await client(game.port);
    final profile = await first.ok('player.profile', {'sessionToken': token});
    playerUid = profile['playerId'] as int;
    if (profile['version'] != 1)
      throw StateError('Mongo profile did not initialize');
    final renamed = await first.ok('player.rename', {
      'sessionToken': token,
      'expectedVersion': profile['version'],
      'name': 'Alice'
    });
    if (renamed['name'] != 'Alice' || renamed['version'] != 2)
      throw StateError('profile rename was not persisted');
    await first.error(
        'room.create',
        room('forged', 'create', token, playerId: 'forged'),
        'IDENTITY_MISMATCH');
    await first.error('room.create', room('denied', 'create', 'invalid'),
        'SESSION_UNAVAILABLE');
    final roomId = 'room-$suffix';
    final created =
        await first.ok('room.create', room(roomId, 'create', token));
    if (composition && created['capacity'] != 2)
      throw StateError('default room capacity changed');
    await second.ok(
        'room.join', room(roomId, 'join', bob['sessionToken'] as String));
    if (!composition) {
      // 旧账号协议以players对象表示成员，没有组合方案的capacity字段。
      // 验证真实第三人拒绝与成员数，不能把缺少未承诺字段当成业务容量失败。
      final thirdName = 'third_$suffix';
      await loginClient.ok(
          'account.register', {'username': thirdName, 'password': password});
      final thirdGrant = await loginClient
          .ok('account.login', {'username': thirdName, 'password': password});
      final third = await client(game.port);
      await third.error(
          'room.join',
          room(roomId, 'third-denied', thirdGrant['sessionToken'] as String),
          'INVALID_STATE');
      final snapshot = await first.ok(
          'room.snapshot', room(roomId, 'capacity-check', token));
      if (snapshot['players'] is! Map ||
          (snapshot['players'] as Map).length != 2) {
        throw StateError('legacy room did not retain exactly two players');
      }
      checks.add('legacy-third-player-refused-and-two-members-retained');
    }
    await first.ok('room.ready', room(roomId, 'ready-1', token));
    await second.ok(
        'room.ready', room(roomId, 'ready-2', bob['sessionToken'] as String));
    final startFirst = first.notificationSequence;
    final startSecond = second.notificationSequence;
    await first.ok('room.start', room(roomId, 'start', token));
    await Future.wait([
      first.expectRoomPush(roomId, 'ACTIVE', after: startFirst),
      second.expectRoomPush(roomId, 'ACTIVE', after: startSecond)
    ]);
    checks.add('room-mutation-authorized-push-both-players');
    await verifyFinishAdmission(first, bob['sessionToken'] as String, roomId);
    final matchHex = DateTime.now()
        .microsecondsSinceEpoch
        .toRadixString(16)
        .padLeft(12, '0')
        .substring(0, 12);
    lastMatchId = '00000000-0000-4000-8000-$matchHex';
    final finishFirst = first.notificationSequence;
    final finishSecond = second.notificationSequence;
    final finished = await first.ok('room.finish',
        {...room(roomId, 'finish', token), 'matchId': lastMatchId});
    if (finished['state'] != 'FINISHED')
      throw StateError('room did not settle');
    await Future.wait([
      first.expectRoomPush(roomId, 'FINISHED', after: finishFirst),
      second.expectRoomPush(roomId, 'FINISHED', after: finishSecond)
    ]);
    checks.add('durable-finish-authorized-push-both-players');
    final replay = await first.ok('room.finish',
        {...room(roomId, 'finish', token), 'matchId': lastMatchId});
    if (replay['replayed'] != true) throw StateError('room replay failed');
    await second.error(
        'room.commandStatus',
        {
          ...room(roomId, 'query', bob['sessionToken'] as String),
          'queryCommandId': 'finish',
        },
        'COMMAND_UNKNOWN');
    final durable = await first
        .ok('match.status', {'sessionToken': token, 'matchId': lastMatchId});
    if (durable['state'] != 'finished')
      throw StateError('durable settlement unavailable');
    await verifyRevokedPush(
        first, second, bob['sessionToken'] as String, roomId);
    checks.addAll([
      'postgresql-account-CAS',
      'wrong-password-denied',
      'server-derived-player',
      'mongo-player-profile',
      'mongo-profile-versioned-rename',
      'real-room-lifecycle',
      'mongo-match-settlement',
      'settlement-idempotency',
      'room-idempotency',
      'command-result-owner',
      'redis-revocation-before-replay'
    ]);
  }

  /// 拒绝持久finish时，原意图必须没有落盘且房间仍可正常完成。
  Future<void> verifyFinishAdmission(
      AccountWalletClient first, String bobToken, String roomId) async {
    final cases = [
      (
        'claimed',
        room(roomId, 'finish-wrong-claimed', token, playerId: 'forged'),
        'IDENTITY_MISMATCH'
      ),
      (
        'connection',
        room(roomId, 'finish-wrong-connection', bobToken),
        'IDENTITY_MISMATCH'
      ),
      ('type', room(roomId, 'start', token), 'COMMAND_ID_REUSED')
    ];
    for (final (name, command, error) in cases) {
      final matchId = _newMatchId();
      await first.error('room.finish', {...command, 'matchId': matchId}, error);
      await first.error(
          'match.status',
          {'sessionToken': token, 'matchId': matchId},
          'SETTLEMENT_UNAVAILABLE');
      final snapshot = await first.ok(
          'room.snapshot', room(roomId, 'finish-reject-$name', token));
      if (snapshot['state'] != 'ACTIVE') {
        throw StateError('rejected durable finish changed the room');
      }
      checks.add('durable-finish-$name-rejected-before-write');
    }
  }

  Future<void> verifyRevokedPush(AccountWalletClient first,
      AccountWalletClient second, String bobToken, String settledRoomId) async {
    final roomId = 'revocation-$suffix';
    final createdAfter = first.notificationSequence;
    await first.ok('room.create', room(roomId, 'create', token));
    await first.expectRoomPush(roomId, 'WAITING', after: createdAfter);
    final joinFirst = first.notificationSequence;
    final joinSecond = second.notificationSequence;
    await second.ok('room.join', room(roomId, 'join', bobToken));
    await Future.wait([
      first.expectRoomPush(roomId, 'WAITING', after: joinFirst),
      second.expectRoomPush(roomId, 'WAITING', after: joinSecond)
    ]);
    final revokedAfter = first.notificationSequence;
    final validAfter = second.notificationSequence;
    await loginClient.ok('session.revoke', {'sessionToken': token});
    // Original revocation-before-replay assertion stays correlated and exact.
    await first.error('room.finish', room(settledRoomId, 'finish', token),
        'SESSION_UNAVAILABLE');
    await second.ok('room.ready', room(roomId, 'ready-after-revoke', bobToken));
    await Future.wait([
      first.expectAsyncError('SESSION_UNAVAILABLE', after: revokedAfter),
      second.expectRoomPush(roomId, 'WAITING', after: validAfter)
    ]);
    await first.expectNoRoomPush(roomId, after: revokedAfter);
    context.details['revokedPushObservationWindowMillis'] = 200;
    checks.add('revoked-token-asynchronous-denial-and-no-room-push');
  }

  /// 使用独立配置目录证明值真正驱动运行行为，不修改受管 CSV。
  Future<void> verifyConfiguredRules() async {
    final config =
        await Directory(path.join(session.evidence.path, 'room-rule-override'))
            .create();
    AccountWalletServer? configured;
    try {
      await File(path.join(config.path, 'roomrules.csv')).writeAsString(
          'mode,maxPlayers,reconnectWindowMillis\ndefault,3,1000\n');
      configured = await start('PrototypeServer', 'GAME_SERVER_READY',
          configRoot: config.path);
      final peers = <AccountWalletClient>[];
      final grants = <String>[];
      for (var i = 0; i < 3; i++) {
        final name = 'rules_' + suffix + '_$i';
        await loginClient
            .ok('account.register', {'username': name, 'password': password});
        final grant = await loginClient
            .ok('account.login', {'username': name, 'password': password});
        grants.add(grant['sessionToken'] as String);
        peers.add(await client(configured.port));
      }
      final id = 'configured-' + suffix;
      final created =
          await peers[0].ok('room.create', room(id, 'create', grants[0]));
      if (created['capacity'] != 3) throw StateError('CSV capacity ignored');
      for (var i = 1; i < 3; i++) {
        await peers[i].ok('room.join', room(id, 'join-$i', grants[i]));
      }
      await peers[1].close();
      var disconnected = false;
      for (var i = 0; i < 20 && !disconnected; i++) {
        final value = await peers[0]
            .ok('room.snapshot', room(id, 'offline-$i', grants[0]));
        disconnected = (value['disconnected'] as List).isNotEmpty;
        if (!disconnected)
          await session.delay(const Duration(milliseconds: 20));
      }
      if (!disconnected)
        throw StateError('disconnect was not delivered to room owner');
      peers[1] = await client(configured.port);
      final restored =
          await peers[1].ok('room.join', room(id, 'resume', grants[1]));
      if ((restored['disconnected'] as List).isNotEmpty)
        throw StateError('reconnect did not restore slot');
      await peers[1].close();
      await session.delay(const Duration(milliseconds: 1200));
      final expired =
          await peers[0].ok('room.snapshot', room(id, 'expire', grants[0]));
      if ((expired['players'] as Map).length != 2)
        throw StateError('CSV reconnect window ignored');
      peers[1] = await client(configured.port);
      await peers[1].ok('room.join', room(id, 'join-again', grants[1]));
      for (var i = 0; i < 3; i++) {
        await peers[i].ok('room.ready', room(id, 'ready-$i', grants[i]));
      }
      await peers[0].ok('room.start', room(id, 'start', grants[0]));
      await peers[0].error(
          'room.finish',
          {
            ...room(id, 'finish', grants[0]),
            'matchId': lastMatchId,
          },
          'SETTLEMENT_REQUIRES_TWO');
      checks.addAll([
        'csv-capacity-three-runtime',
        'csv-reconnect-window-runtime',
        'reconnect-within-window',
        'settlement-rejects-three-players'
      ]);
    } finally {
      await configured?.stop();
      // Retain this task-owned CSV as reproducible evidence; user files stay untouched.
    }
  }

  Future<void> restartAndTtl(int ttl) async {
    await login.stop();
    login = await start('LoginServer', 'LOGIN_SERVER_READY');
    loginClient = await client(login.port);
    final restored = await authenticate();
    if (restored['playerId'] != player)
      throw StateError('account identity changed after login restart');
    token = restored['sessionToken'] as String;
    await game.stop();
    game = await start('PrototypeServer', 'GAME_SERVER_READY');
    if (withMonitor) {
      await verifyIngressReset(game.monitorPort!, session, monitorBearer);
      checks.add('composition-ingress-process-restart-reset');
    }
    final restoredGame = await client(game.port);
    final status =
        await restoredGame.ok('session.status', {'sessionToken': token});
    if (status['playerId']?.toString() != playerUid.toString())
      throw StateError('game identity did not survive restart');
    final restoredProfile =
        await restoredGame.ok('player.profile', {'sessionToken': token});
    if (restoredProfile['playerId'] != playerUid ||
        restoredProfile['name'] != 'Alice' ||
        restoredProfile['version'] != 2) {
      throw StateError('Mongo player profile did not survive game restart');
    }
    final restoredSettlement = await restoredGame
        .ok('match.status', {'sessionToken': token, 'matchId': lastMatchId});
    if (restoredSettlement['roomId'] != 'room-$suffix' ||
        restoredSettlement['state'] != 'finished') {
      throw StateError('Mongo settlement did not survive game restart');
    }
    await restoredGame.error('room.snapshot',
        room('room-$suffix', 'restart', token), 'ROOM_UNAVAILABLE');
    final before = DateTime.now().millisecondsSinceEpoch;
    final expiring = await authenticate();
    final expires = expiring['expiresAtEpochMillis'] as int;
    if ((expires - before - ttl).abs() > 2000)
      throw StateError('generated TTL not used by runtime');
    final wait = expires - DateTime.now().millisecondsSinceEpoch + 100;
    if (wait > 0) await session.delay(Duration(milliseconds: wait));
    await restoredGame.error('session.status',
        {'sessionToken': expiring['sessionToken']}, 'SESSION_UNAVAILABLE');
    checks.addAll([
      'login-process-restart-stable-account',
      'game-process-restart-redis-token',
      'mongo-profile-restart-recovery',
      'mongo-settlement-restart-recovery',
      'room-restart-boundary',
      'generated-configured-TTL-expiry'
    ]);
  }

  Future<void> prepareRedisFault() async {
    final exactFile = context.settings.redisFaultFile;
    requireAccountWallet(exactFile != null,
        'account fault stage requires an explicit exact Redis target JSON');
    final raw = await readNetworkBytes(exactFile!, 65536);
    final fault = NetworkDockerPauseFault(
        target: NetworkDockerFaultTarget.fromJson(jsonDecode(utf8.decode(raw))),
        workingDirectory: root,
        timeout: const Duration(seconds: 30));
    context.activeFault = fault;
    context.details['redisFaultFile'] = {
      'path': exactFile,
      'sha256': sha256.convert(raw).toString()
    };
    await fault.validate();
  }

  Future<void> redisFailure() async {
    final fault = context.activeFault!;
    try {
      final fresh = await authenticate();
      final peer = await client(game.port);
      await peer.ok('session.status', {'sessionToken': fresh['sessionToken']});
      await fault.withPaused(() async {
        try {
          await peer.error(
              'session.status',
              {'sessionToken': fresh['sessionToken']},
              'AUTH_BACKEND_UNAVAILABLE');
          await loginClient.error(
              'account.login',
              {'username': username, 'password': password},
              'AUTH_BACKEND_UNAVAILABLE');
        } on Object {
          if (session.cancelled) throw const NetworkDockerFaultCancelled();
          rethrow;
        }
      });
      final restored = await authenticate();
      await peer
          .ok('session.status', {'sessionToken': restored['sessionToken']});
      checks.add('redis-exact-pause-fail-closed-and-recovery');
    } finally {
      context.details['redisFault'] = fault.report;
    }
  }

  Future<void> limits() async {
    final name = 'limited_$suffix';
    for (var i = 0; i < 10; i++) {
      await loginClient.error('account.login',
          {'username': name, 'password': password}, 'AUTH_FAILED');
    }
    await loginClient.error('account.login',
        {'username': name, 'password': password}, 'AUTH_RATE_LIMITED');
    checks.add('shared-account-rate-limit');
  }

  /// 无监控工程必须无需凭据运行，且不创建采样线程或生成监控实现类。
  Future<void> verifyNoMonitor() async {
    if (game.monitorPort != null ||
        await File(path.join(root,
                'target/classes/group/zn/zero/prototype/monitor/GameMonitor.class'))
            .exists()) {
      throw StateError(
          'disabled monitor still owns a listener or generated class');
    }
    final javaHome = Platform.environment['JAVA_HOME'];
    final command =
        javaHome == null ? 'jcmd' : path.join(javaHome, 'bin', 'jcmd');
    final child = await session.start(
        command, [game.process.pid.toString(), 'Thread.print'],
        workingDirectory: root,
        environment: const {},
        purpose: 'owned-game-thread-snapshot');
    final code = await session.finish(child);
    if (code != 0 || child.output.contains('"zero-monitor-')) {
      throw StateError('cannot confirm absence of monitor threads');
    }
    checks.add('composition-no-monitor-listener-class-thread-or-credential');
  }

  /// 使用真实 HTTP 检查三个监控端点的鉴权和首采样后的 ready。
  Future<void> verifyMonitor() async {
    final port =
        game.monitorPort ?? (throw StateError('monitor address missing'));
    for (final endpoint in ['metrics', 'health', 'ready']) {
      for (final credential in [null, 'invalid', monitorBearer]) {
        final (status, _) =
            await accountWalletHttpGet(session, port, endpoint, credential);
        final expected = credential == monitorBearer
            ? [200, if (endpoint == 'ready') 503]
            : [401];
        if (!expected.contains(status))
          throw StateError('monitor authorization failed');
      }
    }
    var ready = false;
    for (var attempt = 0; attempt < 30 && !ready; attempt++) {
      final (status, _) =
          await accountWalletHttpGet(session, port, 'ready', monitorBearer);
      ready = status == 200;
      if (!ready) await session.delay(const Duration(milliseconds: 200));
    }
    if (!ready) throw StateError('monitor never became ready');
    await verifyIngressReset(port, session, monitorBearer);
    checks.add('composition-monitor-authentication-and-sampled-readiness');
  }

  Future<Map<String, dynamic>> authenticate() => loginClient
      .ok('account.login', {'username': username, 'password': password});

  Map<String, Object> room(String id, String command, String value,
          {String? playerId}) =>
      {
        'roomId': id,
        'commandId': command,
        'sessionToken': value,
        if (playerId != null) 'playerId': playerId
      };

  Future<AccountWalletClient> client(int port) async {
    final result = await AccountWalletClient.connect(port, context);
    clients.add(result);
    return result;
  }

  Future<AccountWalletServer> start(String mainClass, String marker,
      {String? configRoot}) async {
    final result = await session.server(
        context.project, context.environment, mainClass,
        configRoot: configRoot);
    servers.add(result);
    return result;
  }

  Future<void> close() async {
    for (final client in clients) {
      await client.close();
    }
    for (final server in servers.reversed) {
      await server.stop();
    }
  }
}

String _newMatchId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex =
      bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
