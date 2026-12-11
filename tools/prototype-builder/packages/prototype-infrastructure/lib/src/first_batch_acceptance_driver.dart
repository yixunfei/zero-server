import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import 'process_adapter.dart';

class FirstBatchAcceptanceReport {
  final String projectDirectory;
  final int port;
  final String roomId;
  final List<ProcessRunResult> commands;
  final List<String> scenarios;
  final List<Map<String, Object?>> serverLifecycles;

  const FirstBatchAcceptanceReport({
    required this.projectDirectory,
    required this.port,
    required this.roomId,
    required this.commands,
    required this.scenarios,
    this.serverLifecycles = const [],
  });

  Map<String, dynamic> toJson() => {
        'projectDirectory': projectDirectory,
        'protocolEndpoint': 'ws://127.0.0.1:$port/ws',
        'roomId': roomId,
        'commands': commands
            .map((result) => {
                  'executable': result.executable,
                  'arguments': result.arguments,
                  'exitCode': result.exitCode,
                  'timedOut': result.timedOut,
                  'elapsedMs': result.elapsed.inMilliseconds,
                })
            .toList(growable: false),
        'scenarios': scenarios,
        'serverLifecycles': serverLifecycles,
      };
}

class FirstBatchAcceptanceException implements Exception {
  final String message;

  const FirstBatchAcceptanceException(this.message);

  @override
  String toString() => 'FirstBatchAcceptanceException: $message';
}

class FirstBatchAcceptanceDriver {
  final IoProcessAdapter processes;
  final String mavenExecutable;
  final bool identityProfile;
  final List<String> serverJvmArguments;

  FirstBatchAcceptanceDriver({
    this.processes = const IoProcessAdapter(),
    String? mavenExecutable,
    this.identityProfile = false,
    this.serverJvmArguments = const [],
  }) : mavenExecutable =
            mavenExecutable ?? (Platform.isWindows ? 'mvn.cmd' : 'mvn');

  Future<FirstBatchAcceptanceReport> run(String projectDirectory) async {
    final root = path.normalize(path.absolute(projectDirectory));
    if (!await Directory(root).exists()) {
      throw FirstBatchAcceptanceException('输出工程目录不存在：$root');
    }
    final java = _javaExecutable();
    await _requireJava21(java, root);
    final repo = path.join(root, 'verification', 'maven-repository');
    await Directory(repo).create(recursive: true);
    final results = <ProcessRunResult>[];
    final common = [
      '-B',
      '-ntp',
      '-s',
      path.join('verification', 'maven-settings.xml'),
      '-Dmaven.repo.local=$repo',
    ];
    results.add(await _runMaven(root, [...common, 'clean', 'verify']));
    results.add(await _runMaven(root, [
      ...common,
      'dependency:tree',
      '-DoutputType=json',
      '-DoutputFile=verification/dependency-tree.json',
    ]));
    results.add(await _runMaven(root, [
      ...common,
      'dependency:build-classpath',
      '-DincludeScope=test',
      '-Dmdep.outputFile=verification/test-classpath.txt',
    ]));
    await _writeDependencyResolution(root, repo);

    final classpathFile =
        File(path.join(root, 'verification', 'test-classpath.txt'));
    final dependencies = (await classpathFile.readAsString()).trim();
    if (dependencies.isEmpty) {
      throw const FirstBatchAcceptanceException(
        'Maven 没有写出测试运行 classpath。',
      );
    }
    final classpath = [
      path.join(root, 'target', 'test-classes'),
      path.join(root, 'target', 'classes'),
      dependencies,
    ].join(Platform.isWindows ? ';' : ':');
    final lifecycles = <Map<String, Object?>>[];
    final firstServer = await _startServer(java, classpath, root, 0);
    final firstLifecycle = <String, Object?>{
      'pid': firstServer.process.pid,
      'requestedPort': 0,
      'status': 'starting'
    };
    lifecycles.add(firstLifecycle);
    late int port;
    late String endpoint;
    String roomId;
    try {
      port = await _serverPort(firstServer);
      firstLifecycle['actualPort'] = port;
      firstLifecycle['status'] = 'running';
      endpoint = 'ws://127.0.0.1:$port/ws';
      final client = await _runJavaMain(
        java,
        classpath,
        root,
        ['group.zn.zero.prototype.ProtocolClient', endpoint],
      );
      results.add(client);
      roomId = _requiredMarker(
        client.stdout,
        identityProfile
            ? 'IDENTITY_PROTOCOL_SCENARIOS_PASSED room='
            : 'PROTOCOL_SCENARIOS_PASSED room=',
      );
      if (!client.stdout.contains('CLIENT_DEADLINE_RESULT_RESOLVED')) {
        throw const FirstBatchAcceptanceException(
          '协议客户端没有完成 commandStatus 结果查询。',
        );
      }
    } finally {
      await _finishServer(firstServer, root, firstLifecycle, 1);
    }

    final restarted = await _startServer(java, classpath, root, port);
    final restartLifecycle = <String, Object?>{
      'pid': restarted.process.pid,
      'requestedPort': port,
      'status': 'starting'
    };
    lifecycles.add(restartLifecycle);
    try {
      if (await _serverPort(restarted) != port)
        throw const FirstBatchAcceptanceException(
            'restarted listener port changed');
      restartLifecycle['actualPort'] = port;
      restartLifecycle['status'] = 'running';
      final restartProbe = await _runJavaMain(
        java,
        classpath,
        root,
        [
          'group.zn.zero.prototype.ProtocolClient',
          endpoint,
          '--restart-probe',
          roomId,
        ],
      );
      results.add(restartProbe);
      final restartMarker = identityProfile
          ? 'RESTART_SESSION_UNAVAILABLE_CONFIRMED'
          : 'RESTART_UNAVAILABLE_CONFIRMED';
      if (!restartProbe.stdout.contains(restartMarker)) {
        throw const FirstBatchAcceptanceException(
          '重启后输出工程未得到预期的不可恢复证据。',
        );
      }
    } finally {
      await _finishServer(restarted, root, restartLifecycle, 2);
    }

    await _applyUserRuleChange(root);
    results.add(await _runMaven(root, [...common, 'test']));
    return FirstBatchAcceptanceReport(
      projectDirectory: root,
      port: port,
      roomId: roomId,
      commands: List.unmodifiable(results),
      serverLifecycles: List.unmodifiable(lifecycles),
      scenarios: identityProfile
          ? const [
              'Maven Central-only clean verify in an isolated local repository',
              'guest session start, opaque token and bounded TTL',
              'unknown, expired and revoked sessions are rejected',
              'room identity is derived from the session rather than playerId',
              'duplicate session and room commandIds replay without a second mutation',
              'session commandStatus redacts the opaque token',
              'revoked session no longer receives room state pushes',
              'same-process reconnect returns the room snapshot',
              'process restart makes the previous session and room unavailable',
              'a user rule change passes the generated project test suite',
            ]
          : const [
              'Maven Central-only clean verify in an isolated local repository',
              'two-player lifecycle and legal state transitions',
              'illegal state transition is rejected',
              'duplicate commandId replays the committed result',
              'delayed client read resolves the result using commandStatus',
              'same-process reconnect returns the room snapshot',
              'process restart makes the previous room unavailable',
              'a user rule change passes the generated project test suite',
            ],
    );
  }

  Future<ProcessRunResult> _runMaven(
    String root,
    List<String> arguments,
  ) async {
    final result = await processes.run(
      mavenExecutable,
      arguments,
      workingDirectory: root,
      timeout: const Duration(minutes: 10),
    );
    if (!result.succeeded) {
      throw FirstBatchAcceptanceException(
        'Maven 验收失败（exit=${result.exitCode}, timedOut=${result.timedOut}）：'
        '${result.stdout}\n${result.stderr}',
      );
    }
    return result;
  }

  Future<int> _serverPort(ManagedProcess server) async {
    final line = await server.waitForOutput(
        (line) => line.text.startsWith('READY port='),
        timeout: const Duration(seconds: 30));
    final value = int.tryParse(line.text.substring('READY port='.length));
    if (value == null || value <= 0 || value > 65535) {
      throw const FirstBatchAcceptanceException(
          'server did not report an actual bound port');
    }
    return value;
  }

  /// 只对本次创建的直接Java PID发EOF；异常清理不记作自然退出。
  Future<void> _finishServer(ManagedProcess server, String root,
      Map<String, Object?> record, int ordinal) async {
    record['closeRequest'] = 'stdin-eof';
    try {
      await server.process.stdin.close();
      final code = await server.exitCode.timeout(const Duration(seconds: 30));
      record['exitCode'] = code;
      if (code != 0 ||
          !server.stdoutLines.contains('PROTOTYPE_SERVER_CLOSED')) {
        record['status'] = 'close-failed';
        throw const FirstBatchAcceptanceException(
            'server close was not confirmed naturally');
      }
      record['status'] = 'natural-exit';
    } catch (failure) {
      record['status'] =
          failure is TimeoutException ? 'close-timed-out' : 'close-failed';
      record['forcedCleanup'] = true;
      record['exitCode'] = await server.stop();
      rethrow;
    } finally {
      final log =
          path.join(root, 'verification', 'server-lifecycle-$ordinal.log');
      await File(log).writeAsString(
          [...server.stdoutLines, ...server.stderrLines].join('\n'));
      record['log'] = path.relative(log, from: root);
      await server.dispose();
    }
  }

  Future<ManagedProcess> _startServer(
    String java,
    String classpath,
    String root,
    int port,
  ) =>
      processes.start(
        java,
        [
          ...serverJvmArguments,
          '-cp',
          classpath,
          'group.zn.zero.prototype.PrototypeServer',
          '$port',
        ],
        workingDirectory: root,
      );

  Future<ProcessRunResult> _runJavaMain(
    String java,
    String classpath,
    String root,
    List<String> arguments,
  ) async {
    final result = await processes.run(
      java,
      [...serverJvmArguments, '-cp', classpath, ...arguments],
      workingDirectory: root,
      timeout: const Duration(seconds: 30),
    );
    if (!result.succeeded) {
      throw FirstBatchAcceptanceException(
        'Java 协议客户端失败（exit=${result.exitCode}, timedOut=${result.timedOut}）：'
        '${result.stdout}\n${result.stderr}',
      );
    }
    return result;
  }

  Future<void> _requireJava21(String java, String root) async {
    final result = await processes.run(
      java,
      const ['-version'],
      workingDirectory: root,
      timeout: const Duration(seconds: 10),
    );
    final output = '${result.stdout}\n${result.stderr}';
    if (!result.succeeded || !RegExp(r'version "21(?:\.|")').hasMatch(output)) {
      throw FirstBatchAcceptanceException(
        '首批输出工程需要 JDK 21；实际 java -version 输出为：$output',
      );
    }
  }

  String _javaExecutable() {
    final javaHome = Platform.environment['JAVA_HOME'];
    if (javaHome == null || javaHome.isEmpty) return 'java';
    return path.join(
      javaHome,
      'bin',
      Platform.isWindows ? 'java.exe' : 'java',
    );
  }

  String _requiredMarker(String output, String prefix) {
    for (final line in const LineSplitter().convert(output)) {
      if (line.startsWith(prefix)) return line.substring(prefix.length);
    }
    throw FirstBatchAcceptanceException('协议客户端没有输出标记：$prefix');
  }

  Future<void> _applyUserRuleChange(String root) async {
    final roomPath = path.join(
      root,
      'src',
      'main',
      'java',
      'group',
      'zn',
      'zero',
      'prototype',
      'Room.java',
    );
    final roomFile = File(roomPath);
    final original = await roomFile.readAsString();
    const before =
        'if (state != State.WAITING) return Protocol.error("INVALID_STATE", "ready is only accepted while waiting");';
    const after =
        'if (state != State.WAITING || players.get(playerId)) return Protocol.error("INVALID_STATE", "player is already ready or room is not waiting");';
    if (!original.contains(before)) {
      throw const FirstBatchAcceptanceException(
        '输出工程业务规则变更的锚点不存在，未修改文件。',
      );
    }
    await roomFile.writeAsString(
      original.replaceFirst(before, after),
      flush: true,
    );

    final testPath = path.join(
      root,
      'src',
      'test',
      'java',
      'group',
      'zn',
      'zero',
      'prototype',
      'RoomServiceTest.java',
    );
    final testFile = File(testPath);
    final tests = await testFile.readAsString();
    final insertion = identityProfile
        ? '''

  @Test void samePlayerCannotBecomeReadyTwiceWithSessionIdentity() throws Exception {
    ThreadPoolExecutor executor = new ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS,
        new ArrayBlockingQueue<>(32));
    SessionService sessions = new SessionService();
    RoomService service = new RoomService(executor, sessions);
    try {
      ObjectNode login = service.dispatch(command("session.guestStart", "rule-login", null, null, null), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      String token = login.path("sessionToken").asText();
      service.dispatch(command("room.create", "rule-create", "room-rule", token, null), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      service.dispatch(command("room.join", "rule-join", "room-rule", token, null), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      service.dispatch(command("room.ready", "rule-ready-once", "room-rule", token, null), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      ObjectNode repeated = service.dispatch(
          command("room.ready", "rule-ready-twice", "room-rule", token, null), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      assertEquals("INVALID_STATE", repeated.path("code").asText());
    } finally {
      service.close();
      executor.shutdownNow();
    }
  }
'''
        : '''

  @Test void samePlayerCannotBecomeReadyTwice() throws Exception {
    ThreadPoolExecutor executor = new ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS,
        new ArrayBlockingQueue<>(32));
    RoomService service = new RoomService(executor);
    try {
      service.dispatch(command("room.create", "create-rule", "room-rule", "p1"), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      service.dispatch(command("room.join", "join-rule", "room-rule", "p2"), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      service.dispatch(command("room.ready", "ready-once", "room-rule", "p1"), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      ObjectNode repeated = service.dispatch(
          command("room.ready", "ready-twice", "room-rule", "p1"), null)
          .toCompletableFuture().get(2, TimeUnit.SECONDS);
      assertEquals("INVALID_STATE", repeated.path("code").asText());
    } finally {
      service.close();
      executor.shutdownNow();
    }
  }
''';
    final closingBrace = tests.lastIndexOf('}');
    if (closingBrace < 0) {
      throw const FirstBatchAcceptanceException(
        '输出工程 Java 单元测试结构无法识别，未追加用户规则测试。',
      );
    }
    await testFile.writeAsString(
      '${tests.substring(0, closingBrace)}$insertion${tests.substring(closingBrace)}',
      flush: true,
    );
  }

  Future<void> _writeDependencyResolution(
      String root, String repositoryRoot) async {
    final treeFile =
        File(path.join(root, 'verification', 'dependency-tree.json'));
    if (!await treeFile.exists()) {
      throw const FirstBatchAcceptanceException('Maven 没有生成依赖树 JSON。');
    }
    final tree = jsonDecode(await treeFile.readAsString());
    final nodes = <_ResolvedNode>[];
    _collectNodes(tree, nodes);
    final unique = <String, _ResolvedNode>{
      for (final node in nodes) node.coordinateKey: node,
    };
    final artifacts = <Map<String, dynamic>>[];
    for (final node in unique.values) {
      if (node.type != 'jar' || node.scope.isEmpty) continue;
      final jar = _artifactPath(repositoryRoot, node, extension: 'jar');
      if (!await File(jar).exists()) {
        throw FirstBatchAcceptanceException(
          '依赖树中的 JAR 不在隔离仓库：${node.coordinate}',
        );
      }
      final pom = _artifactPath(repositoryRoot, node, extension: 'pom');
      final pomUrl = _centralPomUrl(node);
      final licenses = await _readLicenses(pom, node, repositoryRoot);
      if (licenses.licenses.isEmpty || licenses.sourceUrl == null) {
        throw FirstBatchAcceptanceException(
          '依赖没有可追溯的 POM 许可证声明：${node.coordinate}',
        );
      }
      artifacts.add({
        'coordinate': node.coordinate,
        'type': node.type,
        'scope': node.scope,
        'sha256': sha256.convert(await File(jar).readAsBytes()).toString(),
        'repository': 'https://repo.maven.apache.org/maven2/',
        'pomSource': pomUrl,
        'licenseSource': licenses.sourceUrl,
        'declaredLicenses': licenses.licenses,
      });
    }
    artifacts.sort(
      (left, right) => (left['coordinate'] as String)
          .compareTo(right['coordinate'] as String),
    );
    await _verifyDirectLock(root, artifacts);
    final output = {
      'schema': 'zero.prototype.dependency-resolution',
      'schemaVersion': '1.0.0',
      'status': 'verified',
      'repository': 'https://repo.maven.apache.org/maven2/',
      'resolvedAtUtc': DateTime.now().toUtc().toIso8601String(),
      'artifacts': artifacts,
    };
    final reportPath = path.join(
      root,
      'verification',
      'dependency-resolution.acceptance.json',
    );
    await File(reportPath).writeAsString(
      const JsonEncoder.withIndent('  ').convert(output),
      flush: true,
    );
  }

  Future<void> _verifyDirectLock(
    String root,
    List<Map<String, dynamic>> artifacts,
  ) async {
    final lock = jsonDecode(
      await File(path.join(root, 'verification', 'dependency-lock.json'))
          .readAsString(),
    ) as Map<String, dynamic>;
    final resolved = {
      for (final artifact in artifacts)
        artifact['coordinate'] as String: artifact,
    };
    final direct =
        (lock['direct'] as List<dynamic>).cast<Map<String, dynamic>>();
    for (final expected in direct) {
      final actual = resolved[expected['coordinate']];
      if (actual == null || actual['sha256'] != expected['sha256']) {
        throw FirstBatchAcceptanceException(
          '直接制品摘要与 lock 不一致：${expected['coordinate']} '
          '(expected=${expected['sha256']}, actual=${actual?['sha256']})',
        );
      }
    }
  }

  void _collectNodes(Object? value, List<_ResolvedNode> output) {
    if (value is List) {
      for (final item in value) {
        _collectNodes(item, output);
      }
      return;
    }
    if (value is! Map) return;
    final node = _ResolvedNode.tryParse(Map<String, dynamic>.from(value));
    if (node != null) output.add(node);
    for (final child in value.values) {
      if (child is Map || child is List) _collectNodes(child, output);
    }
  }

  String _artifactPath(
    String repositoryRoot,
    _ResolvedNode node, {
    required String extension,
  }) {
    final groupPath = node.groupId.replaceAll('.', path.separator);
    final classifier = node.classifier == null ? '' : '-${node.classifier}';
    return path.join(
      repositoryRoot,
      groupPath,
      node.artifactId,
      node.version,
      '${node.artifactId}-${node.version}$classifier.$extension',
    );
  }

  String _centralPomUrl(_ResolvedNode node) {
    final groupPath = node.groupId.replaceAll('.', '/');
    return 'https://repo.maven.apache.org/maven2/$groupPath/'
        '${node.artifactId}/${node.version}/'
        '${node.artifactId}-${node.version}.pom';
  }

  Future<_LicenseDeclaration> _readLicenses(
    String pomPath,
    _ResolvedNode node,
    String repositoryRoot, {
    Set<String>? visited,
  }) async {
    final seen = visited ?? <String>{};
    final normalizedPom = path.normalize(path.absolute(pomPath));
    if (!seen.add(normalizedPom)) return const _LicenseDeclaration.empty();
    final file = File(pomPath);
    if (!await file.exists()) return const _LicenseDeclaration.empty();
    final pom = await file.readAsString();
    final section =
        RegExp(r'<licenses>([\s\S]*?)</licenses>').firstMatch(pom)?.group(1);
    if (section != null) {
      final licenses = _parseLicenses(section);
      if (licenses.isNotEmpty) {
        return _LicenseDeclaration(
          licenses,
          _centralPomUrl(node),
        );
      }
    }

    final parentSection =
        RegExp(r'<parent>([\s\S]*?)</parent>').firstMatch(pom)?.group(1);
    if (parentSection == null) return const _LicenseDeclaration.empty();
    final parentGroup = _xmlValue(parentSection, 'groupId');
    final parentArtifact = _xmlValue(parentSection, 'artifactId');
    final parentVersion = _xmlValue(parentSection, 'version');
    if (parentArtifact.isEmpty || parentVersion.isEmpty) {
      return const _LicenseDeclaration.empty();
    }
    final parent = _ResolvedNode(
      groupId: parentGroup.isEmpty ? node.groupId : parentGroup,
      artifactId: parentArtifact,
      version: parentVersion,
      type: 'pom',
      scope: '',
      classifier: null,
    );
    return _readLicenses(
      _artifactPath(repositoryRoot, parent, extension: 'pom'),
      parent,
      repositoryRoot,
      visited: seen,
    );
  }

  List<Map<String, String>> _parseLicenses(String section) =>
      RegExp(r'<license>([\s\S]*?)</license>')
          .allMatches(section)
          .map((match) {
            final content = match.group(1) ?? '';
            return {
              'name': _xmlValue(content, 'name'),
              'url': _xmlValue(content, 'url'),
            };
          })
          .where((license) =>
              license['name']!.isNotEmpty || license['url']!.isNotEmpty)
          .toList(growable: false);

  String _xmlValue(String source, String tag) {
    final value = RegExp('<$tag>(.*?)</$tag>', dotAll: true)
        .firstMatch(source)
        ?.group(1)
        ?.trim();
    if (value == null) return '';
    return value
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&apos;', "'");
  }
}

class _LicenseDeclaration {
  final List<Map<String, String>> licenses;
  final String? sourceUrl;

  const _LicenseDeclaration(this.licenses, this.sourceUrl);

  const _LicenseDeclaration.empty()
      : licenses = const [],
        sourceUrl = null;
}

class _ResolvedNode {
  final String groupId;
  final String artifactId;
  final String version;
  final String type;
  final String scope;
  final String? classifier;

  const _ResolvedNode({
    required this.groupId,
    required this.artifactId,
    required this.version,
    required this.type,
    required this.scope,
    required this.classifier,
  });

  String get coordinate =>
      '$groupId:$artifactId:$version${classifier == null ? '' : ':$classifier'}';

  String get coordinateKey => '$coordinate:$scope:$type';

  static _ResolvedNode? tryParse(Map<String, dynamic> json) {
    final groupId = json['groupId'];
    final artifactId = json['artifactId'];
    final version = json['version'];
    if (groupId is! String || artifactId is! String || version is! String) {
      return null;
    }
    return _ResolvedNode(
      groupId: groupId,
      artifactId: artifactId,
      version: version,
      type: json['type'] as String? ?? 'jar',
      scope: json['scope'] as String? ?? 'compile',
      classifier: (json['classifier'] as String?)?.isEmpty ?? true
          ? null
          : json['classifier'] as String?,
    );
  }
}
