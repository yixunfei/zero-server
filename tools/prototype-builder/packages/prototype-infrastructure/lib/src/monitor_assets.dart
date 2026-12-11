import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';

/// 固定 job，所有规则与面板共享，禁止自由 PromQL 注入。
const monitorJob = 'zero-monitor-jvm-local';

/// 展开后的固定规则表达式，用于规则和 manifest。
Map<String, String> monitorExpressions(MonitorSchema s) => {
      'ZeroMonitorTargetDown': 'up{job="$monitorJob"} == 0',
      'ZeroMonitorNotReady': 'zero_monitor_ready{job="$monitorJob"} == 0',
      'ZeroMonitorSampleStale':
          'zero_monitor_sample_age_seconds{job="$monitorJob"} > ${3 * s.sampleIntervalMillis / 1000}',
      'ZeroMonitorHeapHigh':
          '(zero_jvm_memory_used_bytes{job="$monitorJob",area="heap"} / zero_jvm_memory_max_bytes{job="$monitorJob",area="heap"} > ${s.heapWarningRatio}) and on(job,instance,area) (zero_jvm_memory_max_bytes{job="$monitorJob",area="heap"} > 0)',
    };

/// JSON 是 YAML 的合法子集；避免字符串转义与不同 YAML parser 的歧义。
String monitorRules(MonitorSchema s) => _json({
      'groups': [
        {
          'name': monitorJob,
          'interval': '5s',
          'rules': [
            for (final e in monitorExpressions(s).entries)
              {
                'alert': e.key,
                'expr': e.value,
                'for':
                    '${e.key == 'ZeroMonitorHeapHigh' ? s.alertHoldSeconds : 10}s',
                'labels': {'severity': 'warning'},
              }
          ]
        }
      ]
    });

/// 凭据文件由用户在产物之外管理；生成器不创建/读取真实凭据。
const monitorPrometheus = '''global:
  scrape_interval: 5s
  scrape_timeout: 2s
  evaluation_interval: 5s
rule_files: [rules.yml]
scrape_configs:
  - job_name: zero-monitor-jvm-local
    authorization:
      type: Bearer
      credentials_file: /replace/with/private/token-file
    static_configs:
      - targets: ['127.0.0.1:REPLACE_PORT']
''';

/// 合成序列验证 pending/firing/recovery；缺失/零 max 与消失的 JVM 序列单独覆盖。
String monitorRuleTests(MonitorSchema s) {
  final tests = <Map<String, dynamic>>[];
  void scenario(String alert, Map<String, String> series, int hold,
      {bool fires = true, bool heap = false}) {
    final fire = ((hold + 4) ~/ 5 + 1) * 5;
    final recover = fire + 5;
    tests.add({
      'name': alert + (fires ? '-lifecycle' : '-missing-zero-stale'),
      'interval': '5s',
      'input_series': [
        for (final e in series.entries) {'series': e.key, 'values': e.value}
      ],
      'alert_rule_test': [
        for (final time in [5, fire, recover])
          {
            'eval_time': '${time}s',
            'alertname': alert,
            'exp_alerts': time == fire && fires
                ? [
                    {
                      'exp_labels': {
                        'job': monitorJob,
                        'instance': 'local',
                        if (heap) 'area': 'heap',
                        'severity': 'warning'
                      },
                      'exp_annotations': <String, String>{}
                    }
                  ]
                : <Object>[]
          }
      ]
    });
  }

  for (final e in {
    'ZeroMonitorTargetDown': 'up',
    'ZeroMonitorNotReady': 'zero_monitor_ready',
    'ZeroMonitorSampleStale': 'zero_monitor_sample_age_seconds'
  }.entries) {
    final stale = e.key == 'ZeroMonitorSampleStale';
    scenario(
        e.key,
        {
          '${e.value}{job="$monitorJob",instance="local"}': stale
              ? '0 ${3 * s.sampleIntervalMillis / 1000 + 1}+0x2 0'
              : '1 0+0x2 1'
        },
        10);
  }
  final count = (s.alertHoldSeconds + 4) ~/ 5;
  const used =
      'zero_jvm_memory_used_bytes{job="$monitorJob",instance="local",area="heap"}';
  const max =
      'zero_jvm_memory_max_bytes{job="$monitorJob",instance="local",area="heap"}';
  scenario('ZeroMonitorHeapHigh',
      {used: '1 100+0x$count 1', max: '100+0x${count + 2}'}, s.alertHoldSeconds,
      heap: true);
  scenario(
      'ZeroMonitorHeapHigh', {used: '100+0x${count + 2}'}, s.alertHoldSeconds,
      fires: false);
  scenario('ZeroMonitorHeapHigh',
      {used: '100+0x${count + 2}', max: '0+0x${count + 2}'}, s.alertHoldSeconds,
      fires: false);
  scenario('ZeroMonitorHeapHigh', {used: '1 stale', max: '100 stale'},
      s.alertHoldSeconds,
      fires: false);
  return _json({
    'rule_files': ['rules.yml'],
    'evaluation_interval': '5s',
    'tests': tests
  });
}

/// 六个 JVM 面板，已确认的游戏组合显式追加接入计数面板。
String monitorDashboard({bool gameIngress = false}) => _json({
      '__inputs': [
        {
          'name': 'DS_PROMETHEUS',
          'label': 'Prometheus',
          'type': 'datasource',
          'pluginId': 'prometheus',
          'pluginName': 'Prometheus'
        }
      ],
      'title': gameIngress
          ? 'Zero game ingress and JVM monitor'
          : 'Zero JVM local monitor',
      'uid': 'zero-jvm-local',
      'schemaVersion': 39,
      'version': 1,
      'refresh': '5s',
      'time': {'from': 'now-15m', 'to': 'now'},
      'panels': [
        for (final e in <(String, String, String)>[
          (
            'Heap',
            'zero_jvm_memory_used_bytes{job="$monitorJob",area="heap"}',
            'bytes'
          ),
          ('Threads', 'zero_jvm_thread_count{job="$monitorJob"}', 'short'),
          (
            'GC rate',
            'rate(zero_jvm_gc_collection_total{job="$monitorJob"}[1m])',
            'ops'
          ),
          (
            'Process CPU',
            'zero_process_cpu_load_ratio{job="$monitorJob"}',
            'percentunit'
          ),
          ('Ready', 'zero_monitor_ready{job="$monitorJob"}', 'short'),
          (
            'Sample age',
            'zero_monitor_sample_age_seconds{job="$monitorJob"}',
            's'
          ),
          if (gameIngress) ...[
            (
              'Game connections',
              'zero_game_connections{job="$monitorJob"}',
              'short'
            ),
            (
              'Game requests in flight',
              'zero_game_requests_in_flight{job="$monitorJob"}',
              'short'
            ),
            (
              'Game request outcomes',
              'rate(zero_game_requests_total{job="$monitorJob"}[1m])',
              'ops'
            ),
            (
              'Additional snapshot valid',
              'zero_monitor_additional_metrics_up{job="$monitorJob"}',
              'short'
            ),
            (
              'Additional scrape failures',
              'zero_monitor_additional_metrics_failures_total{job="$monitorJob"}',
              'short'
            ),
          ],
        ].indexed)
          {
            'id': e.$1 + 1,
            'title': e.$2.$1,
            'type': 'timeseries',
            'datasource': {'type': 'prometheus', 'uid': r'${DS_PROMETHEUS}'},
            'gridPos': {
              'x': (e.$1 % 2) * 12,
              'y': (e.$1 ~/ 2) * 8,
              'w': 12,
              'h': 8
            },
            'targets': [
              {'refId': 'A', 'expr': e.$2.$2}
            ],
            'fieldConfig': {
              'defaults': {'unit': e.$2.$3},
              'overrides': <Object>[]
            },
          }
      ],
    });
String _json(Object value) => const JsonEncoder.withIndent('  ').convert(value);
