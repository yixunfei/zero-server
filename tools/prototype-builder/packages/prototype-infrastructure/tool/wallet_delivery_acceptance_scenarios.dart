part of 'wallet_delivery_acceptance_runner.dart';

const _deliveryStages = [
  'D01-project-materials',
  'diagnostic-binding',
  'D02-fixture-compile',
  'configuration-fail-fast',
  'D03-new-topic-empty-wallet',
  'D04-two-default-consumers',
  'D03-D14-user-service',
  'D04-default-dispatcher',
  'D04-real-published-applied',
  'D15-default-workers-natural-close',
  'D06-lost-application-ack',
  'D08-D09-lease-replay',
  'D05-projection-order-conflict',
  'D13-owned-migration',
  'D07-exact-kafka-pause',
  'D05-broker-duplicate-restart',
  'D10-malformed-quarantine',
  'D09-consumer-audit-replay',
  'D11-controlled-commit-failure',
  'D12-retention-refusal'
];

/// 各固定场景复用同一会话，不建立另一套进程或资源owner。
extension _WalletDeliveryScenarios on WalletDeliveryAcceptanceRunner {
  Future<void> _inspectInputs() async {
    const names = _deliveryStages;
    await stage(names[0], () async {
      _project = await AccountWalletProject.inspect(
          settings.projectSettings, AccountWalletKind.wallet);
      requireAccountWallet(_project.outbox, 'exact delivery profile required');
      details['project'] = _project.report;
      _materials = await WalletDeliveryMaterials.load(settings, evidence.path);
      for (final value in _materials.secrets) session.protect(value);
      details['selectedMaterials'] = _materials.report;
      details['settings'] = {
        'reference': settings.settingsFile,
        'sha256': settings.settingsSha256
      };
      details['topic'] = settings.topic;
      details['consumerGroup'] = settings.group;
      final user = <String, String>{};
      for (final relative in [
        ...walletDeliveryUserSources.keys,
        'target/classes/example/acceptance/WalletRewardService.class',
        'src/main/java/group/zn/zero/prototype/WalletOutboxRuntime.java',
        'src/main/java/group/zn/zero/prototype/WalletOutboxAdmin.java',
        'target/classes/group/zn/zero/prototype/WalletOutboxRuntime.class',
        'target/classes/group/zn/zero/prototype/WalletOutboxAdmin.class'
      ]) {
        final file = await acceptanceInsideFile(_project.root, relative);
        user[relative] = sha256
            .convert(await readAcceptanceBytes(file.path, 2 * 1024 * 1024))
            .toString();
      }
      details['entrypointAndUserFiles'] = user;
      for (final name in [
        'WalletDeliveryDiagnostics.java',
        'WalletDeliveryFixture.java',
        'WalletDeliverySafety.java',
        'WalletDeliveryConsumerSafety.java'
      ]) {
        final file = await walletDeliveryFixtureFile(name);
        _assets[file.path] = sha256
            .convert(await readAcceptanceBytes(file.path, 262144))
            .toString();
      }
      details['toolAssets'] = _assets;
      details['toolSources'] = await walletDeliveryToolSources();
    });
  }

  Future<void> _prepareFixtures() async {
    const names = _deliveryStages;
    await stage(names[1], () async {
      final file =
          await walletDeliveryFixtureFile('WalletDeliveryDiagnostics.java');
      final output = await run(file.path, [],
          environment: const {}, classpath: _project.classpath);
      requireAccountWallet(
          output.contains(
              'DELIVERY_DIAGNOSTICS_READY factory=org.slf4j.impl.SimpleLoggerFactory'),
          'actual diagnostic binding unavailable');
    });
    await stage(names[2], () async {
      final output =
          await Directory(path.join(evidence.path, 'fixture-classes')).create();
      final javac = path.join(path.dirname(javaExecutable),
          Platform.isWindows ? 'javac.exe' : 'javac');
      final executable = path.dirname(javaExecutable) == '.' ? 'javac' : javac;
      final child = await session.start(
          executable,
          [
            '-encoding',
            'UTF-8',
            '-cp',
            _project.classpath,
            '-d',
            output.path,
            ..._assets.keys
          ],
          workingDirectory: _project.root,
          environment: const {},
          purpose: 'compile-hashed-QA-assets');
      requireAccountWallet(
          await session.finish(child) == 0, 'QA fixture compilation failed');
      _classpath =
          '${output.path}${Platform.isWindows ? ';' : ':'}${_project.classpath}';
    });
    await stage(names[3], () async {
      await run('group.zn.zero.prototype.WalletOutboxRuntime', ['invalid-mode'],
          expectedFailure: 'IllegalArgumentException');
      final missing = _materials.worker(settings, 'invalid-config')
        ..remove('ZERO_MONGO_URI');
      await run('group.zn.zero.prototype.WalletOutboxRuntime', ['dispatcher'],
          environment: missing, expectedFailure: 'ZERO_MONGO_URI');
      final authentication = <String, Object?>{
        'kafka': 'not-selected',
        'mongo': 'not-selected'
      };
      details['authenticationRejections'] = authentication;
      if (settings.negativeKafkaPropertiesFile != null) {
        final values = _materials.fixture(settings)
          ..['ZERO_OUTBOX_KAFKA_PROPERTIES_FILE'] =
              settings.negativeKafkaPropertiesFile!;
        await run('group.zn.zero.outbox.kafka.WalletDeliveryFixture',
            ['broker-probe'],
            environment: values,
            expectedFailure: 'category=SaslAuthenticationException');
        authentication['kafka'] = 'passed';
      }
      if (_materials.negativeMongo != null) {
        await run(
            'group.zn.zero.outbox.kafka.WalletDeliveryFixture', ['mongo-probe'],
            environment: _materials.negativeMongo!,
            expectedFailure: 'category=MongoCommandException code=18');
        authentication['mongo'] = 'passed';
      }
    });
  }

  Future<void> _defaultDelivery() async {
    const names = _deliveryStages;
    await stage(names[4], () => fixture('prepare', 'DELIVERY_PREPARED'));
    final consumers = <AccountWalletChild>[];
    await stage(names[5], () async {
      for (var i = 0; i < 2; i++) {
        final child = await worker('consumer', 'consumer-$i', 35);
        consumers.add(child);
        await session.line(child, 'OUTBOX_CONSUMER_STARTING');
      }
      await fixture('assignments', 'DELIVERY_ASSIGNMENTS');
    });
    await stage(
        names[6], () => fixture('seed', 'DELIVERY_SEEDED userReward=77'));
    late AccountWalletChild dispatcher;
    await stage(names[7], () async {
      dispatcher = await worker('dispatcher', 'dispatcher', 18);
      await session.line(dispatcher, 'OUTBOX_DISPATCHER_READY');
    });
    await stage(names[8], () => fixture('verify', 'DELIVERY_VERIFIED'));
    await stage(names[9], () async {
      for (final child in [dispatcher, ...consumers]) {
        requireAccountWallet(
            await session.finish(child, timeout: const Duration(seconds: 45)) ==
                    0 &&
                child.managed.stdoutLines.contains('OUTBOX_STOPPED'),
            'default worker did not close naturally');
        child.record['naturalStoppedMarker'] = true;
      }
      final metrics = <String, String>{};
      for (final name in ['dispatcher', 'consumer-0', 'consumer-1']) {
        final file = await acceptanceInsideFile(evidence.path, '$name.metrics');
        final text = await readNetworkText(file.path, 65536);
        session.inspectOutput(text);
        requireAccountWallet(
            text.contains('wallet_'), 'actual worker metrics unavailable');
        metrics[name] = sha256.convert(utf8.encode(text)).toString();
      }
      details['workerMetrics'] = metrics;
    });
  }

  Future<void> _controlledDelivery() async {
    const names = _deliveryStages;
    if (settings.controlled) {
      await stage(names[10], () => safety('unknown', 'DELIVERY_UNKNOWN'));
      await stage(
          names[11], () => safety('lease-replay', 'DELIVERY_LEASE_REPLAY'));
      await stage(names[12],
          () => safety('projection-order', 'DELIVERY_PROJECTION_ORDER'));
      await stage(names[13], () => safety('migration', 'DELIVERY_MIGRATION'));
      if (settings.kafkaFault != null) {
        await stage(names[14], () async {
          await safety('pause-seed', 'DELIVERY_PAUSE_SEEDED');
          final fault = NetworkDockerPauseFault(
              target: settings.kafkaFault!,
              workingDirectory: _project.root,
              timeout: const Duration(seconds: 30),
              adapter: session.adapter);
          _fault = fault;
          try {
            await runWalletDeliveryKafkaPause(
                session: session,
                project: _project,
                environment: _materials.fixture(settings),
                fixtureClasspath: _classpath,
                fault: fault);
          } finally {
            details['kafkaFault'] = fault.report;
            details['dockerCommands'] = fault.commands;
          }
        });
      } else {
        mark(names[14], 'not-selected');
      }
      await stage(names[15], () => consumer('duplicate', 'DELIVERY_DUPLICATE'));
      await stage(names[16], () => consumer('malformed', 'DELIVERY_MALFORMED'));
      await stage(names[17], _quarantineReplay);
      await stage(names[18],
          () => consumer('commit-controlled', 'DELIVERY_COMMIT_CONTROLLED'));
      // Destructive operation is last, against the newly created task topic only.
      await stage(names[19], () => consumer('retention', 'DELIVERY_RETENTION'));
    } else {
      for (final name in names.skip(10)) {
        mark(name, 'not-selected');
      }
    }
  }
}
