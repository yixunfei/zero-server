import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/src/service_runtime_ranking_java.dart';
import 'package:prototype_infrastructure/src/service_runtime_support_java.dart';
import 'package:xml/xml.dart';

/// 显式Java验收，不属于纯Dart单元测试；不猜测父checkout、不静默跳过前置。
/// 用法：dart run tool/verify_ranking_adapter.dart <repo-root> <evidence-dir>
/// 前置：JDK21和Gson 2.13.2本地缓存，可用ZERO_RANKING_ADAPTER_GSON_JAR明确指定。
/// 每次在证据目录创建唯一子目录，保留复制源码SHA、编译和实际运行结果；不使用模块target。
Future<void> main(List<String> args) async {
  if (args.length != 2 || args.any((value) => value.trim().isEmpty)) {
    stderr.writeln(
        '用法：dart run tool/verify_ranking_adapter.dart <repo-root> <evidence-dir>');
    exitCode = 2;
    return;
  }
  try {
    await _verify(Directory(args[0]).absolute, Directory(args[1]).absolute);
  } on Object catch (error) {
    stderr.writeln('Ranking adapter verification failed: $error');
    exitCode = 1;
  }
}

Future<void> _verify(Directory repository, Directory evidence) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  if (!Directory(path.join(repository.path, 'zero-ranking/src/main/java'))
      .existsSync()) {
    throw ArgumentError(
        'Explicit repository must contain zero-ranking source.');
  }
  final gson = _gson();
  await evidence.create(recursive: true);
  final fixture = await evidence.createTemp('ranking-adapter-');
  final sources = <String>[];
  final summaries = <Map<String, Object>>[];
  Future<void> source(String relative, List<int> bytes,
      {String? original}) async {
    final destination = File(path.join(fixture.path, 'src', relative));
    await destination.parent.create(recursive: true);
    await destination.writeAsBytes(bytes);
    sources.add(destination.path);
    summaries.add({
      'path': relative,
      if (original != null) 'original': original,
      'bytes': bytes.length,
      'sha256': sha256.convert(bytes).toString(),
    });
  }

  for (final module in ['zero-ranking', 'zero-core']) {
    final folder = Directory(path.join(
        repository.path,
        module,
        'src/main/java/group/zn/zero',
        module == 'zero-ranking' ? 'ranking' : 'core/error'));
    final entries = await folder
        .list(recursive: true)
        .where((entry) => entry is File && entry.path.endsWith('.java'))
        .cast<File>()
        .toList();
    entries.sort((left, right) => left.path.compareTo(right.path));
    for (final original in entries) {
      final relative = path.relative(original.path,
          from: path.join(repository.path, module, 'src/main/java'));
      await source(relative, await original.readAsBytes(),
          original: path.relative(original.path, from: repository.path));
    }
  }
  final lane = File(path.join(repository.path,
      'zero-actor/src/main/java/group/zn/zero/actor/LaneKey.java'));
  await source('group/zn/zero/actor/LaneKey.java', await lane.readAsBytes(),
      original: path.relative(lane.path, from: repository.path));
  for (final generated in {
    'RankingOperations.java': serviceRankingOperationsJava,
    'ServiceJson.java': serviceJsonJava,
    'RankingAdapterFixture.java': _fixtureJava,
  }.entries) {
    await source('group/zn/zero/prototype/${generated.key}',
        utf8.encode(generated.value));
  }
  await File(path.join(fixture.path, 'sources.json'))
      .writeAsString(const JsonEncoder.withIndent('  ').convert({
    'repository': repository.path,
    'inputs': summaries,
    'gson': {
      'path': gson.path,
      'sha256': sha256.convert(await gson.readAsBytes()).toString(),
    },
    'boundary':
        'Copied current source compiled in an isolated directory; no module target/classes reused.',
  }));
  final classes = await Directory(path.join(fixture.path, 'classes')).create();
  await _run(
      fixture, 'javac-version', _javaTool('javac'), ['-version'], deadline);
  await _run(
      fixture,
      'compile',
      _javaTool('javac'),
      [
        '--release',
        '21',
        '-encoding',
        'UTF-8',
        '-cp',
        gson.path,
        '-d',
        classes.path,
        ...sources,
      ],
      deadline);
  final output = await _run(
      fixture,
      'execute',
      _javaTool('java'),
      [
        '-ea',
        '-cp',
        '${classes.path}${Platform.isWindows ? ';' : ':'}${gson.path}',
        'group.zn.zero.prototype.RankingAdapterFixture',
      ],
      deadline);
  if (!output.contains('RANKING_ADAPTER_OK')) {
    throw StateError('Java fixture did not report success.');
  }
  if (DateTime.now().isAfter(deadline)) {
    throw TimeoutException(
        'Ranking verification exceeded its 30-second budget.');
  }
  print('Ranking adapter actual Java evidence: ${fixture.path}');
}

File _gson() {
  final explicit = Platform.environment['ZERO_RANKING_ADAPTER_GSON_JAR'];
  if (explicit != null) {
    final file = File(explicit);
    if (!file.existsSync())
      throw StateError('Explicit Gson prerequisite does not exist.');
    return file.absolute;
  }
  final user =
      Platform.environment['USERPROFILE'] ?? Platform.environment['HOME'];
  final repositories = <String>[
    if (Platform.environment['MAVEN_REPO_LOCAL'] case final local?) local,
  ];
  for (final settings in <String>[
    if (user != null) path.join(user, '.m2/settings.xml'),
    for (final variable in ['MAVEN_HOME', 'M2_HOME'])
      if (Platform.environment[variable] case final home?)
        path.join(home, 'conf/settings.xml'),
  ]) {
    final file = File(settings);
    if (!file.existsSync()) continue;
    final document = XmlDocument.parse(file.readAsStringSync());
    for (final element in document.findAllElements('localRepository')) {
      repositories.add(
          element.innerText.trim().replaceAll(r'${user.home}', user ?? ''));
    }
  }
  if (user != null) repositories.add(path.join(user, '.m2/repository'));
  for (final repository in repositories) {
    final file = File(path.join(
        repository, 'com/google/code/gson/gson/2.13.2/gson-2.13.2.jar'));
    if (file.existsSync()) return file.absolute;
  }
  throw StateError(
      'Locked Gson 2.13.2 cache required; restore dependencies or set ZERO_RANKING_ADAPTER_GSON_JAR.');
}

String _javaTool(String name) {
  final home = Platform.environment['JAVA_HOME'];
  return home == null
      ? name
      : path.join(home, 'bin', '$name${Platform.isWindows ? '.exe' : ''}');
}

Future<String> _run(Directory fixture, String label, String executable,
    List<String> arguments, DateTime deadline) async {
  final remaining = deadline.difference(DateTime.now());
  if (remaining <= Duration.zero)
    throw TimeoutException('Ranking verification deadline exceeded');
  final budget = remaining < const Duration(seconds: 20)
      ? remaining
      : const Duration(seconds: 20);
  final started = DateTime.now().toUtc();
  final process = await Process.start(executable, arguments,
      workingDirectory: fixture.path);
  final stdout = process.stdout.transform(utf8.decoder).join();
  final stderr = process.stderr.transform(utf8.decoder).join();
  final exit = await process.exitCode.timeout(budget, onTimeout: () {
    process.kill();
    throw TimeoutException('Java fixture process deadline exceeded');
  });
  final output = '${await stdout}${await stderr}';
  await File(path.join(fixture.path, '$label.log')).writeAsString(output);
  await File(path.join(fixture.path, '$label.json'))
      .writeAsString(const JsonEncoder.withIndent('  ').convert({
    'executable': executable,
    'arguments': arguments,
    'cwd': fixture.path,
    'startedAt': started.toIso8601String(),
    'completedAt': DateTime.now().toUtc().toIso8601String(),
    'exitCode': exit,
    'precondition':
        'JDK21; locked local Gson; copied actual ranking/core/LaneKey sources and generated adapter/ServiceJson; no Maven, network, shared target or service.',
  }));
  if (exit != 0) throw StateError('$label failed with exit $exit: $output');
  return output;
}

const _fixtureJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonNull;
import com.google.gson.JsonObject;
import com.google.gson.JsonPrimitive;
import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ranking.*;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.Set;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/** 实际内存owner与生成JSON协议的独立运行检查，不提供假的排行实现。 */
public final class RankingAdapterFixture {
    private static final long SEASON = 9007199254740993L;
    private static final long ORIGINAL = 9007199254740995L;
    private static int checks;

    public static void main(String[] args) throws Exception {
        var events = new AtomicInteger(); var metrics = new AtomicInteger();
        var owner = new LocalRankingService(new RankingLimits(2, 10, 20, 10, 20, 3, 128),
                event -> events.incrementAndGet(), (operation, result) -> metrics.incrementAndGet());
        owner.transitionSeason("daily", "s1", SeasonState.OPEN, SEASON, "open");
        var original = owner.submitScore("daily", "s1", "alice", -9007199254740993L, Long.MIN_VALUE,
                ScoreMergeMode.SET, ORIGINAL, "original");
        owner.submitScore("daily", "s1", "alice", Long.MAX_VALUE, Long.MAX_VALUE, ScoreMergeMode.SET,
                Long.MAX_VALUE, "latest");
        owner.submitScore("daily", "s1", "bob", Long.MIN_VALUE, 0, ScoreMergeMode.SET, 1, "bob-score");
        var calls = new AtomicInteger(); var aclCalls = new AtomicInteger();
        RankingService readOnly = (RankingService) Proxy.newProxyInstance(RankingService.class.getClassLoader(),
                new Class<?>[]{RankingService.class}, (proxy, method, input) -> {
                    check(Set.of("epoch", "queryTop", "queryPlayerRank", "querySubmission").contains(method.getName()),
                            "adapter attempted a write or lifecycle operation");
                    calls.incrementAndGet();
                    try { return method.invoke(owner, input); }
                    catch (InvocationTargetException failure) { throw failure.getCause(); }
                });
        var adapter = new RankingOperations(readOnly, 3, (subject, ranking, season) -> {
            check(!Thread.holdsLock(owner), "ACL called under owner lock");
            aclCalls.incrementAndGet();
            return ranking.equals("daily") && season.equals("s1") && !subject.equals("denied");
        });
        var top = result(adapter.execute("alice", top("3")));
        equal(owner.epoch(), top.get("epoch").getAsString(), "top epoch");
        equal(2, top.getAsJsonArray("entries").size(), "real top entries");
        string(top.getAsJsonArray("entries").get(0).getAsJsonObject(), "score", Long.toString(Long.MAX_VALUE));
        string(top.getAsJsonArray("entries").get(1).getAsJsonObject(), "score", Long.toString(Long.MIN_VALUE));
        var self = result(adapter.execute("alice", self())).getAsJsonObject("self");
        string(self, "rank", "1"); string(self, "score", Long.toString(Long.MAX_VALUE));
        check(result(adapter.execute("nobody", self())).get("self").isJsonNull(), "missing self must be explicit null");
        var receipt = result(adapter.execute("alice", receipt(owner.epoch(), "original", ORIGINAL)));
        equal("COMMITTED", receipt.get("status").getAsString(), "original committed status");
        string(receipt, "seasonSequence", Long.toString(SEASON)); string(receipt, "sequence", Long.toString(ORIGINAL));
        var entry = receipt.getAsJsonObject("entry");
        string(entry, "score", Long.toString(original.score())); string(entry, "tieBreakValue", Long.toString(Long.MIN_VALUE));
        string(entry, "updatedAt", Long.toString(original.updatedAt())); string(entry, "version", Long.toString(original.version()));
        equal(owner.epoch(), receipt.get("epoch").getAsString(), "original epoch retained");
        unknown(adapter.execute("bob", receipt(owner.epoch(), "original", ORIGINAL)), "NOT_RECORDED");
        unknown(adapter.execute("alice", receipt(owner.epoch(), "missing", 2)), "NOT_RECORDED");
        var conflict = receipt(owner.epoch(), "original", ORIGINAL + 1);
        error(adapter.execute("alice", conflict), "RANKING_IDEMPOTENCY_CONFLICT");

        var before = owner.queryTop("daily", "s1", 3);
        int eventsBefore = events.get(), metricsBefore = metrics.get();
        invalidInputs(adapter, aclCalls, owner.epoch());
        int callsBefore = calls.get();
        for (var request : new JsonObject[]{top("1"), self(), receipt(owner.epoch(), "original", ORIGINAL)}) {
            error(adapter.execute("denied", request), "FORBIDDEN");
            var failedAcl = new RankingOperations(readOnly, 3, (subject, ranking, season) -> {
                throw RankingErrorCode.RANKING_SCORE_REJECTED.failure("secret-acl-payload");
            });
            var response = failedAcl.execute("alice", request);
            error(response, "AUTHORIZATION_FAILED"); check(!response.toString().contains("secret"), "ACL payload leaked");
        }
        equal(callsBefore, calls.get(), "denied ACL must not call ranking");
        var queryLimit = new RankingOperations(readOnly, 2, (subject, ranking, season) -> true);
        error(queryLimit.execute("alice", top("3")), "INVALID_REQUEST");
        var ownerLimit = new RankingOperations(readOnly, 4, (subject, ranking, season) -> true);
        error(ownerLimit.execute("alice", top("4")), "RANKING_QUERY_LIMIT_EXCEEDED");
        var unsafe = new RankingOperations(failing(new ZeroException(SystemErrorCode.SYSTEM_ERROR, "secret-service")), 3,
                (subject, ranking, season) -> true);
        error(unsafe.execute("alice", self()), "RANKING_OPERATION_FAILED");
        error(new RankingOperations(failing(new IllegalStateException("secret-service")), 3,
                (subject, ranking, season) -> true).execute("alice", self()), "RANKING_OPERATION_FAILED");
        try (var executor = Executors.newFixedThreadPool(4)) {
            var futures = new ArrayList<java.util.concurrent.Future<JsonObject>>();
            for (int index = 0; index < 24; index++) futures.add(executor.submit(() -> adapter.execute("alice", self())));
            for (var future : futures) string(result(future.get(2, TimeUnit.SECONDS)).getAsJsonObject("self"), "rank", "1");
        }
        equal(before, owner.queryTop("daily", "s1", 3), "reads must preserve ranking entries");
        equal(eventsBefore, events.get(), "reads must not emit events"); equal(metricsBefore, metrics.get(), "reads must not emit write metrics");
        equal(SeasonState.OPEN, owner.seasonState("daily", "s1", SEASON), "read must preserve season");
        equal(original, owner.querySubmission(new RankingSubmissionQuery(owner.epoch(), "daily", "s1", SEASON,
                "alice", ORIGINAL, "original")).entry(), "reads must preserve original receipt");
        check(!AutoCloseable.class.isAssignableFrom(RankingOperations.class), "borrowed owner must not gain close responsibility");
        owner.acknowledgeRequestsThrough("daily", "s1", ORIGINAL);
        unknown(adapter.execute("alice", receipt(owner.epoch(), "original", ORIGINAL)), "RETIRED");
        var restarted = new LocalRankingService();
        var afterRestart = result(new RankingOperations(restarted, 3, (subject, ranking, season) -> true)
                .execute("alice", receipt(owner.epoch(), "original", ORIGINAL)));
        equal("UNKNOWN_EPOCH", afterRestart.get("status").getAsString(), "restart must not invent NOT_RECORDED");
        equal(owner.epoch(), afterRestart.get("epoch").getAsString(), "query epoch retained after restart");
        equal(restarted.epoch(), afterRestart.get("currentEpoch").getAsString(), "current owner explicit");
        check(afterRestart.get("entry").isJsonNull(), "unknown result cannot carry entry");
        owner.transitionSeason("daily", "s1", SeasonState.CANCELLED, SEASON, "cancel"); owner.retireSeasonsThrough(SEASON);
        unknown(adapter.execute("alice", receipt(owner.epoch(), "latest", Long.MAX_VALUE)), "RETIRED");
        equal(0, owner.queryTop("daily", "s1", 3).size(), "receipt query must not recreate retired season");
        System.out.println("RANKING_ADAPTER_OK checks=" + checks + " actualOwner=LocalRankingService protocol=read-only");
    }

    private static void invalidInputs(RankingOperations adapter, AtomicInteger aclCalls, String epoch) {
        int before = aclCalls.get();
        for (var request : new JsonObject[]{top("1"), self(), receipt(epoch, "original", ORIGINAL)}) {
            for (String name : new String[]{"uid", "subject", "score", "transition", "provider"}) {
                var extra = request.deepCopy(); extra.addProperty(name, "injected"); error(adapter.execute("alice", extra), "INVALID_REQUEST");
            }
            for (String name : request.keySet()) {
                var missing = request.deepCopy(); missing.remove(name); error(adapter.execute("alice", missing), "INVALID_REQUEST");
            }
        }
        for (String number : new String[]{"", "0", "01", "+1", "-1", "1.0", "1e0", " 1", "１", "9223372036854775808"}) {
            error(adapter.execute("alice", top(number)), "INVALID_REQUEST");
            for (String field : new String[]{"sequence", "seasonSequence"}) {
                var malformed = receipt(epoch, "original", ORIGINAL); malformed.addProperty(field, number);
                error(adapter.execute("alice", malformed), "INVALID_REQUEST");
            }
        }
        for (var bad : new com.google.gson.JsonElement[]{new JsonPrimitive(1), new JsonPrimitive(true), JsonNull.INSTANCE, new JsonObject()}) {
            var malformed = top("1"); malformed.add("limit", bad); error(adapter.execute("alice", malformed), "INVALID_REQUEST");
        }
        var write = self(); write.addProperty("operation", "submitScore"); error(adapter.execute("alice", write), "OPERATION_NOT_SELECTED");
        error(adapter.execute(null, self()), "INVALID_REQUEST"); error(adapter.execute(" ", self()), "INVALID_REQUEST");
        error(adapter.execute("alice", null), "INVALID_REQUEST"); equal(before, aclCalls.get(), "malformed input must not call ACL");
    }
    private static RankingService failing(RuntimeException failure) {
        return (RankingService) Proxy.newProxyInstance(RankingService.class.getClassLoader(), new Class<?>[]{RankingService.class},
                (proxy, method, input) -> { throw failure; });
    }
    private static JsonObject top(String limit) { var value = request("rankingTop"); value.addProperty("limit", limit); return value; }
    private static JsonObject self() { return request("rankingSelf"); }
    private static JsonObject receipt(String epoch, String operation, long sequence) {
        var value = request("rankingReceipt"); value.addProperty("epoch", epoch); value.addProperty("operationId", operation);
        value.addProperty("seasonSequence", Long.toString(SEASON)); value.addProperty("sequence", Long.toString(sequence)); return value;
    }
    private static JsonObject request(String operation) {
        var value = new JsonObject(); value.addProperty("operation", operation); value.addProperty("rankingId", "daily"); value.addProperty("seasonId", "s1"); return value;
    }
    private static JsonObject result(JsonObject response) { check(response.get("ok").getAsBoolean(), "expected success: " + response); return response.getAsJsonObject("result"); }
    private static void unknown(JsonObject response, String state) {
        var value = result(response); equal(state, value.get("status").getAsString(), "receipt state"); check(value.get("entry").isJsonNull(), "noncommitted entry must be null");
    }
    private static void error(JsonObject response, String code) {
        check(!response.get("ok").getAsBoolean(), "expected failure"); equal(code, response.get("errorCode").getAsString(), "safe error");
        equal(Set.of("ok", "errorCode"), response.keySet(), "errors must not echo payload");
    }
    private static void string(JsonObject value, String key, String expected) {
        check(value.get(key).isJsonPrimitive() && value.get(key).getAsJsonPrimitive().isString(), "long must be string: " + key);
        equal(expected, value.get(key).getAsString(), key);
    }
    private static void equal(Object expected, Object actual, String label) { check(java.util.Objects.equals(expected, actual), label + " expected=" + expected + " actual=" + actual); }
    private static synchronized void check(boolean condition, String label) { checks++; if (!condition) throw new AssertionError(label); }
}
''';
