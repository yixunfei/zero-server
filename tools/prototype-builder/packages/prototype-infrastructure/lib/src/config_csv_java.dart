import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';

/// 标识符已校验；所有文本仍统一走 Java 字面量转义。
String configJavaString(String value) => jsonEncode(value);

String _snapshot(ConfigCsvTable t) =>
    'ConfigTableSnapshot<${t.key.type.boxedType}, ${t.rowClass}>';
String _decode(ConfigCsvType type, String expression) => switch (type) {
      ConfigCsvType.int32 => 'ConfigScalarValues.int32($expression)',
      ConfigCsvType.int64 => 'ConfigScalarValues.int64($expression)',
      ConfigCsvType.boolean => 'ConfigScalarValues.bool($expression)',
      ConfigCsvType.string => expression,
    };

/// 业务数据只有 final record 分量；字符串无 null 语义。
String configCsvRecord(ConfigCsvTable t) =>
    '''package group.zn.zero.prototype.config;
/** ${t.id} 的不可变标量记录；线程安全，无 IO。
${t.fields.map((f) => ' * @param ${f.name} ${f.type.name} 标量${f.target == null ? '' : '，引用 ${f.target} 主键'}。').join('\n')}
 * @author zn
 */
public record ${t.rowClass}(${t.fields.map((f) => '${f.type.javaType} ${f.name}').join(', ')}) {
${t.fields.any((f) => f.type == ConfigCsvType.string) ? '''    /** 拒绝 null 字符串；不修改数据，线程安全。 */
    public ${t.rowClass} {
${t.fields.where((f) => f.type == ConfigCsvType.string).map((f) => '        java.util.Objects.requireNonNull(${f.name}, "${f.name}");').join('\n')}
    }''' : ''}
}
''';

/// 每表编译期解码和引用规则；不会向业务泄露候选快照。
String configCsvTableLoader(ConfigCsvTable t, ConfigCsvSchema schema,
    {bool configuredPolicy = false}) {
  final targets = schema.tables
      .where((other) => t.fields.any((f) => f.target == other.id))
      .toList();
  final targetParams = targets
      .map((other) => '${_snapshot(other)} target${other.name}')
      .join(', ');
  final refs = t.fields.where((f) => f.target != null).map((f) {
    final target = schema.tables.singleWhere((other) => other.id == f.target);
    return '        ConfigReferences.requireAll(source, ${t.rowClass}::${f.name}, target${target.name}, "${t.id}.${f.name}");';
  }).join('\n');
  return '''package group.zn.zero.prototype.config;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.hotupdate.config.ConfigCsvReadPolicy;
import group.zn.zero.hotupdate.config.ConfigScalarValues;
import group.zn.zero.hotupdate.config.ConfigSnapshotLoader;
import group.zn.zero.hotupdate.config.ConfigSourcePaths;
import group.zn.zero.hotupdate.config.ConfigTableDefinition;
import group.zn.zero.hotupdate.config.ConfigTableSnapshot;
import group.zn.zero.hotupdate.config.ConfigTableValidator;
import java.nio.file.Path;
import java.util.Set;
/** ${t.id} 的严格 CSV 装配；仅供包内启动流程使用。 @author zn */
final class ${t.rowClass}Csv {
    private ${t.rowClass}Csv() { }
    static ${_snapshot(t)} load(Path root${configuredPolicy ? ', ConfigCsvReadPolicy policy' : ''}) {
        try {
            return ConfigSnapshotLoader.load(new ConfigTableDefinition<${t.key.type.boxedType}, ${t.rowClass}>(
                "${t.id}", ConfigSourcePaths.resolve(root, ${configJavaString(t.file)}), "${t.primary}",
                Set.of(${t.fields.map((f) => configJavaString(f.name)).join(', ')}),
                value -> ${_decode(t.key.type, 'value')},
                row -> new ${t.rowClass}(${t.fields.map((f) => _decode(f.type, 'row.require("${f.name}")')).join(', ')}),
                ConfigTableValidator.noOp(), ${configuredPolicy ? 'policy' : 'ConfigCsvReadPolicy.startupProfile()'}));
        } catch (ZeroException failure) {
            // 原始 cause 可能含单元格值或路径；不携带到业务边界。
            throw ZeroException.of(failure.errorCode(), "table=${t.id}", null);
        }
    }
    static void validate(${_snapshot(t)} source${targets.isEmpty ? '' : ', $targetParams'}) {
$refs
    }
}
''';
}

/// 全部表及引用成功后才构造集合；受管 IO 在返回/失败前关闭。
String configCsvAggregate(ConfigCsvSchema s, String schemaHash,
    {bool configuredPolicy = false}) {
  final params = s.tables.map((t) => '${_snapshot(t)} ${t.name}').join(', ');
  final args = s.tables.map((t) => t.name).join(', ');
  return '''package group.zn.zero.prototype.config;
import group.zn.zero.core.error.ZeroException;
${configuredPolicy ? 'import group.zn.zero.hotupdate.config.ConfigCsvReadPolicy;\n' : ''}import group.zn.zero.hotupdate.config.ConfigReloadErrorCode;
import group.zn.zero.hotupdate.config.ConfigTableSnapshot;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.nio.file.Path;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
/** 全部校验后开放的不可变配置集合；读取线程安全、无 IO、无重载。 @author zn */
public final class GameConfig {
${s.tables.map((t) => '    /** ${t.id} 已校验快照。 */\n    private final ${_snapshot(t)} ${t.name};').join('\n')}
    private GameConfig($params) {
${s.tables.map((t) => '        this.${t.name} = ${t.name};').join('\n')}
    }
    /** 启动读取、检查主键与全部外键后返回集合；同步阻塞，不修改已返回集合。
     * @param root 操作者控制且在加载期间保持静止的目录。
${configuredPolicy ? '     * @param policy 每张表的读取预算和表头约束。\n' : ''}     * @return 不可变非空集合，允许表为空；可跨线程安全读取。
     * @throws ZeroException 文件、CSV、类型、预算或引用无效；无部分发布，无自动重试。
     */
    public static GameConfig load(Path root${configuredPolicy ? ', ConfigCsvReadPolicy policy' : ''}) {
        try (var runtime = ZeroRuntimeExecutors.remoteIo("config-startup")) {
            return CompletableFuture.supplyAsync(() -> loadOnManagedIo(root${configuredPolicy ? ', policy' : ''}), runtime.remoteIoExecutor()).join();
        } catch (CompletionException failure) {
            if (failure.getCause() instanceof ZeroException configFailure) throw configFailure;
            throw ZeroException.of(ConfigReloadErrorCode.INITIAL_LOAD_FAILED);
        }
    }
    /** 在调用者持有的受管 IO 域完整加载；不创建执行器、不发布状态。
     * @param _root 加载期间保持静止的目录。
${configuredPolicy ? '     * @param policy 每张表的读取预算和表头约束。\n' : ''}     * @return 完整校验的不可变集合；可跨线程读取，表允许为空。
     * @throws ZeroException 文件、类型、预算或引用校验失败，无部分结果。 */
    public static GameConfig loadOnManagedIo(Path _root${configuredPolicy ? ', ConfigCsvReadPolicy policy' : ''}) {
${s.tables.map((t) => '        var ${t.name} = ${t.rowClass}Csv.load(_root${configuredPolicy ? ', policy' : ''});').join('\n')}
${s.tables.map((t) {
    final targets =
        s.tables.where((other) => t.fields.any((f) => f.target == other.id));
    return '        ${t.rowClass}Csv.validate(${t.name}${targets.isEmpty ? '' : ', ${targets.map((o) => o.name).join(', ')}'});';
  }).join('\n')}
        return new GameConfig($args);
    }
    /** @return 实际加载字节对应的有序不可变表摘要；线程安全，无 IO。 */
    public java.util.List<ConfigTableSnapshot<?, ?>> tables() { return java.util.List.of($args); }
    /** @return 固定 schema SHA-256；非空，线程安全，无数据修改。 */
    public static String schemaHash() { return "$schemaHash"; }
${s.tables.map((t) => '''    /** @return ${t.id} 不可变有序快照，可能为空；读取线程安全、无 IO。 */
    public ${_snapshot(t)} ${t.name}() { return ${t.name}; }''').join('\n')}
}
''';
}

/// 通用引用校验保持线性扫描；只回显生成的表和字段标识。
const configCsvReferences = '''package group.zn.zero.prototype.config;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.hotupdate.config.ConfigReloadErrorCode;
import group.zn.zero.hotupdate.config.ConfigTableSnapshot;
import java.util.function.Function;
/** 包内标量引用校验，不递归组装对象，允许环。 @author zn */
final class ConfigReferences {
    private ConfigReferences() { }
    static <S, V, K> void requireAll(ConfigTableSnapshot<S, V> source, Function<V, K> key,
            ConfigTableSnapshot<K, ?> target, String field) {
        long record = 0;
        for (V row : source.values().values()) {
            record++;
            if (target.find(key.apply(row)).isEmpty()) {
                throw ZeroException.of(ConfigReloadErrorCode.VALIDATION_FAILED,
                        "field=" + field + " record=" + record, null);
            }
        }
    }
}
''';

/// 外部入口仅输出稳定码及受控统计，失败不会打印路径/值/cause。
String configCsvMain(ConfigCsvSchema s) =>
    '''package group.zn.zero.prototype.config;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.hotupdate.config.ConfigReloadErrorCode;
import group.zn.zero.hotupdate.config.ConfigTableSnapshot;
import java.nio.file.Path;
/** 配置启动诊断入口，无 watcher 或远程控制接口。 @author zn */
public final class ConfigMain {
    private ConfigMain() { }
    /** 启动并输出摘要，失败非零退出；线程安全，无配置写入。
     * @param args 唯一参数为本地配置根目录。 */
    public static void main(String[] args) {
        try {
            if (args.length != 1) throw ZeroException.of(ConfigReloadErrorCode.INVALID_OPTIONS);
            var config = GameConfig.load(Path.of(args[0]));
            System.out.println("CONFIG_OK schemaSha256=" + GameConfig.schemaHash() + " tables=${s.tables.length}");
${s.tables.map((t) => '            report(config.${t.name}());').join('\n')}
        } catch (ZeroException failure) {
            System.err.println("CONFIG_ERROR " + failure.code());
            System.exit(1);
        } catch (RuntimeException failure) {
            System.err.println("CONFIG_ERROR " + ConfigReloadErrorCode.INITIAL_LOAD_FAILED.code());
            System.exit(1);
        }
    }
    private static void report(ConfigTableSnapshot<?, ?> table) {
        System.out.println("CONFIG_TABLE table=" + table.tableName() + " rows=" + table.rowCount()
                + " version=" + table.version() + " sha256=" + table.checksum() + " loadedAt=" + table.loadedAt());
    }
}
''';
