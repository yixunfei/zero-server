import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'wizard_client.dart';
import 'wizard_detail_view.dart';
import 'wizard_shell.dart';
import 'wizard_settings.dart';
import 'wizard_service_manager.dart';

typedef WizardClientFactory = WizardServiceClient Function(String baseUrl);
typedef WizardServiceManagerFactory = WizardServiceManager Function();

void main() => runApp(const ZeroWizardApp());

class ZeroWizardApp extends StatelessWidget {
  const ZeroWizardApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'zeroServer Wizard',
        theme: ThemeData(
            colorScheme:
                ColorScheme.fromSeed(seedColor: const Color(0xff216c5b)),
            scaffoldBackgroundColor: const Color(0xfffafbf9),
            dividerColor: const Color(0xffdce2dd),
            useMaterial3: true),
        home: const WizardPage(autoStartService: true),
      );
}

class WizardPage extends StatefulWidget {
  final WizardSettingsStore? settingsStore;
  final WizardClientFactory? clientFactory;
  final WizardServiceManagerFactory? serviceManagerFactory;
  final bool autoStartService;

  const WizardPage({
    super.key,
    this.settingsStore,
    this.clientFactory,
    this.serviceManagerFactory,
    this.autoStartService = false,
  });

  @override
  State<WizardPage> createState() => _WizardPageState();
}

class _WizardPageState extends State<WizardPage> {
  final Map<String, String> answers = {
    'projectName': 'my-zero-game',
    'packageName': 'group.example.mygame',
    'template': 'local',
    'transport': 'none',
    'applicationProtocol': 'binary-dsl',
    'loginFlow': 'local-demo',
    'dataStore': 'none',
    'cache': 'none',
    'architecture': 'single',
    'communicationGovernance': 'none',
    'configuration': 'file',
    'observability': 'basic',
    'gm': 'none',
    'hotUpdate': 'none',
  };
  late final WizardSettingsStore _settings =
      widget.settingsStore ?? SharedWizardSettingsStore();
  http.Client? _transport;
  late final WizardClientFactory _clientFactory = widget.clientFactory ??
      (url) => HttpWizardServiceClient(
          baseUrl: url, httpClient: _transport ??= http.Client());
  late final WizardServiceManager _serviceManager =
      widget.serviceManagerFactory?.call() ?? LocalWizardServiceManager();
  late final TextEditingController projectController;
  late final TextEditingController packageController;
  late final TextEditingController githubController;
  String serviceUrl = defaultWizardServiceUrl;
  WizardServiceClient? _client;
  List<dynamic> questions = const [];
  Map<String, dynamic>? plan;
  Map<String, dynamic>? taskSnapshot;
  String? error;
  int step = 0;
  String sourceId = 'local';
  bool loadingSchema = true;
  bool planning = false;
  bool generating = false;
  bool loadingSource = false;
  bool pageMounted = true;
  String? expandedOptionKey;

  @override
  void initState() {
    super.initState();
    projectController = TextEditingController(text: answers['projectName']);
    packageController = TextEditingController(text: answers['packageName']);
    githubController = TextEditingController();
    unawaited(_initialize());
  }

  @override
  void dispose() {
    pageMounted = false;
    projectController.dispose();
    packageController.dispose();
    githubController.dispose();
    _transport?.close();
    unawaited(_serviceManager.dispose());
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      serviceUrl = await _settings.loadServiceUrl() ?? defaultWizardServiceUrl;
    } catch (_) {
      error = '无法读取本机连接设置，已使用默认地址';
    }
    if (!pageMounted) return;
    try {
      _client = _clientFactory(serviceUrl);
      await loadSchema(preserveError: error != null);
    } catch (exception) {
      if (!pageMounted) return;
      setState(() {
        loadingSchema = false;
        error = _message(exception);
      });
    }
  }

  Future<void> loadSchema({bool preserveError = false}) async {
    setState(() {
      loadingSchema = true;
      if (!preserveError) error = null;
    });
    try {
      await _ensureService();
      final loaded =
          await (_client ??= _clientFactory(serviceUrl)).loadSchema();
      if (!pageMounted) return;
      setState(() {
        questions = loaded;
        expandedOptionKey = null;
        loadingSchema = false;
        if (!preserveError) error = null;
      });
    } catch (exception) {
      if (!pageMounted) return;
      setState(() {
        loadingSchema = false;
        error = _message(exception);
      });
    }
  }

  Future<void> _ensureService() async {
    if (!widget.autoStartService) return;
    final client = _client ??= _clientFactory(serviceUrl);
    await _serviceManager.ensureAvailable(
      baseUrl: serviceUrl,
      probe: () async {
        await client.loadSchema();
      },
    );
  }

  Future<void> _configureService() async {
    final controller = TextEditingController(text: serviceUrl);
    final selected = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('向导服务连接'),
        content: SizedBox(
          width: 440,
          child: TextField(
            controller: controller,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
                labelText: '服务 API 地址',
                hintText: 'http://127.0.0.1:8765/api/v1'),
            onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消')),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: const Text('保存并连接')),
        ],
      ),
    );
    final selectedUrl = selected;
    if (selectedUrl == null || selectedUrl.isEmpty) {
      _disposeDialogController(controller);
      return;
    }
    try {
      final nextClient = _clientFactory(selectedUrl);
      await _settings.saveServiceUrl(selectedUrl);
      if (!pageMounted) return;
      setState(() {
        serviceUrl = selectedUrl;
        _client = nextClient;
        plan = null;
        taskSnapshot = null;
        error = null;
      });
      await loadSchema();
    } catch (exception) {
      if (pageMounted) setState(() => error = _message(exception));
    } finally {
      _disposeDialogController(controller);
    }
  }

  void _disposeDialogController(TextEditingController controller) {
    unawaited(Future<void>.delayed(
        const Duration(milliseconds: 250), controller.dispose));
  }

  Map<String, dynamic> _request() => {
        ...answers,
        'components': <String>[],
        'sourceId': sourceId,
        'outputDir': 'target/${answers['projectName']}',
        'runVerification': true,
      };

  Future<void> createPlan() async {
    setState(() {
      planning = true;
      error = null;
      taskSnapshot = null;
    });
    try {
      final resolved =
          await (_client ??= _clientFactory(serviceUrl)).createPlan(_request());
      if (!pageMounted) return;
      setState(() {
        plan = resolved;
        planning = false;
      });
    } catch (exception) {
      if (!pageMounted) return;
      setState(() {
        planning = false;
        error = _message(exception);
      });
    }
  }

  Future<void> _refreshGithub() async {
    setState(() {
      loadingSource = true;
      error = null;
    });
    try {
      final catalog = await (_client ??= _clientFactory(serviceUrl))
          .inspectGithub(githubController.text.trim());
      final source = catalog['source'] as Map<String, dynamic>?;
      if (source?['status'] != 'ready') {
        throw WizardServiceException(
            'SOURCE_UNAVAILABLE', source?['message'] as String? ?? '公共源不可用');
      }
      if (!pageMounted) return;
      setState(() {
        loadingSource = false;
        sourceId = source?['id'] as String? ?? 'github';
      });
    } catch (exception) {
      if (!pageMounted) return;
      setState(() {
        loadingSource = false;
        error = _message(exception);
      });
    }
  }

  Future<void> generate() async {
    setState(() {
      generating = true;
      error = null;
      taskSnapshot = null;
    });
    try {
      final accepted =
          await (_client ??= _clientFactory(serviceUrl)).generate(_request());
      final id = accepted['id'] as String?;
      if (id == null || id.isEmpty) {
        throw const WizardServiceException('INVALID_RESPONSE', '生成响应缺少任务 ID');
      }
      if (!pageMounted) return;
      setState(() => taskSnapshot = {
            'id': id,
            'state': 'QUEUED',
            'progress': 0,
            'message': '任务已提交',
            'logs': []
          });
      await _pollTask(id);
    } catch (exception) {
      if (pageMounted) setState(() => error = _message(exception));
    } finally {
      if (pageMounted) setState(() => generating = false);
    }
  }

  Future<void> _pollTask(String id) async {
    for (var attempt = 0; attempt < 1200; attempt++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!pageMounted) return;
      final task = await (_client ??= _clientFactory(serviceUrl)).task(id);
      if (!pageMounted) return;
      setState(() => taskSnapshot = task);
      if (task['state'] == 'SUCCEEDED' || task['state'] == 'FAILED') return;
    }
    throw const WizardServiceException('TASK_POLL_TIMEOUT', '任务仍在运行，可稍后重试查询');
  }

  Future<void> retryTaskPolling() async {
    final id = taskSnapshot?['id'] as String?;
    if (id == null || id.isEmpty || generating) return;
    setState(() {
      generating = true;
      error = null;
    });
    try {
      await _pollTask(id);
    } catch (exception) {
      if (pageMounted) setState(() => error = _message(exception));
    } finally {
      if (pageMounted) setState(() => generating = false);
    }
  }

  String _message(Object exception) {
    if (exception is! WizardServiceException) return '请求失败：$exception';
    final detail = exception.details.values
        .whereType<String>()
        .where((value) => value.isNotEmpty)
        .join('; ');
    return '${exception.code}: ${exception.message}${detail.isEmpty ? '' : ' ($detail)'}';
  }

  @override
  Widget build(BuildContext context) {
    final question = questions.isEmpty
        ? null
        : questions[step.clamp(0, questions.length - 1)];
    return Scaffold(
      appBar: AppBar(
        title: const Text('zeroServer Project Wizard'),
        actions: [
          IconButton(
              onPressed: loadingSchema ? null : _configureService,
              icon: const Icon(Icons.settings_outlined),
              tooltip: '配置服务地址'),
          IconButton(
              onPressed: loadingSchema ? null : loadSchema,
              icon: const Icon(Icons.refresh),
              tooltip: '重新连接'),
        ],
      ),
      body: WizardShell(
          questions: questions,
          currentStep: step,
          showingPlan: plan != null,
          onStep: generating || planning
              ? null
              : (index) => setState(() {
                    step = index;
                    plan = null;
                    taskSnapshot = null;
                    expandedOptionKey = null;
                  }),
          child: _content(question)),
    );
  }

  Widget _content(dynamic question) {
    if (loadingSchema && questions.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (error != null && questions.isEmpty) return _errorView();
    if (plan != null) return _planView();
    if (question == null) return _errorView();
    final id = question['id'] as String;
    final options = (question['options'] as List<dynamic>?) ?? const [];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (error != null) _inlineError(),
      Text('Step ${step + 1} / ${questions.length}',
          style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: 1.2)),
      const SizedBox(height: 10),
      Text(question['label'] as String,
          style: Theme.of(context)
              .textTheme
              .headlineLarge
              ?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text(question['description'] as String),
      const SizedBox(height: 20),
      Expanded(
          child: ListView(key: ValueKey('question-$id'), children: [
        _moduleDetail(question),
        if (id == 'project') _projectFields(),
        if (id != 'project')
          ...options.map<Widget>((o) => _optionCard(o as Map<String, dynamic>)),
      ])),
      const SizedBox(height: 16),
      Row(children: [
        if (step > 0)
          OutlinedButton.icon(
              onPressed: planning ? null : () => setState(() => step--),
              icon: const Icon(Icons.arrow_back),
              label: const Text('上一步')),
        const Spacer(),
        FilledButton.icon(
          onPressed: planning
              ? null
              : step + 1 == questions.length
                  ? createPlan
                  : () => setState(() => step++),
          icon: planning
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : Icon(step + 1 == questions.length
                  ? Icons.fact_check_outlined
                  : Icons.arrow_forward),
          label: Text(planning
              ? '正在生成计划'
              : step + 1 == questions.length
                  ? '查看生成计划'
                  : '下一步'),
        ),
      ]),
    ]);
  }

  Widget _projectFields() => Column(children: [
        TextField(
            decoration: const InputDecoration(labelText: '项目名称'),
            controller: projectController,
            onChanged: (value) => answers['projectName'] = value),
        const SizedBox(height: 16),
        TextField(
            decoration: const InputDecoration(labelText: 'Java 包名'),
            controller: packageController,
            onChanged: (value) => answers['packageName'] = value),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: sourceId == 'local' ? 'local' : 'github',
          decoration: const InputDecoration(labelText: '组件源'),
          items: const [
            DropdownMenuItem(value: 'local', child: Text('当前本地 checkout')),
            DropdownMenuItem(value: 'github', child: Text('公共 GitHub catalog'))
          ],
          onChanged: (value) =>
              setState(() => sourceId = value == 'local' ? 'local' : 'github'),
        ),
        if (sourceId != 'local') ...[
          const SizedBox(height: 16),
          TextField(
              decoration: const InputDecoration(labelText: 'GitHub 仓库 URL'),
              controller: githubController),
          const SizedBox(height: 8),
          Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                  onPressed: loadingSource ? null : _refreshGithub,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: Text(loadingSource ? '正在读取' : '刷新公共源'))),
        ],
      ]);

  String _currentQuestionId() => questions[step]['id'] as String;

  Widget _optionCard(Map<String, dynamic> option) {
    final status = option['status'] as String;
    final optionKey = '${_currentQuestionId()}:${option['id']}';
    final expanded = expandedOptionKey == optionKey;
    final selected = answers[_answerKey(_currentQuestionId())] == option['id'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
            selected: selected,
            expanded: expanded,
            button: true,
            child: InkWell(
              key: ValueKey('option-${option['id']}'),
              onTap: () => setState(() {
                answers[_answerKey(_currentQuestionId())] =
                    option['id'] as String;
                expandedOptionKey = expanded ? null : optionKey;
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                decoration: BoxDecoration(
                  color: selected
                      ? Theme.of(context)
                          .colorScheme
                          .primary
                          .withValues(alpha: 0.08)
                      : Colors.transparent,
                  border: Border(
                    left: BorderSide(
                        color: selected
                            ? Theme.of(context).colorScheme.primary
                            : Colors.transparent,
                        width: 3),
                    bottom: BorderSide(color: Theme.of(context).dividerColor),
                  ),
                ),
                child: Row(children: [
                  Icon(
                      selected
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      size: 20,
                      color: selected
                          ? Theme.of(context).colorScheme.primary
                          : Colors.grey),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(option['label'] as String,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 3),
                          Text(option['description'] as String,
                              style: Theme.of(context).textTheme.bodySmall),
                        ]),
                  ),
                  wizardStatusBadge(status),
                  const SizedBox(width: 8),
                  Icon(
                      expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      size: 20),
                ]),
              ),
            )),
        AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: expanded
                ? Container(
                    key: ValueKey('detail-${option['id']}'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    child: WizardDetailView(
                        option['detail'] as Map<String, dynamic>?,
                        gap: option['gap'] as String?),
                  )
                : const SizedBox(width: double.infinity)),
      ],
    );
  }

  Widget _moduleDetail(Map<String, dynamic> question) {
    final detail = question['detail'] as Map<String, dynamic>?;
    if (detail == null) return const SizedBox.shrink();
    final moduleKey = 'module:${question['id']}';
    final expanded = expandedOptionKey == moduleKey;
    return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(children: [
          Semantics(
              expanded: expanded,
              button: true,
              child: ListTile(
                  key: ValueKey(moduleKey),
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.account_tree_outlined, size: 20),
                  title: Text('${question['label']}模块实现'),
                  trailing: Icon(expanded
                      ? Icons.keyboard_arrow_up
                      : Icons.keyboard_arrow_down),
                  onTap: () => setState(() {
                        expandedOptionKey = expanded ? null : moduleKey;
                      }))),
          AnimatedSize(
              duration: const Duration(milliseconds: 180),
              alignment: Alignment.topCenter,
              child: expanded
                  ? Padding(
                      key: ValueKey('detail-$moduleKey'),
                      padding: const EdgeInsets.only(bottom: 16),
                      child: WizardDetailView(detail))
                  : const SizedBox(width: double.infinity)),
        ]));
  }

  String _answerKey(String id) =>
      {
        'scenario': 'template',
        'protocol': 'applicationProtocol',
        'login': 'loginFlow',
        'storage': 'dataStore',
        'observability': 'observability',
        'communication-governance': 'communicationGovernance',
        'configuration': 'configuration',
        'gm': 'gm',
        'hot-update': 'hotUpdate'
      }[id] ??
      id;

  Widget _planView() {
    final currentPlan = plan!;
    final gaps =
        (currentPlan['gaps'] as List<dynamic>? ?? const []).cast<String>();
    final warnings =
        (currentPlan['warnings'] as List<dynamic>? ?? const []).cast<String>();
    final modules =
        (currentPlan['modules'] as List<dynamic>? ?? const []).cast<String>();
    final moduleDetails =
        (currentPlan['moduleDetails'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>();
    final missing =
        (currentPlan['missingCapabilities'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>();
    return ListView(children: [
      if (error != null) _inlineError(),
      Text('生成计划', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 12),
      Align(
          alignment: Alignment.centerLeft,
          child:
              wizardStatusBadge(currentPlan['status'] as String? ?? 'UNKNOWN')),
      const SizedBox(height: 8),
      const Text('配置按当前选择生成草案；生产占位值及 API 参数需显式绑定。'),
      const SizedBox(height: 20),
      Text('模块', style: Theme.of(context).textTheme.titleLarge),
      Wrap(
          spacing: 12,
          runSpacing: 8,
          children: modules
              .map((m) => Text(m,
                  style:
                      const TextStyle(fontFamily: 'monospace', fontSize: 12)))
              .toList()),
      if (missing.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('待补全能力', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        _missingCapabilitiesTable(missing),
      ],
      if (moduleDetails.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('已选模块实现', style: Theme.of(context).textTheme.titleLarge),
        ...moduleDetails.map(_planModuleDetail),
      ],
      if (warnings.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('注意事项', style: Theme.of(context).textTheme.titleLarge),
        ...warnings.map((value) => ListTile(
            leading: const Icon(Icons.info_outline), title: Text(value))),
      ],
      if (gaps.isNotEmpty) ...[
        const SizedBox(height: 20),
        Text('缺陷与阻塞', style: Theme.of(context).textTheme.titleLarge),
        ...gaps.map((value) => ListTile(
            leading: const Icon(Icons.warning_amber_outlined),
            title: Text(value))),
      ],
      const SizedBox(height: 20),
      SelectableText('命令：${currentPlan['command']}'),
      if (taskSnapshot != null) _taskView(),
      const SizedBox(height: 24),
      _planActions(currentPlan),
    ]);
  }

  Widget _planActions(Map<String, dynamic> currentPlan) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilledButton.icon(
          onPressed: currentPlan['generationAllowed'] == true &&
                  !generating &&
                  taskSnapshot?['state'] != 'SUCCEEDED'
              ? generate
              : null,
          icon: generating
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.rocket_launch_outlined),
          label: Text(generating ? '正在生成' : '生成项目'),
        ),
        TextButton.icon(
            onPressed: generating
                ? null
                : () => setState(() {
                      plan = null;
                      taskSnapshot = null;
                      error = null;
                    }),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('返回修改选择')),
      ]);

  Widget _missingCapabilitiesTable(List<Map<String, dynamic>> missing) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 20,
          horizontalMargin: 12,
          headingRowHeight: 34,
          dataRowMinHeight: 42,
          dataRowMaxHeight: 120,
          columns: const [
            DataColumn(label: Text('模块')),
            DataColumn(label: Text('缺少实现')),
            DataColumn(label: Text('状态')),
            DataColumn(label: Text('原因 / 范围')),
            DataColumn(label: Text('建议补全')),
          ],
          rows: missing
              .map((item) => DataRow(cells: [
                    DataCell(SizedBox(
                        width: 100,
                        child: Text(item['module'] as String? ?? ''))),
                    DataCell(SizedBox(
                        width: 180,
                        child: Text(item['capability'] as String? ?? ''))),
                    DataCell(wizardStatusBadge(
                        item['status'] as String? ?? 'UNAVAILABLE')),
                    DataCell(SizedBox(
                        width: 300,
                        child: Text('${item['reason']}\n${item['scope']}',
                            style: const TextStyle(fontSize: 12)))),
                    DataCell(SizedBox(
                        width: 200,
                        child: Text(
                            (item['suggestedModules'] as List<dynamic>? ??
                                    const [])
                                .join(', ')))),
                  ]))
              .toList(),
        ),
      );

  Widget _planModuleDetail(Map<String, dynamic> module) {
    final detail = module['detail'] as Map<String, dynamic>?;
    final gaps = (module['gaps'] as List<dynamic>? ?? const []).cast<String>();
    final warnings =
        (module['warnings'] as List<dynamic>? ?? const []).cast<String>();
    final key = 'plan:${module['id']}';
    final expanded = expandedOptionKey == key;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(
          contentPadding: EdgeInsets.zero,
          leading: wizardStatusBadge(module['status'] as String? ?? 'UNKNOWN'),
          title: Text(
              '${module['label'] ?? module['id']} · ${module['selection'] ?? ''}'),
          trailing: Icon(expanded ? Icons.remove : Icons.add),
          onTap: () =>
              setState(() => expandedOptionKey = expanded ? null : key)),
      if (expanded)
        Padding(
            padding: const EdgeInsets.all(12),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              WizardDetailView(detail),
              ...gaps.map((v) => Text('阻塞：$v')),
              ...warnings.map((v) => Text('提示：$v'))
            ])),
      const Divider(height: 1)
    ]);
  }

  Widget _taskView() {
    final task = taskSnapshot!;
    final logs = (task['logs'] as List<dynamic>? ?? const []).cast<String>();
    final state = task['state'] as String? ?? 'QUEUED';
    final progress = ((task['progress'] as num?)?.toDouble() ?? 0) / 100;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('生成任务：$state · ${task['message'] ?? ''}',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        LinearProgressIndicator(
            value: state == 'SUCCEEDED' || state == 'FAILED' ? 1 : progress),
        if (task['result'] is String &&
            (task['result'] as String).isNotEmpty) ...[
          const SizedBox(height: 8),
          SelectableText('输出目录：${task['result']}'),
        ],
        if (error != null || state == 'FAILED')
          TextButton.icon(
              onPressed: generating ? null : retryTaskPolling,
              icon: const Icon(Icons.refresh),
              label: const Text('重新查询任务')),
        if (logs.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(logs.reversed.take(8).toList().reversed.join('\n'),
              maxLines: 10, overflow: TextOverflow.ellipsis),
        ],
      ]),
    );
  }

  Widget _inlineError() => Material(
        color: Theme.of(context).colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            Expanded(child: Text(error!)),
            IconButton(
                onPressed: () => setState(() => error = null),
                icon: const Icon(Icons.close),
                tooltip: '关闭错误提示')
          ]),
        ),
      );

  Widget _errorView() =>
      Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.cloud_off_outlined, size: 48),
        const SizedBox(height: 16),
        Text(error ?? '无法读取向导服务配置'),
        const SizedBox(height: 8),
        SelectableText(serviceUrl),
        const SizedBox(height: 16),
        Wrap(spacing: 8, children: [
          FilledButton.icon(
              onPressed: loadingSchema ? null : loadSchema,
              icon: const Icon(Icons.refresh),
              label: const Text('重试连接')),
          OutlinedButton.icon(
              onPressed: _configureService,
              icon: const Icon(Icons.settings_outlined),
              label: const Text('配置地址')),
        ]),
      ]);
}
