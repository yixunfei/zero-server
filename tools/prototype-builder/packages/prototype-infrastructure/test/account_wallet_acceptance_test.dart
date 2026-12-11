import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

import '../tool/account_wallet_acceptance_project.dart';
import '../tool/account_wallet_acceptance_session.dart';
import '../tool/account_wallet_acceptance_wire.dart';
import '../tool/network_acceptance_config.dart';
import '../tool/network_acceptance_docker_fault.dart';

void main() {
  late Directory suite;
  late String root;
  late File environment;
  late AccountWalletProject project;
  setUpAll(() async {
    suite = await Directory.systemTemp.createTemp('zero-account-wallet-unit-');
    root = path.join(suite.path, 'project');
    final blueprint = const AccountAccessRequirementUseCase().addTo(
        const RoomLifecycleRequirementUseCase().addTo(const BlueprintDocument(
            project: ProjectSpec(
                id: 'account-wallet-unit', name: 'Account wallet unit'))));
    await RepositoryGenerationService().generate(
        repositoryRoot: Directory('../../../..').absolute.path,
        outputDirectory: root,
        blueprint: blueprint,
        catalog: builtInCatalog());
    for (final name in ['LoginServer', 'PrototypeServer']) {
      final file = File(path.join(
          root, 'target/classes/group/zn/zero/prototype/$name.class'));
      await file.parent.create(recursive: true);
      await file
          .writeAsBytes([0]); // Mock build metadata; no Java/provider claim.
    }
    final jar = File(path.join(root, 'target/dependency/test-fixture.jar'));
    await jar.parent.create(recursive: true);
    await jar.writeAsBytes([0]);
    environment = File(path.join(suite.path, 'synthetic.properties'));
    await environment.writeAsString(_environmentText);
    project = await AccountWalletProject.inspect(
        AccountWalletSettings(root), AccountWalletKind.account);
  });
  tearDownAll(() async {
    await suite.delete(recursive: true);
  });

  Future<Directory> evidence() => suite.createTemp('evidence-');
  AccountWalletSettings settings() =>
      AccountWalletSettings(root, environmentFile: environment.path);

  test(
      'strict settings reject commands, credentials, bad references and wallet fault',
      () async {
    final file = File(path.join(suite.path, 'settings.json'));
    final normal = {
      'generatedDirectory': root,
      'environmentFile': environment.path
    };
    await file.writeAsString(jsonEncode(normal));
    expect(
        (await AccountWalletSettings.load(file.path, AccountWalletKind.account))
            .generatedDirectory,
        root);
    for (final update in [
      {'password': 'private-raw-canary'},
      {'command': 'private-raw-canary'},
      {'timeoutSeconds': 3000},
      {'generatedDirectory': 'relative'},
      {'environmentFile': null},
      {'environmentFile': 'relative'},
      {'runtimeClasspathFile': 4},
      {'redisFaultFile': 'relative'}
    ]) {
      await file.writeAsString(jsonEncode({...normal, ...update}));
      await expectLater(
          AccountWalletSettings.load(file.path, AccountWalletKind.account),
          throwsA(anything));
    }
    await file.writeAsString(
        jsonEncode({...normal, 'redisFaultFile': environment.path}));
    await expectLater(
        AccountWalletSettings.load(file.path, AccountWalletKind.wallet),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test(
      'new evidence rejects existing, project overlap and credential copy without modifying files',
      () async {
    final user =
        File(path.join(root, 'verification/WalletAcceptanceFixture.java'));
    await user.parent.create(recursive: true);
    await user.writeAsString('real user fixture must survive');
    final existing = await evidence();
    await File(path.join(existing.path, 'keep.txt')).writeAsString('keep');
    for (final destination in [
      existing.path,
      root,
      path.join(root, 'nested-evidence'),
      suite.path
    ]) {
      await expectLater(createAccountWalletEvidence(settings(), destination),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
    expect(await user.readAsString(), 'real user fixture must survive');
    expect(await File(path.join(existing.path, 'keep.txt')).readAsString(),
        'keep');
    final providerInProject =
        AccountWalletSettings(root, environmentFile: user.path);
    await expectLater(
        createAccountWalletEvidence(
            providerInProject, path.join(suite.path, 'new-output')),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test(
      'public runner refuses project evidence and existing report before writing',
      () async {
    final reportFile = File(path.join(root, 'verification/report.json'));
    await reportFile.writeAsString('user report');
    final runner = AccountWalletAcceptanceRunner(
        settings(), reportFile.parent, AccountWalletKind.account);
    expect(await runner.execute((_) async => fail('must not execute')), 2);
    expect(await reportFile.readAsString(), 'user report');
  });

  test(
      'tool fixture is a separately hashed asset and preserves an existing user fixture',
      () async {
    final details = <String, Object?>{};
    final source =
        await accountWalletFixture('WalletAcceptanceFixture.java', details);
    expect(path.isWithin(root, source), isFalse);
    expect((details['trustedFixture'] as Map)['sha256'],
        matches(r'^[a-f0-9]{64}$'));
    expect(await File(source).readAsString(),
        contains('WALLET_IDEMPOTENCY_CONFLICT'));
    expect(
        await File(path.join(root, 'verification/WalletAcceptanceFixture.java'))
            .readAsString(),
        'real user fixture must survive');
  });

  test(
      'profile admission precedes invalid credential parsing and process acquisition',
      () async {
    final malformed = File(path.join(suite.path, 'malformed.properties'));
    await malformed.writeAsString('do not parse private-raw-canary');
    final output = await evidence();
    final runner = AccountWalletAcceptanceRunner(
        AccountWalletSettings(root, environmentFile: malformed.path),
        output,
        AccountWalletKind.wallet);
    expect(await runner.execute((_) async => fail('wrong profile')), 1);
    final report = jsonDecode(
        await File(path.join(output.path, 'report.json')).readAsString());
    expect(report['commands'], isEmpty);
    expect(report['environment'], isNull);
  });

  test(
      'role environment reads only selected keys; optional TABLE is forwarded only to login',
      () async {
    final values = <String, String>{
      ..._environment,
      'ZERO_POSTGRESQL_TABLE': 'test_accounts'
    };
    final loaded = await AccountWalletEnvironment.load(
        AccountWalletSettings(root, inheritedEnvironment: true), project,
        parent: _SelectedOnlyMap(values));
    expect(loaded.selected('LoginServer')['ZERO_POSTGRESQL_TABLE'],
        'test_accounts');
    expect(
        loaded.selected('PrototypeServer').containsKey('ZERO_POSTGRESQL_TABLE'),
        isFalse);
    expect(
        loaded.values.containsKey('ZERO_GAME_MONITOR_BEARER_TOKEN'), isFalse);
    expect(loaded.values.containsKey('ZERO_GAME_CONFIG_ROOT'), isFalse);
    final rejected = File(path.join(suite.path, 'injected.properties'));
    await rejected.writeAsString(
        '$_environmentText\nJAVA_TOOL_OPTIONS=-agentlib:private-raw-canary\n');
    await expectLater(
        AccountWalletEnvironment.load(
            AccountWalletSettings(root, environmentFile: rejected.path),
            project),
        throwsA(isA<NetworkAcceptanceFailure>()));
    await rejected.writeAsString('\uFEFF$_environmentText');
    expect(
        (await AccountWalletEnvironment.load(
                AccountWalletSettings(root, environmentFile: rejected.path),
                project))
            .values,
        _environment);
  });

  test(
      'outbox source is required and reaches game and persistence only for that selected profile',
      () async {
    AccountWalletProject selected(String id) => AccountWalletProject(root, id,
        false, false, false, project.ttlMillis, project.classpath, const {});
    final ledger = selected('account-wallet-mongo-replica-set-v1');
    final outbox = selected('account-wallet-outbox-kafka-v1');
    final legacy = AccountWalletSettings(root, inheritedEnvironment: true);
    final base = {..._environment, 'ZERO_POSTGRESQL_TABLE': 'test_accounts'};
    for (final ordinary in [project, ledger]) {
      final loaded = await AccountWalletEnvironment.load(legacy, ordinary,
          parent: _SelectedOnlyMap(base));
      expect(loaded.values.containsKey('ZERO_OUTBOX_SOURCE_ID'), isFalse);
      expect(
          loaded
              .selected('PrototypeServer')
              .containsKey('ZERO_OUTBOX_SOURCE_ID'),
          isFalse);
      expect(loaded.mongoPersistence().keys.toSet(),
          {'ZERO_MONGO_URI', 'ZERO_MONGO_DATABASE'});
    }
    await expectLater(AccountWalletEnvironment.load(settings(), outbox),
        throwsA(isA<NetworkAcceptanceFailure>()));
    final external = File(path.join(suite.path, 'outbox.properties'));
    await external.writeAsString(
        '$_environmentText\nZERO_OUTBOX_SOURCE_ID=synthetic-source\n');
    final loaded = await AccountWalletEnvironment.load(
        AccountWalletSettings(root, environmentFile: external.path), outbox);
    expect(loaded.selected('PrototypeServer')['ZERO_OUTBOX_SOURCE_ID'],
        'synthetic-source');
    expect(loaded.selected('LoginServer').containsKey('ZERO_OUTBOX_SOURCE_ID'),
        isFalse);
    expect(loaded.mongoPersistence(), {
      'ZERO_MONGO_URI': _environment['ZERO_MONGO_URI'],
      'ZERO_MONGO_DATABASE': _environment['ZERO_MONGO_DATABASE'],
      'ZERO_OUTBOX_SOURCE_ID': 'synthetic-source'
    });
    for (final ordinary in [project, ledger]) {
      await expectLater(
          AccountWalletEnvironment.load(
              AccountWalletSettings(root, environmentFile: external.path),
              ordinary),
          throwsA(isA<NetworkAcceptanceFailure>()));
    }
  });

  test(
      'managed source modification is rejected without repairing or overwriting it',
      () async {
    final file = File(path.join(root, 'README.md'));
    final original = await file.readAsBytes();
    try {
      await file.writeAsString('user managed change sentinel');
      await expectLater(
          AccountWalletProject.inspect(settings(), AccountWalletKind.account),
          throwsA(isA<NetworkAcceptanceFailure>()));
      expect(await file.readAsString(), 'user managed change sentinel');
    } finally {
      await file.writeAsBytes(original);
    }
  });

  test(
      'actual mock child EOF, dual-stream tail and real ephemeral port release are required',
      () async {
    final script = await _script(suite, r'''import 'dart:io';
Future<void> main() async {
 final socket=await ServerSocket.bind(InternetAddress.loopbackIPv4,0);
 print('LOGIN_SERVER_READY port=${socket.port}');
 await stdin.drain<void>(); await socket.close();
 stderr.write('complete stderr tail'); stdout.write('LOGIN_SERVER_CLOSED');
}''');
    final adapter = _ScriptAdapter(script);
    final session = AccountWalletSession(await evidence(), adapter: adapter);
    final env = await AccountWalletEnvironment.load(settings(), project);
    final server = await session.server(project, env, 'LoginServer');
    await server.stop();
    await session.close();
    expect(adapter.arguments.single.last, '0');
    expect(adapter.environments.single.keys, contains('ZERO_LOGIN_REDIS_URI'));
    expect(adapter.environments.single.keys, isNot(contains('ZERO_MONGO_URI')));
    expect(server.child.record['exitCode'], 0);
    expect(server.child.record['portsReleased'], isTrue);
    expect(server.child.output, contains('complete stderr tail'));
    expect(session.cleanupFailures, isEmpty);
  });

  test(
      'server exit0 without CLOSED is failure; process kill is never natural success',
      () async {
    final script = await _script(suite, r'''import 'dart:io';
Future<void> main() async { final s=await ServerSocket.bind(InternetAddress.loopbackIPv4,0);
 print('LOGIN_SERVER_READY port=${s.port}'); await stdin.drain<void>(); await s.close(); }''');
    final session =
        AccountWalletSession(await evidence(), adapter: _ScriptAdapter(script));
    final server = await session.server(
        project,
        await AccountWalletEnvironment.load(settings(), project),
        'LoginServer');
    await expectLater(server.stop(), throwsA(isA<NetworkAcceptanceFailure>()));
    expect(server.child.record['portsReleased'], isNull);
    await session.close();
  });

  test(
      'timeout stops and observes only the owned child, reports failed rather than skipped',
      () async {
    final script = await _script(suite,
        "import 'dart:io'; Future<void> main() async { print('READY'); await stdin.drain<void>(); }");
    final adapter = _ScriptAdapter(script);
    final output = await evidence();
    final runner = AccountWalletAcceptanceRunner(
        settings(), output, AccountWalletKind.account,
        adapter: adapter);
    final result = await runner.execute((context) async {
      await context.stage('finite-child', () async {
        final child = await context.session.start('java', const [],
            workingDirectory: root, environment: const {});
        await context.session.line(child, 'READY');
        await context.session
            .finish(child, timeout: const Duration(milliseconds: 80));
      });
    });
    expect(result, 1);
    expect(await adapter.child!.exitCode, isNotNull);
    final report = jsonDecode(
        await File(path.join(output.path, 'report.json')).readAsString());
    expect(report['timedOut'], isTrue);
    expect(
        (report['stages'] as List)
            .singleWhere((row) => row['stage'] == 'finite-child')['status'],
        'timed-out');
    expect(
        (report['stages'] as List).singleWhere(
            (row) => row['stage'] == 'account-room-and-persistence')['status'],
        'not-executed');
    expect((report['commands'] as List).single['termination'],
        'task-owned-cleanup-stop');
  });

  test(
      'public cancellation awaits child cleanup and is distinctly cancelled130',
      () async {
    final script = await _script(suite,
        "import 'dart:io'; Future<void> main() async { print('READY'); await stdin.drain<void>(); }");
    final adapter = _ScriptAdapter(script);
    final output = await evidence();
    final runner = AccountWalletAcceptanceRunner(
        settings(), output, AccountWalletKind.account,
        adapter: adapter);
    final ready = Completer<void>();
    final running = runner.execute((context) async {
      final child = await context.session.start('java', const [],
          workingDirectory: root, environment: const {});
      await context.session.line(child, 'READY');
      ready.complete();
      await context.session.wait(Completer<void>().future);
    });
    await ready.future.timeout(const Duration(seconds: 15));
    runner.cancel();
    expect(await running, 130);
    expect(await adapter.child!.exitCode, isNotNull);
    final report = jsonDecode(
        await File(path.join(output.path, 'report.json')).readAsString());
    expect(report['status'], 'cancelled');
    expect(report['cleanupFailures'], isEmpty);
  });

  for (final unsafe in [false, true]) {
    test(
        '${unsafe ? 'configuration dump' : 'raw credential'} in final stream tail overrides cancellation',
        () async {
      final text = unsafe
          ? 'ProducerConfig values:'
          : 'synthetic-private-password-786431';
      final script = await _script(suite,
          "import 'dart:io'; Future<void> main() async { print('READY'); await stdin.drain<void>(); stderr.write('$text'); }");
      final adapter = _ScriptAdapter(script);
      final output = await evidence();
      final runner = AccountWalletAcceptanceRunner(
          settings(), output, AccountWalletKind.account,
          adapter: adapter);
      final result = await runner.execute((context) async {
        final child = await context.session.start('java', const [],
            workingDirectory: root, environment: const {});
        await context.session.line(child, 'READY');
        await child.managed.process.stdin.close();
        runner.cancel();
        await child
            .managed.exitCode; // Physical exit + both complete stream tails.
      });
      expect(result, 1);
      final reportText =
          await File(path.join(output.path, 'report.json')).readAsString();
      final report = jsonDecode(reportText);
      expect(report['status'], 'failed');
      expect(report[unsafe ? 'unsafeDiagnostics' : 'secretOutput'], isTrue);
      final log =
          await File(path.join(output.path, 'child-1.log')).readAsString();
      if (!unsafe) {
        expect(log, isNot(contains(text)));
        expect(reportText, isNot(contains(text)));
      }
    });
  }

  test('cancel never masks an explicit recovery failure', () async {
    final output = await evidence();
    final runner = AccountWalletAcceptanceRunner(
        settings(), output, AccountWalletKind.account);
    expect(
        await runner.execute((context) async {
          runner.cancel();
          throw const NetworkDockerFaultRecoveryFailure(
              null, NetworkDockerFaultFailure('synthetic restoration failure'));
        }),
        1);
  });

  test(
      'cancellation received at the final business boundary cannot become success',
      () async {
    final output = await evidence();
    final runner = AccountWalletAcceptanceRunner(
        settings(), output, AccountWalletKind.account);
    expect(
        await runner.execute((_) async {
          runner.cancel();
        }),
        130);
  });

  test(
      'raw secret in the final result fields is checked before exit-code selection',
      () async {
    final external = File(path.join(suite.path, 'result-word.properties'));
    await external.writeAsString(_environmentText.replaceFirst(
        'synthetic-private-password-786431', 'cancelled'));
    final output = await evidence();
    final runner = AccountWalletAcceptanceRunner(
        AccountWalletSettings(root, environmentFile: external.path),
        output,
        AccountWalletKind.account);
    expect(
        await runner.execute((_) async {
          runner.cancel();
        }),
        1);
    final text =
        await File(path.join(output.path, 'report.json')).readAsString();
    final report = jsonDecode(text);
    expect(report['secretOutput'], isTrue);
    expect(report['status'], 'failed');
    expect(text, isNot(contains('cancelled')));
  });

  test(
      'typed JSON redaction keeps numeric metadata valid for a synthetic short secret',
      () async {
    final session = AccountWalletSession(await evidence());
    session.protect('1');
    final value =
        jsonDecode(session.sanitizedJson({'exitCode': 1, 'path': 'own-1.log'}));
    expect(value['exitCode'], 1);
    expect(value['path'], 'own-<redacted>.log');
    expect(session.secretOutput, isTrue);
    await session.close();
  });

  test(
      'missing or ambiguous SLF4J diagnostics cannot be accepted as clean output',
      () async {
    for (final line in [
      'SLF4J: Failed to load class "org.slf4j.impl.StaticLoggerBinder".',
      'SLF4J: Defaulting to no-operation (NOP) logger implementation',
      'SLF4J: Class path contains multiple SLF4J bindings.',
      'SLF4J: No SLF4J providers were found.'
    ]) {
      final session = AccountWalletSession(await evidence());
      session.inspectOutput(line);
      expect(session.unsafeDiagnostics, isTrue);
      await session.close();
    }
  });

  test('late child start is tracked and stopped after cancellation', () async {
    final script = await _script(suite,
        "import 'dart:io'; Future<void> main() async { print('READY'); await stdin.drain<void>(); }");
    final gate = Completer<void>();
    final adapter = _ScriptAdapter(script, gate: gate);
    final session = AccountWalletSession(await evidence(), adapter: adapter);
    final starting = session.start('java', const [],
        workingDirectory: root, environment: const {});
    final observed =
        expectLater(starting, throwsA(isA<NetworkAcceptanceFailure>()));
    session.cancel();
    await observed;
    final closing = session.close();
    gate.complete();
    await closing;
    expect(session.children, hasLength(1));
    expect(await adapter.child!.exitCode, isNotNull);
    expect(session.cleanupFailures, isEmpty);
  });

  test(
      'bounded WS uses exact correlation, rejects envelope overrides and protects returned tokens',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final upgraded = <WebSocket>[];
    final listener = server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      upgraded.add(socket);
      socket.listen((frame) {
        final request = jsonDecode(frame as String);
        socket.add(jsonEncode({
          'requestId': request['requestId'],
          'ok': true,
          'sessionToken': 'synthetic-returned-token-914735'
        }));
      });
    });
    final session = AccountWalletSession(await evidence());
    final context = AccountWalletContext(
        settings(),
        project,
        await AccountWalletEnvironment.load(settings(), project),
        session, [], {}, []);
    final client = await AccountWalletClient.connect(server.port, context);
    try {
      expect(
          (await client.ok('account.login', {
            'username': 'synthetic',
            'password': 'synthetic-wire-password'
          }))['ok'],
          isTrue);
      expect(
          session.sanitized('synthetic-returned-token-914735'), '<redacted>');
      await expectLater(client.request('ignored', {'requestId': 'overwrite'}),
          throwsA(isA<NetworkAcceptanceFailure>()));
    } finally {
      await client.close();
      for (final socket in upgraded) {
        await socket.close();
      }
      await listener.cancel();
      await server.close(force: true);
      await session.close();
    }
  });

  test(
      'declared room push and asynchronous auth error cannot satisfy a correlated request',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sockets = <WebSocket>[];
    final listener = server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((frame) {
        final request = jsonDecode(frame as String);
        socket.add(jsonEncode({
          'protocolVersion': 1,
          'type': 'room.stateChanged',
          'requestId': request['requestId'],
          'ok': true,
          'roomId': 'private-room-id',
          'state': 'READY',
          'privateBody': 'private-push-body'
        }));
        socket.add(jsonEncode({
          'protocolVersion': 1,
          'type': 'error',
          'ok': false,
          'code': 'SESSION_UNAVAILABLE',
          'message': 'private-control-body'
        }));
        socket.add(jsonEncode({
          'protocolVersion': 1,
          'requestId': request['requestId'],
          'type': 'room.ready.response',
          'ok': true
        }));
      });
    });
    final session = AccountWalletSession(await evidence());
    final client = AccountWalletClient(
        await WebSocket.connect('ws://127.0.0.1:${server.port}/ws'), session);
    try {
      final response = await client.ok('room.ready', {});
      expect(response['type'], 'room.ready.response');
      await client.expectAsyncError('SESSION_UNAVAILABLE', after: 0);
      // A deliberately injected control error must first be acknowledged.
      await client.expectRoomPush('private-room-id', 'READY', after: 0);
      expect(session.protocolEvents.map((event) => event['kind']),
          ['room.stateChanged', 'error']);
      expect(session.protocolEvents.last['code'], 'SESSION_UNAVAILABLE');
      expect(jsonEncode(session.protocolEvents), isNot(contains('private-')));
      expect(session.invalidProtocol, isFalse);
    } finally {
      await client.close();
      for (final socket in sockets) {
        await socket.close();
      }
      await listener.cancel();
      await server.close(force: true);
      await session.close();
    }
  });

  test(
      'public negative sentinel is not inferred as a secret, while explicit real material still is',
      () async {
    await _withPeer(suite, (socket, request) {
      socket.add(jsonEncode({
        'requestId': request['requestId'],
        'ok': false,
        'code': 'SESSION_UNAVAILABLE'
      }));
    }, (session, client) async {
      await client.error(
          'session.status', {'sessionToken': 'invalid'}, 'SESSION_UNAVAILABLE');
      session.inspectOutput('MongoClientSettings invalidHostNameAllowed=false');
      expect(session.secretOutput, isFalse);
      expect(
          jsonDecode(session.sanitizedJson({'invalidProtocol': false}))[
              'invalidProtocol'],
          isFalse);
      session.protect(
          'invalid'); // Explicitly sourced real material gets no exemption.
      session.inspectOutput('invalid');
      expect(session.secretOutput, isTrue);
    });
  });

  test(
      'unobserved declared async error is a final failure rather than silently ignored',
      () async {
    await _withPeer(suite, (socket, request) {
      socket.add(jsonEncode(
          {'type': 'error', 'ok': false, 'code': 'SESSION_UNAVAILABLE'}));
      socket.add(jsonEncode({'requestId': request['requestId'], 'ok': true}));
    }, (session, client) async {
      await client.ok('room.ready', {});
      await client.close();
      expect(session.invalidProtocol, isTrue);
      await session.close();
      expect(
          await session
              .writeReportResult({'protocolEvents': session.protocolEvents}, 0),
          1);
    });
  });

  test(
      'notification queue is bounded and an unknown uncorrelated response is still rejected',
      () async {
    for (final flood in [false, true]) {
      await _withPeer(suite, (socket, request) {
        if (flood) {
          for (var i = 0; i < 65; i++) {
            socket.add(jsonEncode({
              'type': 'room.stateChanged',
              'ok': true,
              'roomId': 'room',
              'state': 'READY'
            }));
          }
        } else {
          socket.add(jsonEncode({'type': 'untrusted-type', 'ok': true}));
        }
      }, (session, client) async {
        await expectLater(client.ok('room.ready', {}),
            throwsA(isA<NetworkAcceptanceFailure>()));
        expect(session.invalidProtocol, isTrue);
        expect(session.protocolEvents.length, lessThanOrEqualTo(64));
      });
    }
  });

  test(
      'notification observation cancellation is bounded and does not invent an event',
      () async {
    await _withPeer(suite, (_, __) {}, (session, client) async {
      final observing = client.expectRoomPush('room', 'READY', after: 0);
      final result =
          expectLater(observing, throwsA(isA<NetworkAcceptanceFailure>()));
      session.cancel();
      await result;
      expect(session.protocolEvents, isEmpty);
      expect(session.invalidProtocol, isFalse);
    });
  });

  test(
      'shared final report requires observed cleanup and refuses an existing user report',
      () async {
    final output = await evidence();
    final session = AccountWalletSession(output);
    await expectLater(session.writeReportResult({}, 0),
        throwsA(isA<NetworkAcceptanceFailure>()));
    await session.close();
    final file = File(path.join(output.path, 'report.json'));
    await file.writeAsString('user report sentinel');
    await expectLater(session.writeReportResult({}, 0),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(await file.readAsString(), 'user report sentinel');
  });

  test('shared final report cannot turn a received cancellation into success',
      () async {
    final session = AccountWalletSession(await evidence());
    session.cancel();
    await session.close();
    expect(await session.writeReportResult({}, 0), 130);
  });

  for (final outbox in [false, true]) {
    test('wallet admits common account-room acceptance, outbox=$outbox', () async {
      var blueprint = const AccountAccessRequirementUseCase().addTo(
          const RoomLifecycleRequirementUseCase().addTo(BlueprintDocument(
              project: ProjectSpec(
                  id: outbox ? 'wallet-outbox-unit' : 'wallet-unit',
                  name: 'Wallet unit'))));
      blueprint = const WalletLedgerRequirementUseCase().addTo(blueprint);
      if (outbox)
        blueprint =
            const WalletOutboxDeliveryRequirementUseCase().addTo(blueprint);
      final output = path.join(
          suite.path, outbox ? 'outbox-admission' : 'wallet-admission');
      await RepositoryGenerationService().generate(
          repositoryRoot: Directory('../../../..').absolute.path,
          outputDirectory: output,
          blueprint: blueprint,
          catalog: builtInCatalog());
      for (final name in ['LoginServer', 'PrototypeServer']) {
        final file = File(path.join(
            output, 'target/classes/group/zn/zero/prototype/$name.class'));
        await file.parent.create(recursive: true);
        await file.writeAsBytes([0]);
      }
      final jar = File(path.join(output, 'target/dependency/test-fixture.jar'));
      await jar.parent.create(recursive: true);
      await jar.writeAsBytes([0]);
      final result = await AccountWalletProject.inspect(
          AccountWalletSettings(output), AccountWalletKind.account);
      expect(result.outbox, outbox);
      expect(
          result.profile,
          outbox
              ? 'account-wallet-outbox-kafka-v1'
              : 'account-wallet-mongo-replica-set-v1');
    });
  }

  test('oversize WS response fails pending request with a stable diagnostic',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final upgraded = <WebSocket>[];
    final listener = server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      upgraded.add(socket);
      socket.listen((_) => socket.add('x' * 65537));
    });
    final session = AccountWalletSession(await evidence());
    final client = AccountWalletClient(
        await WebSocket.connect('ws://127.0.0.1:${server.port}/ws'), session);
    try {
      await expectLater(
          client.ok('probe', {}), throwsA(isA<NetworkAcceptanceFailure>()));
    } finally {
      await client.close();
      for (final socket in upgraded) {
        await socket.close();
      }
      await listener.cancel();
      await server.close(force: true);
      await session.close();
    }
  });

  test('monitor HTTP body has a fixed limit and closes its owned connection',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final listener = server.listen((request) async {
      request.response.write('x' * 65537);
      await request.response.close();
    });
    final session = AccountWalletSession(await evidence());
    try {
      await expectLater(
          accountWalletHttpGet(session, server.port, 'metrics', null),
          throwsA(isA<NetworkAcceptanceFailure>()));
    } finally {
      await listener.cancel();
      await server.close(force: true);
      await session.close();
    }
  });
}

const _environment = {
  'ZERO_POSTGRESQL_URL': 'jdbc:postgresql://localhost:1/test',
  'ZERO_POSTGRES_USER': 'synthetic_user',
  'ZERO_POSTGRES_PASSWORD': 'synthetic-private-password-786431',
  'ZERO_LOGIN_REDIS_URI': 'redis://synthetic-login-password@localhost:1/0',
  'ZERO_GAME_REDIS_URI': 'redis://synthetic-game-password@localhost:1/0',
  'ZERO_MONGO_URI':
      'mongodb://synthetic:synthetic-mongo-password@localhost:1/test',
  'ZERO_MONGO_DATABASE': 'synthetic_test'
};
final _environmentText = _environment.entries
    .map((entry) => '${entry.key}=${entry.value}')
    .join('\n');

class _SelectedOnlyMap extends MapBase<String, String> {
  final Map<String, String> valuesByKey;
  _SelectedOnlyMap(this.valuesByKey);
  @override
  String? operator [](Object? key) {
    if (!valuesByKey.containsKey(key))
      throw StateError('unselected environment value was read');
    return valuesByKey[key];
  }

  @override
  Iterable<String> get keys => [
        ...valuesByKey.keys,
        'ZERO_OUTBOX_SOURCE_ID',
        'ZERO_UNSELECTED_SECRET',
        'java_tool_options'
      ];
  @override
  void operator []=(String key, String value) =>
      throw UnsupportedError('read only');
  @override
  String? remove(Object? key) => throw UnsupportedError('read only');
  @override
  void clear() => throw UnsupportedError('read only');
}

Future<String> _script(Directory directory, String source) async {
  final file = File(path.join(
      directory.path, 'child-${DateTime.now().microsecondsSinceEpoch}.dart'));
  await file.writeAsString(source);
  return file.path;
}

Future<void> _withPeer(
    Directory suite,
    void Function(WebSocket, Map<String, dynamic>) reply,
    Future<void> Function(AccountWalletSession, AccountWalletClient)
        check) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final sockets = <WebSocket>[];
  final listener = server.listen((request) async {
    final socket = await WebSocketTransformer.upgrade(request);
    sockets.add(socket);
    socket.listen((frame) =>
        reply(socket, jsonDecode(frame as String) as Map<String, dynamic>));
  });
  final session =
      AccountWalletSession(await suite.createTemp('wire-evidence-'));
  final client = AccountWalletClient(
      await WebSocket.connect('ws://127.0.0.1:${server.port}/ws'), session);
  try {
    await check(session, client);
  } finally {
    await client.close();
    for (final socket in sockets) {
      await socket.close();
    }
    await listener.cancel();
    await server.close(force: true);
    await session.close();
  }
}

class _ScriptAdapter extends IoProcessAdapter {
  final String script;
  final Completer<void>? gate;
  final List<List<String>> arguments = [];
  final List<Map<String, String>> environments = [];
  ManagedProcess? child;
  _ScriptAdapter(this.script, {this.gate});
  @override
  Future<ManagedProcess> start(String executable, List<String> args,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    arguments.add(args);
    environments.add(Map.of(environment ?? {}));
    if (gate != null) await gate!.future;
    return child = await super.start(Platform.resolvedExecutable, [script],
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: includeParentEnvironment);
  }
}
