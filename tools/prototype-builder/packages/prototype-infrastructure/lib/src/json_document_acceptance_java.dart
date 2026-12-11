import 'dart:convert';

/// 独立内存JSON契约客户端；保留原JsonDocumentExample演示，不接触外部provider。
String jsonDocumentAcceptanceJava(List<String> domains) => _render(domains,
    service: 'JsonDocumentService',
    className: 'JsonDocumentAcceptance',
    documentation: '真实调用生成服务的可复用契约客户端；不构建、不创建凭据或网络。',
    usage: '无参数执行全部域；verify-empty domain id验证新JVM中内存数据确实丢失。',
    verify: _memoryVerify,
    mainService: '    var service = new JsonDocumentService();\n'
        '    for (String domain : DOMAINS) exercise(service, domain);',
    newInstance: '    // 新实例与新JVM都不能读取上一实例内存；留下显式新JVM核查键，不伪装持久化。\n'
        '    expectError(new JsonDocumentService(), read(domain, id), "ZERO-DOCUMENT-NOT-FOUND");',
    printRestart:
        'System.out.println("RESTART_PROBE domain=" + domain + " id=" + restart);',
    success: 'JSON_DOCUMENT_ACCEPTANCE_PASSED');

/// 同一CRUD断言核心，仅改变真实service的创建/关闭及持久重启期待。
String persistentJsonDocumentAcceptanceJava(
    List<String> domains, String service) {
  if (!const {
    'PostgresqlJsonDocumentService',
    'MongoJsonDocumentService',
    'RedisJsonDocumentService'
  }.contains(service)) {
    throw ArgumentError('unsupported acceptance service');
  }
  return _render(domains,
      service: service,
      className: 'DataDocumentAcceptance',
      documentation: '真实provider契约客户端；service拥有资源并关闭，不创建凭据或隐式重试。',
      usage: '无参数执行全部域；verify domain live-id tombstone-id在新JVM确认持久结果。',
      verify: _persistentVerify.replaceAll('@SERVICE@', service),
      mainService: '    try (var service = new $service()) {\n'
          '      for (String domain : DOMAINS) exercise(service, domain);\n    }',
      newInstance: '    // 独立service实例读取已提交墓碑；每个实例拥有并释放自己的client/pool。\n'
          '    try (var restarted = new $service()) {\n'
          '      var retained = ok(restarted, read(domain, id)).getAsJsonObject("result");\n'
          '      require(retained.get("deleted").getAsBoolean() && "3".equals(retained.get("version").getAsString()), "new instance persistence");\n    }',
      printRestart:
          'System.out.println("PERSISTENT_DOCUMENT_RESTART_PROBE domain=" + domain + " live=" + restart + " tombstone=" + id);',
      success: 'PERSISTENT_DOCUMENT_ACCEPTANCE_PASSED');
}

String _render(List<String> domains,
        {required String service,
        required String className,
        required String documentation,
        required String usage,
        required String verify,
        required String mainService,
        required String newInstance,
        required String printRestart,
        required String success}) =>
    _client
        .replaceAll('@DOMAINS@', domains.map(jsonEncode).join(', '))
        .replaceAll('@SERVICE@', service)
        .replaceAll('@CLASS@', className)
        .replaceAll('@DOCUMENTATION@', documentation)
        .replaceAll('@USAGE@', usage)
        .replaceAll('@VERIFY@', verify)
        .replaceAll('@MAIN_SERVICE@', mainService)
        .replaceAll('@NEW_INSTANCE@', newInstance)
        .replaceAll('@PRINT_RESTART@', printRestart)
        .replaceAll('@SUCCESS@', success);

const _memoryVerify =
    r'''    if (args.length == 3 && "verify-empty".equals(args[0]) && Arrays.asList(DOMAINS).contains(args[1])) {
      expectError(new JsonDocumentService(), read(args[1], args[2]), "ZERO-DOCUMENT-NOT-FOUND");
      System.out.println("JSON_DOCUMENT_RESTART_EMPTY"); return;
    }
    if (args.length != 0) throw new IllegalArgumentException("no arguments or verify-empty domain id");''';

const _persistentVerify =
    r'''    if (args.length == 4 && "verify".equals(args[0]) && Arrays.asList(DOMAINS).contains(args[1])
        && args[2].matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}") && args[3].matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}")) {
      try (var service = new @SERVICE@()) {
        var live = ok(service, read(args[1], args[2])).getAsJsonObject("result");
        require(!live.get("deleted").getAsBoolean() && "1".equals(live.get("version").getAsString())
            && live.getAsJsonObject("document").get("score").getAsInt() == 5, "restart live document");
        var removed = ok(service, read(args[1], args[3])).getAsJsonObject("result");
        require(removed.get("deleted").getAsBoolean() && "3".equals(removed.get("version").getAsString()), "restart tombstone");
        var replay = command(args[1], "delete", args[3]); replay.addProperty("expectedVersion", "2"); replay.addProperty("operationId", "delete");
        require(removed.equals(ok(service, replay).getAsJsonObject("result")), "restart last operation replay");
        expectError(service, write(args[1], "create", args[3], "0", "reuse", 9), "ZERO-DOCUMENT-VERSION-CONFLICT");
      }
      System.out.println("PERSISTENT_DOCUMENT_RESTART_PASSED"); return;
    }
    if (args.length != 0) throw new IllegalArgumentException("no arguments or verify domain live-id tombstone-id");''';

String persistentDataAcceptanceReadme(String service) =>
    _persistentReadme.replaceAll(
        '@BUDGET@',
        switch (service) {
          'PostgresqlJsonDocumentService' =>
            '该service拥有一个最多8连接、minIdle=0的池；借用及driver连接/读取/statement阶段上界3秒，URI已有更短正期限保留。',
          'MongoJsonDocumentService' =>
            '该service拥有一个Mongo client；每服务端业务池最多8连接、min=0、maxConnecting=2，driver监控连接另计；操作总期限3秒，禁止driver自动读写重试。',
          'RedisJsonDocumentService' =>
            '该service拥有一个最多8连接、minIdle=0的池；借用和原生连接/读取上界3秒，不启用后台idle检查/JMX。',
          _ => throw ArgumentError('unsupported acceptance service'),
        });

const _persistentReadme = '''
## 可复用全域契约客户端

保留原Example演示；正式全域契约入口：
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.DataDocumentAcceptance`。
它对全部所选域验证CRUD/CAS、最后操作回放、意图冲突、墓碑及严格非法输入，
并使用另一个service实例验证已提交结果；所有client/pool由service拥有和关闭。
读取打印的PERSISTENT_DOCUMENT_RESTART_PROBE，在新JVM执行：
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.DataDocumentAcceptance verify <domain> <live-id> <tombstone-id>`。
应输出PERSISTENT_DOCUMENT_RESTART_PASSED，确认活文档、墓碑及最后收据保持。

@BUDGET@
这些是本机引导预算，不是多次操作的事务总期限或生产容量承诺。
未知参数在配置读取和资源创建前拒绝，未知写结果不证明未提交，不自动重发。
每次使用随机唯一文档ID；验收保留数据，不删除旧文档/表/集合，不重置账户。
''';

const _client = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import java.util.Arrays;
import java.util.UUID;

/** @DOCUMENTATION@ @author zn */
public final class @CLASS@ {
  private static final String[] DOMAINS = {@DOMAINS@};
  private @CLASS@() { }
  /** @USAGE@ */
  public static void main(String[] args) {
@VERIFY@
@MAIN_SERVICE@
    System.out.println("@SUCCESS@ domains=" + DOMAINS.length);
  }

  private static void exercise(@SERVICE@ service, String domain) {
    String id = "acceptance-" + UUID.randomUUID();
    var create = write(domain, "create", id, "0", "create", 1);
    var first = ok(service, create);
    require("1".equals(first.getAsJsonObject("result").get("version").getAsString()), "create version");
    require(first.equals(ok(service, create)), "last operation replay");
    var changedIntent = create.deepCopy(); changedIntent.getAsJsonObject("document").addProperty("score", 9);
    expectError(service, changedIntent, "ZERO-DOCUMENT-IDEMPOTENCY-CONFLICT");
    var found = ok(service, read(domain, id)).getAsJsonObject("result");
    require(found.getAsJsonObject("document").get("score").getAsInt() == 1, "create/read value");
    expectError(service, write(domain, "update", id, "9", "stale", 3), "ZERO-DOCUMENT-VERSION-CONFLICT");
    var update = write(domain, "update", id, "1", "update", 2);
    var updated = ok(service, update);
    require("2".equals(updated.getAsJsonObject("result").get("version").getAsString()), "update version");
    require(updated.equals(ok(service, update)), "update replay");
    var delete = command(domain, "delete", id); delete.addProperty("expectedVersion", "2");
    delete.addProperty("operationId", "delete");
    var removed = ok(service, delete); require(removed.equals(ok(service, delete)), "delete replay");
    var tombstone = ok(service, read(domain, id)).getAsJsonObject("result");
    require(tombstone.get("deleted").getAsBoolean() && "3".equals(tombstone.get("version").getAsString()), "tombstone/version");
    expectError(service, write(domain, "create", id, "0", "reuse", 4), "ZERO-DOCUMENT-VERSION-CONFLICT");
    expectRawError(service.execute("{}"), "ZERO-DOCUMENT-INVALID-REQUEST");
    expectRawError(service.execute("{\"operation\":\"read\",\"operation\":\"create\"}"), "ZERO-DOCUMENT-INVALID-REQUEST");
    var invalid = read(domain, id); invalid.addProperty("unexpected", true);
    expectError(service, invalid, "ZERO-DOCUMENT-INVALID-REQUEST");
@NEW_INSTANCE@
    String restart = "restart-" + UUID.randomUUID();
    ok(service, write(domain, "create", restart, "0", "restart", 5));
    @PRINT_RESTART@
  }
  private static JsonObject command(String domain, String operation, String id) {
    var value = new JsonObject(); value.addProperty("operation", operation);
    value.addProperty("domain", domain); value.addProperty("id", id); return value;
  }
  private static JsonObject read(String domain, String id) { return command(domain, "read", id); }
  private static JsonObject write(String domain, String operation, String id, String version, String operationId, int score) {
    var value = command(domain, operation, id); value.addProperty("expectedVersion", version);
    value.addProperty("operationId", operationId); var data = new JsonObject(); data.addProperty("score", score);
    data.addProperty("text", "你好😀"); value.add("document", data); return value;
  }
  private static JsonObject ok(@SERVICE@ service, JsonObject request) {
    var result = JsonParser.parseString(service.execute(request.toString())).getAsJsonObject();
    require(result.get("ok").getAsBoolean(), "expected successful API result"); return result;
  }
  private static void expectError(@SERVICE@ service, JsonObject request, String code) {
    expectRawError(service.execute(request.toString()), code);
  }
  private static void expectRawError(String text, String code) {
    var result = JsonParser.parseString(text).getAsJsonObject();
    require(!result.get("ok").getAsBoolean() && code.equals(result.get("errorCode").getAsString()), "expected error code");
  }
  private static void require(boolean valid, String condition) {
    if (!valid) throw new AssertionError("JSON document contract failed: " + condition);
  }
}
''';
