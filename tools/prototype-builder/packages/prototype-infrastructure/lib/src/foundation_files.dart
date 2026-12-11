import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'config_csv_java.dart';
import 'config_csv_templates.dart';
import 'monitor_assets.dart';

/// 文件贡献携带调用方的 profile/需求归属；不创建入口或运行时资源。
typedef CapabilityFile = GeneratedProjectFile Function(
    String path, String contents);

/// 启动配置及在线配置共享类型、加载器、样例和契约测试；生命周期由组合根负责。
List<GeneratedProjectFile> configCapabilityFiles(
    ConfigCsvSchema schema, CapabilityFile file,
    {bool live = false, bool startupProcessTest = true}) {
  const java = 'src/main/java/group/zn/zero/prototype/config';
  final hash = sha256.convert(utf8.encode(schema.toText())).toString();
  return [
    file('config-schema.json', schema.toText()),
    file('$java/GameConfig.java', configCsvAggregate(schema, hash)),
    file('$java/ConfigReferences.java', configCsvReferences),
    for (final table in schema.tables) ...[
      file('$java/${table.rowClass}.java', configCsvRecord(table)),
      file('$java/${table.rowClass}Csv.java',
          configCsvTableLoader(table, schema)),
      file('config/${table.file}', configSampleCsv(table)),
    ],
    file(
        'src/test/java/group/zn/zero/prototype/config/ConfigContractTest.java',
        configCsvTest(schema,
            live: live, startupProcessTest: startupProcessTest)),
  ];
}

/// 固定监控资产共享相同 schema；不隐式启用监听、采样或索取凭据。
List<GeneratedProjectFile> monitorCapabilityFiles(
        MonitorSchema schema, CapabilityFile file) =>
    [
      file('observability/prometheus.yml.example', monitorPrometheus),
      file('observability/rules.yml', monitorRules(schema)),
      file('observability/rules-test.yml', monitorRuleTests(schema)),
      file('observability/dashboard.json', monitorDashboard()),
    ];
