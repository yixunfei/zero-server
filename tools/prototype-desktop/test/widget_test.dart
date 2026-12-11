import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_wizard/main.dart';
import 'package:zero_wizard/wizard_client.dart';
import 'package:zero_wizard/wizard_settings.dart';

void main() {
  _connectionTests();
  _detailInteractionTests();
  _planningAndRecoveryTests();
}

/// 服务连接、设置持久化与 schema 加载。
void _connectionTests() {
  testWidgets('loads saved service URL and displays the schema',
      (tester) async {
    final settings = FakeSettingsStore('http://127.0.0.1:9000/api/v1');
    late FakeWizardClient client;
    await tester.pumpWidget(
        app(settings, (url) => client = FakeWizardClient(url: url)));
    await tester.pumpAndSettle();

    expect(client.baseUrl, 'http://127.0.0.1:9000/api/v1');
    expect(find.text('Step 1 / 1'), findsOneWidget);
    expect(find.text('Project'), findsOneWidget);
  });

  testWidgets('settings persist a changed URL and reconnect immediately',
      (tester) async {
    final settings = FakeSettingsStore();
    final clients = <FakeWizardClient>[];
    await tester.pumpWidget(app(settings, (url) {
      final client = FakeWizardClient(url: url);
      clients.add(client);
      return client;
    }));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('配置服务地址'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField).last, 'http://localhost:9900/api/v1');
    await tester.tap(find.text('保存并连接'));
    await tester.pumpAndSettle();

    expect(settings.savedUrl, 'http://localhost:9900/api/v1');
    expect(clients.last.baseUrl, 'http://localhost:9900/api/v1');
    expect(clients.last.schemaCalls, 1);
  });
}

/// 模块/选项的选择、互斥展开与窄窗口布局。
void _detailInteractionTests() {
  testWidgets('module and option implementation details can be expanded',
      (tester) async {
    final client = FakeWizardClient(detailedSchema: true);
    await tester.pumpWidget(app(FakeSettingsStore(), (_) => client));
    await tester.pumpAndSettle();

    expect(find.text('通信治理模块实现'), findsOneWidget);
    await tester.tap(find.text('RPC 治理'));
    await tester.pumpAndSettle();
    expect(find.textContaining('RPC envelope'), findsOneWidget);
    expect(find.textContaining('zero.rpc.timeout'), findsOneWidget);
  });

  testWidgets('option expansion is exclusive and selection survives collapse',
      (tester) async {
    final client = FakeWizardClient(detailedSchema: true);
    await tester.pumpWidget(app(FakeSettingsStore(), (_) => client));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('option-rpc')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail-rpc')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('option-none')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail-rpc')), findsNothing);
    expect(find.byKey(const ValueKey('detail-none')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('option-none')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('detail-none')), findsNothing);
    await tester.tap(find.text('查看生成计划'));
    await tester.pumpAndSettle();
    expect(client.lastRequest?['communicationGovernance'], 'none');
  });

  testWidgets('module overview and option details collapse each other',
      (tester) async {
    await tester.pumpWidget(app(
        FakeSettingsStore(), (_) => FakeWizardClient(detailedSchema: true)));
    await tester.pumpAndSettle();
    final module =
        find.byKey(const ValueKey('module:communication-governance'));
    final moduleDetail =
        find.byKey(const ValueKey('detail-module:communication-governance'));
    await tester.tap(module);
    await tester.pumpAndSettle();
    expect(moduleDetail, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('option-rpc')));
    await tester.pumpAndSettle();
    expect(moduleDetail, findsNothing);
    expect(find.byKey(const ValueKey('detail-rpc')), findsOneWidget);
    await tester.tap(module);
    await tester.pumpAndSettle();
    expect(moduleDetail, findsOneWidget);
    expect(find.byKey(const ValueKey('detail-rpc')), findsNothing);
  });

  testWidgets('rich details scroll without overflow in a narrow window',
      (tester) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app(
        FakeSettingsStore(), (_) => FakeWizardClient(detailedSchema: true)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('option-rpc')));
    await tester.pumpAndSettle();
    expect(find.text('开发环境'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('查看生成计划'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

/// 计划门禁、生成终态及错误恢复。
void _planningAndRecoveryTests() {
  testWidgets('missing capabilities show reasons and disable generation',
      (tester) async {
    final client = FakeWizardClient(blocked: true);
    await tester.pumpWidget(app(FakeSettingsStore(), (_) => client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看生成计划'));
    await tester.pumpAndSettle();
    expect(find.text('待补全能力'), findsOneWidget);
    expect(find.textContaining('尚无 ClassLoader'), findsOneWidget);
    await tester.ensureVisible(find.text('生成项目'));
    expect(
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '生成项目'))
            .onPressed,
        isNull);
    expect(client.generateCalls, 0);
  });

  testWidgets('plan and generate show task progress and terminal result',
      (tester) async {
    final client = FakeWizardClient();
    await tester.pumpWidget(app(FakeSettingsStore(), (_) => client));
    await tester.pumpAndSettle();

    await tester.tap(find.text('查看生成计划'));
    await tester.pumpAndSettle();
    expect(find.text('生成计划'), findsOneWidget);
    expect(find.text('zero-core'), findsOneWidget);

    await tester.tap(find.text('生成项目'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(client.generateCalls, 1);
    expect(client.taskCalls, 1);
    expect(find.textContaining('生成任务：SUCCEEDED'), findsOneWidget);
    expect(find.textContaining('wizard-e2e-output'), findsOneWidget);
  });

  testWidgets('schema failure is visible and retry can recover',
      (tester) async {
    final client = FakeWizardClient(failSchemaCount: 1);
    await tester.pumpWidget(app(FakeSettingsStore(), (_) => client));
    await tester.pumpAndSettle();
    expect(find.textContaining('SERVICE_UNAVAILABLE'), findsOneWidget);

    await tester.tap(find.text('重试连接'));
    await tester.pumpAndSettle();
    expect(find.text('Project'), findsOneWidget);
  });

  testWidgets('task polling errors keep the task visible and can be retried',
      (tester) async {
    final client = FakeWizardClient(taskFailuresRemaining: 1);
    await tester.pumpWidget(app(FakeSettingsStore(), (_) => client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看生成计划'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('生成项目'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.textContaining('SERVICE_UNAVAILABLE'), findsOneWidget);
    expect(find.text('重新查询任务'), findsOneWidget);
    await tester.tap(find.text('重新查询任务'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.textContaining('生成任务：SUCCEEDED'), findsOneWidget);
  });
}

Widget app(FakeSettingsStore settings, WizardClientFactory factory) =>
    MaterialApp(
      home: WizardPage(settingsStore: settings, clientFactory: factory),
    );

class FakeSettingsStore implements WizardSettingsStore {
  String? savedUrl;

  FakeSettingsStore([this.savedUrl]);

  @override
  Future<String?> loadServiceUrl() async => savedUrl;

  @override
  Future<void> saveServiceUrl(String value) async => savedUrl = value;
}

class FakeWizardClient implements WizardServiceClient {
  final String url;
  int failSchemaCount;
  int schemaCalls = 0;
  int generateCalls = 0;
  int taskCalls = 0;
  int taskFailuresRemaining;
  final bool detailedSchema;
  final bool blocked;
  Map<String, dynamic>? lastRequest;

  FakeWizardClient({
    this.url = 'http://127.0.0.1:8765/api/v1',
    this.failSchemaCount = 0,
    this.taskFailuresRemaining = 0,
    this.detailedSchema = false,
    this.blocked = false,
  });

  @override
  String get baseUrl => url;

  @override
  Future<List<dynamic>> loadSchema() async {
    schemaCalls++;
    if (failSchemaCount > 0) {
      failSchemaCount--;
      throw const WizardServiceException('SERVICE_UNAVAILABLE', '模拟连接失败');
    }
    if (detailedSchema) {
      return [
        {
          'id': 'communication-governance',
          'label': '通信治理',
          'description': '通信策略',
          'module': 'communication-governance',
          'detail': {
            'implementation': '连接治理总览',
            'configuration': ['zero.net.request.timeout'],
            'dependencies': ['zero-net'],
            'externalServices': [],
            'notes': []
          },
          'options': [
            {
              'id': 'none',
              'label': '默认通信',
              'description': '沿用默认策略',
              'status': 'IMPLEMENTED',
              'gap': '',
              'detail': {'implementation': '默认传输行为'}
            },
            {
              'id': 'rpc',
              'label': 'RPC 治理',
              'description': 'RPC 请求响应治理',
              'status': 'LIMITED',
              'gap': '需要业务幂等策略',
              'detail': {
                'implementation': 'RPC envelope + correlationId + timeoutAt',
                'configuration': ['zero.rpc.timeout'],
                'configurationSpecs': [
                  {
                    'key': 'zero.rpc.timeout',
                    'label': '请求超时',
                    'type': 'duration',
                    'defaultValue': 'PT3S',
                    'required': true,
                    'scope': '应用 API 绑定',
                    'developmentValue': 'PT3S',
                    'productionValue': '<按预算设置>',
                    'sensitive': false,
                    'description': '显式绑定 RPC 调用参数'
                  }
                ],
                'dependencies': ['zero-rpc'],
                'externalServices': ['RPC_TRANSPORT'],
                'notes': []
              }
            }
          ]
        }
      ];
    }
    return [
      {
        'id': 'project',
        'label': 'Project',
        'description': 'Project identity',
        'options': <dynamic>[],
      }
    ];
  }

  @override
  Future<Map<String, dynamic>> inspectGithub(String url) async => {
        'source': {
          'id': 'github:owner/repo',
          'status': 'ready',
          'message': 'loaded'
        },
      };

  @override
  Future<Map<String, dynamic>> createPlan(Map<String, dynamic> request) async {
    lastRequest = request;
    return {
      'status': blocked ? 'UNAVAILABLE' : 'PROTOTYPE',
      'generationAllowed': !blocked,
      'command': 'run-local',
      'modules': ['zero-core'],
      'gaps': <String>[],
      'warnings': <String>[],
      'missingCapabilities': blocked
          ? [
              {
                'module': 'hot-update',
                'capability': '活动插件',
                'status': 'PLANNED',
                'scope': '活动',
                'reason': '尚无 ClassLoader 生命周期实现',
                'suggestedModules': ['zero-hot-update']
              }
            ]
          : [],
    };
  }

  @override
  Future<Map<String, dynamic>> generate(Map<String, dynamic> request) async {
    generateCalls++;
    return {'id': 'task-1'};
  }

  @override
  Future<Map<String, dynamic>> task(String id) async {
    taskCalls++;
    if (taskFailuresRemaining > 0) {
      taskFailuresRemaining--;
      throw const WizardServiceException('SERVICE_UNAVAILABLE', '模拟任务查询失败');
    }
    return {
      'id': id,
      'state': 'SUCCEEDED',
      'progress': 100,
      'message': 'scaffold generated',
      'result': 'wizard-e2e-output',
      'logs': ['verification passed'],
    };
  }
}
