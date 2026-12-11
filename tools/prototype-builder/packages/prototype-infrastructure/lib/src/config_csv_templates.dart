import 'package:prototype_application/prototype_application.dart';
import 'config_csv_java.dart';
import 'repository_source_snapshot.dart';
import 'generated_project_quality.dart';

/// 固定插件与外部依赖；不引用仓库父 POM 或 SNAPSHOT 制品。
String configCsvPom(RepositorySourceSnapshot snapshot,
    {String artifactId = 'config-csv', bool includeQuality = false}) {
  final roots = snapshot.modules
      .map((m) => '<source>vendor/${m.id}/src/main/java</source>')
      .join();
  final deps = snapshot.externalDependencies
      .map((d) =>
          '<dependency><groupId>${d.group}</groupId><artifactId>${d.artifact}</artifactId><version>${d.version}</version></dependency>')
      .join();
  return '''<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion><groupId>group.zn.zero.prototype</groupId><artifactId>$artifactId</artifactId><version>0.1.0-SNAPSHOT</version>
  <properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies>$deps<dependency><groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>5.11.4</version><scope>test</scope></dependency></dependencies>
  <build><plugins>
    <plugin><groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version><executions><execution><id>vendor</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals><configuration><sources>$roots</sources></configuration></execution></executions></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.0</version></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.2.5</version></plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-dependency-plugin</artifactId><version>3.8.1</version></plugin>
  </plugins></build>
  ${includeQuality ? '<profiles><profile><id>quality</id>$generatedQualityBuild</profile></profiles>' : ''}
</project>
''';
}

/// 统一样例标量；主键和引用使用相同类型的键，任意合法环都可启动。
String configSampleValue(ConfigCsvTable t, ConfigCsvField f) =>
    switch (f.type) {
      ConfigCsvType.int32 || ConfigCsvType.int64 => '1',
      ConfigCsvType.boolean => 'true',
      ConfigCsvType.string =>
        f.name == t.primary || f.target != null ? 'key' : '示例,"配置"\n😀',
    };
String configSampleCsv(ConfigCsvTable t) =>
    '${t.fields.map((f) => f.name).join(',')}\r\n${t.fields.map((f) {
      final v = configSampleValue(t, f);
      return '"${v.replaceAll('"', '""')}"';
    }).join(',')}\r\n';

String _javaValue(ConfigCsvTable t, ConfigCsvField f) => switch (f.type) {
      ConfigCsvType.int32 => '1',
      ConfigCsvType.int64 => '1L',
      ConfigCsvType.boolean => 'true',
      ConfigCsvType.string => configJavaString(configSampleValue(t, f)),
    };

/// 生成后真正验证类型、原子开放、不可变、重启和失败恢复。
String configCsvTest(ConfigCsvSchema s,
    {bool live = false, bool startupProcessTest = true}) {
  return '''package group.zn.zero.prototype.config;
import group.zn.zero.core.error.ZeroException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.charset.StandardCharsets;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
/** 独立生成工程的 schema 与生命周期验收。 @author zn */
class ConfigContractTest {
    /** 每项测试隔离的输入根目录。 */
    @TempDir Path root;
    private void samples() throws Exception {
${s.tables.map((t) => '        Files.copy(Path.of("config", "${t.file}"), root.resolve("${t.file}"));').join('\n')}
    }
${_configLifecycle(s)}
${_configTypedChecks(s)}
${_configFailureChecks(s, standaloneProcess: !live && startupProcessTest)}
${_configPublicationChecks(s)}
${_configReferenceChecks(s)}

}
''';
}

/// 快照开放、文件变化及重启的生命周期验收。
String _configLifecycle(ConfigCsvSchema s) {
  final first = s.tables.first;
  return '''    /** 同一已发布对象不随磁盘变更；新加载器读取新文件。 */
    @Test void typedImmutableAndRestart() throws Exception {
        samples();
        var config = GameConfig.load(root);
${s.tables.map((t) => '        check${t.rowClass}(config);').join('\n')}
${s.tables.map((t) => '        Files.writeString(root.resolve("${t.file}"), ${configJavaString('${t.fields.map((f) => f.name).join(',')}\n')});').join('\n')}
        var empty = GameConfig.load(root);
${s.tables.map((t) => '        assertEquals(0, empty.${t.name}().rowCount());\n        assertEquals(1, config.${t.name}().rowCount());').join('\n')}
        Files.delete(root.resolve("${first.file}"));
        assertThrows(ZeroException.class, () -> GameConfig.load(root));
    }
''';
}

/// 每表独立方法验证生成类型与不可变索引，避免字段数量扩大单方法。
String _configTypedChecks(ConfigCsvSchema s) =>
    '''${s.tables.map((t) => '''    private void check${t.rowClass}(GameConfig config) throws Exception {
        var table = config.${t.name}();
        assertEquals(1, table.rowCount());
        assertEquals(1L, table.version());
        assertTrue(table.checksum().matches("[0-9a-f]{64}"));
        assertEquals(java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256")
            .digest(Files.readAllBytes(root.resolve("${t.file}")))), table.checksum());
        assertEquals(java.util.List.of(${_javaValue(t, t.key)}), table.values().keySet().stream().toList());
        assertThrows(UnsupportedOperationException.class, () -> table.values().clear());
        assertThrows(UnsupportedOperationException.class, () -> table.orderedValues().clear());
        assertTrue(table.find(${t.key.type == ConfigCsvType.string ? '"absent"' : t.key.type == ConfigCsvType.int64 ? '2L' : '2'}).isEmpty());
        var row = table.find(${_javaValue(t, t.key)}).orElseThrow();
${t.fields.map((f) => '        assertEquals(${_javaValue(t, f)}, row.${f.name}());').join('\n')}
    }''').join('\n')}
''';

/// 损坏恢复与真实进程错误脱敏验收。
String _configFailureChecks(ConfigCsvSchema s,
    {bool standaloneProcess = true}) {
  final first = s.tables.first;
  return '''    /** 解析失败不返回部分集合；修正后能重新加载。 */
    @Test void failureThenRecoveryAndDuplicate() throws Exception {
        samples();
        var path = root.resolve("${first.file}");
        var good = Files.readAllBytes(path);
        Files.write(path, new byte[]{(byte) 0xff});
        assertThrows(ZeroException.class, () -> GameConfig.load(root));
        Files.write(path, good);
        assertNotNull(GameConfig.load(root));
        Files.writeString(path, new String(good, StandardCharsets.UTF_8) + ${configJavaString(configSampleCsv(first).substring(configSampleCsv(first).indexOf('\n') + 1))});
        var duplicate = assertThrows(ZeroException.class, () -> GameConfig.load(root));
        assertEquals("ZERO-CONFIG-DUPLICATE-KEY", duplicate.code());
    }
${!standaloneProcess ? '' : '''    /** 错误输出不含原始 CSV、路径或堆栈；真实进程退出且无遗留执行器。 */
    @Test void safeProcessFailure() throws Exception {
        samples();
        Files.writeString(root.resolve("${first.file}"), "secret-canary-header\\nsecret-canary-value\\n");
        var process = new ProcessBuilder(Path.of(System.getProperty("java.home"), "bin", "java").toString(),
            "-cp", System.getProperty("java.class.path"), ConfigMain.class.getName(), root.toString()).redirectErrorStream(true).start();
        assertTrue(process.waitFor(15, java.util.concurrent.TimeUnit.SECONDS));
        var output = new String(process.getInputStream().readAllBytes(), StandardCharsets.UTF_8);
        assertNotEquals(0, process.exitValue());
        assertTrue(output.matches("CONFIG_ERROR ZERO-CONFIG-[A-Z-]+\\\\R"), output);
        assertFalse(output.contains("secret-canary"));
        assertFalse(output.contains(root.toString()));
        assertFalse(output.contains("CONFIG_OK"));
    }'''}
''';
}

/// 后表失败和并发只读验证；执行器只由测试受管运行时拥有。
String _configPublicationChecks(ConfigCsvSchema s) =>
    '''    /** 后表失败无部分返回，旧集合仍有效，修复后重新加载。 */
    @Test void laterFailureAndConcurrentReads() throws Exception {
        samples();
        var config = GameConfig.load(root);
        var last = root.resolve("${s.tables.last.file}");
        var good = Files.readAllBytes(last);
        Files.writeString(last, "secret-canary-header\\nsecret-canary-value\\n");
        assertThrows(ZeroException.class, () -> GameConfig.load(root));
        Files.write(last, good);
        assertNotNull(GameConfig.load(root));
        try (var runtime = group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors.remoteIo("config-read-test")) {
            var reads = java.util.stream.IntStream.range(0, 64).mapToObj(i ->
                java.util.concurrent.CompletableFuture.runAsync(() -> {
${s.tables.map((t) => '                    assertEquals(1, config.${t.name}().rowCount());\n                    assertTrue(config.${t.name}().find(${_javaValue(t, t.key)}).isPresent());').join('\n')}
                }, runtime.remoteIoExecutor())).toList();
            for (var read : reads) read.join();
        }
        assertTrue(Thread.getAllStackTraces().keySet().stream()
            .noneMatch(t -> t.isAlive() && t.getName().startsWith("config-startup")));
    }
''';

/// 选取一个可悬空引用验证二阶段集合校验。
String _configReferenceChecks(ConfigCsvSchema s) {
  final targetRefs = [
    for (final t in s.tables)
      ...t.fields
          .where((f) =>
              f.target != null && !(f.target == t.id && f.name == t.primary))
          .map((f) => (t, f))
  ].take(1);
  return '''${targetRefs.indexed.map((item) {
    final t = item.$2.$1;
    final f = item.$2.$2;
    // 修改引用为同类型不存在的值，自引用也能测试（非空源表）。
    final cells = t.fields.map((other) => other.name == f.name
        ? (other.type == ConfigCsvType.string ? 'absent' : '2')
        : configSampleValue(t, other));
    final bad =
        '${t.fields.map((f) => f.name).join(',')}\n${cells.map((v) => '"${v.replaceAll('"', '""')}"').join(',')}\n';
    // 主键自身也是引用时，改该键可能仍指向自身；只对非自身 PK 引用执行悬空测试。
    if (f.target == t.id && f.name == t.primary) return '';
    return '''    /** 悬空 ${t.id}.${f.name} 阻止整个集合开放。 */
    @Test void dangling${item.$1}() throws Exception {
        samples();
        Files.writeString(root.resolve("${t.file}"), ${configJavaString(bad)});
        assertThrows(ZeroException.class, () -> GameConfig.load(root));
    }''';
  }).join('\n')}''';
}

/// 操作说明和真实支持边界，schema 示例随当前配置生成。
String configCsvReadme(ConfigCsvSchema s) => '''# CSV 游戏配置启动快照

Java 21 / Maven。源码在 vendor，固定依赖及 SHA-256 见 reports/repository-source.json。
独立构建：`mvn verify dependency:copy-dependencies -DincludeScope=runtime`。

运行：`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.config.ConfigMain config`
（Linux classpath 分隔符使用 `:`）。参数为操作者选择的本地根目录；不依赖原仓库。
只有 CONFIG_OK 才代表全部表及引用已校验。失败仅输出稳定错误码，非零退出，不打印数据、路径或 cause。

业务调用 `GameConfig.load(root)`，随后例如 `${s.tables.first.name}()` 获取强类型不可变快照，
`find(key)` 返回 Optional；`values()` 为按 CSV 顺序的不可变主键映射。record 的外键保留标量，业务通过目标表查询。
启动在受管 IO 中串行读表，全部引用校验后才返回；返回前关闭执行器。无 watcher、在线 reload、自动重试或空表回退。
文件修改需重新启动；已经获得的对象保持不变，重启 version 仍为 1。schema 改动需重新生成并构建。

config-schema.json 是生成输入备份；reports/config-manifest.json 是编译进源码的清单及 schema 摘要。
运行时不解释或重新加载它们。示例 CSV 应替换为你的数据，加载期间目录须保持静止。

仅支持 UTF-8（可选初始 BOM）、RFC4180、精确且可重排的表头、int32/int64/boolean/string、单字段主键和同包同类型外键。
整数严格十进制，无空格/加号/指数；boolean 仅 true/false。字符串保留原文，主键不能为空白；数值主键按数值查重。
允许空表、自引用与环引用。拒绝额外列、坏引号、坏 UTF-8、重复键、悬空引用及路径/链接越界。
上限：16 表、32 字段/表、10000 行/表、4 MiB/表、4096 UTF-8 字节/单元格。
单层 ASCII .csv 文件名，禁止符号链接或重解析跳转。本地 IO 无硬超时；不抵御有本机写权限者恶意竞态替换文件。
这是启动可见性保证，不是文件系统事务、跨节点发布或总堆上限承诺。monitor 源码仅为 log 依赖，不代表监控功能生成。
''';
