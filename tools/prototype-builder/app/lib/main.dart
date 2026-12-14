import 'service_configuration_editor.dart';
import 'service_container_editor.dart';
import 'service_source_review_dialog.dart';
import 'dart:io' show FileSystemException;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'architecture_board.dart';
import 'architecture_board_model.dart';
import 'architecture_overview.dart';
import 'blueprint_editing.dart';
import 'blueprint_file_actions.dart';
import 'catalog_step.dart';
import 'composition_review_step.dart';
import 'draft_picker.dart';
import 'draft_session.dart';
import 'generation_outcome.dart';
import 'overview_panel.dart';
import 'project_requirements_step.dart';
import 'quick_start_runtime_draft_dialog.dart';
import 'scenario_catalog_step.dart';
import 'workflow_chrome.dart';
import 'workbench_appearance.dart';
import 'workbench_generation_defaults.dart';
import 'workflow.dart';
import 'workflow_detail_sections.dart';
import 'service_workflow_stage.dart';
import 'requirement_issue_navigation.dart';
import 'document_http_configuration_editor.dart';

export 'workflow.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final location = BlueprintFileActions.currentUserRoot();
  final preferences = WorkbenchAppearanceStore(location);
  final defaults = WorkbenchGenerationDefaultsStore(location);
  runApp(
    PrototypeBuilderApp(
      appearanceStore: preferences,
      initialAppearance: await preferences.load(),
      generationDefaultsStore: defaults,
      initialGenerationDefaults: await defaults.load(),
    ),
  );
}

class PrototypeBuilderApp extends StatefulWidget {
  final WorkbenchAppearanceStore? appearanceStore;
  final ThemeMode initialAppearance;
  final WorkbenchGenerationDefaultsStore? generationDefaultsStore;
  final GenerationDefaultScheme? initialGenerationDefaults;
  final BlueprintFileActions? fileActions;
  final GeneratePlanOnlyProjectUseCase? planOnlyGenerator;
  final RepositoryGenerationService? repositoryGenerator;
  final RepositoryGenerationService? repositoryRegenerator;

  const PrototypeBuilderApp({
    super.key,
    this.fileActions,
    this.appearanceStore,
    this.initialAppearance = ThemeMode.system,
    this.generationDefaultsStore,
    this.initialGenerationDefaults,
    this.planOnlyGenerator,
    this.repositoryGenerator,
    this.repositoryRegenerator,
  });

  @override
  State<PrototypeBuilderApp> createState() => _PrototypeBuilderAppState();
}

class _PrototypeBuilderAppState extends State<PrototypeBuilderApp> {
  static final _light = buildWorkbenchTheme(Brightness.light);
  static final _dark = buildWorkbenchTheme(Brightness.dark);
  final _messages = GlobalKey<ScaffoldMessengerState>();
  late final BlueprintFileActions _files =
      widget.fileActions ?? BlueprintFileActions.forCurrentUser();
  late ThemeMode _appearance = widget.initialAppearance;
  Future<void> _saveQueue = Future.value();

  void _setAppearance(ThemeMode mode) {
    if (_appearance == mode) return;
    setState(() => _appearance = mode);
    final store = widget.appearanceStore;
    if (store == null) return;
    _saveQueue = _saveQueue.then((_) async {
      try {
        await store.save(mode);
      } on Object {
        if (mounted) {
          _messages.currentState?.showSnackBar(
            const SnackBar(content: Text('无法保存本机外观设置。')),
          );
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'zeroServer 服务端原型工作台',
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: _light,
      darkTheme: _dark,
      themeMode: _appearance,
      scaffoldMessengerKey: _messages,
      home: PrototypeWorkbench(
        fileActions: _files,
        appearance: _appearance,
        onAppearanceChanged: _setAppearance,
        flushAppearance: () => _saveQueue,
        generationDefaultsStore: widget.generationDefaultsStore,
        initialGenerationDefaults: widget.initialGenerationDefaults,
        planOnlyGenerator: widget.planOnlyGenerator,
        repositoryGenerator: widget.repositoryGenerator,
        repositoryRegenerator: widget.repositoryRegenerator,
      ),
    );
  }
}

class PrototypeWorkbench extends StatefulWidget {
  final ThemeMode appearance;
  final ValueChanged<ThemeMode>? onAppearanceChanged;
  final Future<void> Function()? flushAppearance;
  final WorkbenchGenerationDefaultsStore? generationDefaultsStore;
  final GenerationDefaultScheme? initialGenerationDefaults;
  final BlueprintFileActions fileActions;
  final GeneratePlanOnlyProjectUseCase? planOnlyGenerator;
  final RepositoryGenerationService? repositoryGenerator;
  final RepositoryGenerationService? repositoryRegenerator;

  const PrototypeWorkbench({
    super.key,
    required this.fileActions,
    this.appearance = ThemeMode.system,
    this.onAppearanceChanged,
    this.flushAppearance,
    this.generationDefaultsStore,
    this.initialGenerationDefaults,
    this.planOnlyGenerator,
    this.repositoryGenerator,
    this.repositoryRegenerator,
  });

  @override
  State<PrototypeWorkbench> createState() => _PrototypeWorkbenchState();
}

class _PrototypeWorkbenchState extends State<PrototypeWorkbench> {
  final _composer = const PrototypeComposer();
  final _catalog = builtInCatalog();
  final _readinessUseCase = const GenerationReadinessUseCase();
  final _starter = const ArchitectureStarterUseCase();
  final _quickStartRuntime = const QuickStartRuntimeDraft();
  final _scenarioPresets = const ScenarioPresetUseCase();
  final _roomLifecycle = const RoomLifecycleRequirementUseCase();
  final _identityAccess = const IdentityAccessRequirementUseCase();
  final _scrollController = ScrollController();
  late GenerationDefaultScheme _generationDefaults =
      widget.initialGenerationDefaults ?? GenerationDefaultScheme.fromOverrides(const {});

  late BlueprintDocument _blueprint;
  Map<String, dynamic> _editorView = const {};
  final _boardHistory = BoardHistory();
  var _boardKey = GlobalKey<ArchitectureBoardState>();
  bool _expandedNavigation = false;
  bool _boardVisible = false;
  bool _boardOpened = false;
  bool _boardPreferred = false;
  BoardTarget? _boardFocus;
  double? _reviewReturnOffset;
  BlueprintDocument? _evaluatedBlueprint;
  late CompositionEvaluation _cachedEvaluation;
  GenerationReadiness? _cachedReadiness;
  ServiceAssemblyPlan? _cachedServiceAssembly;
  late final TextEditingController _nameController;
  late final TextEditingController _descriptionController;
  late final AppLifecycleListener _lifecycle;
  late final RepositoryGenerationService _generator;
  late final RepositoryGenerationService _regenerator;
  late final GeneratePlanOnlyProjectUseCase _planOnlyGenerator;

  int _step = 0;
  String? _detailId;
  String? _selectedServiceId;
  final _userDataRepairKey = GlobalKey(debugLabel: 'user-data-repair');
  Diagnostic? _configurationIssue;
  int _configurationNavigationRequest = 0;
  final _requirementSectionKey = GlobalKey(debugLabel: 'requirements-section');
  final _requirementTargetKey = GlobalKey(debugLabel: 'requirement-target');
  RequirementIssueNavigation? _requirementNavigation;
  BlueprintDocument? _requirementNavigationBlueprint;
  int _requirementNavigationRequest = 0;
  bool _generating = false;
  String _generationActivity = '正在生成…';
  GenerationOutcome? _lastGenerationOutcome;
  GenerationAttempt? _lastGenerationAttempt;
  GenerationDirectories? _lastProjectDirectories;
  String? _reviewedDesignSignature;
  String? _reviewedSourceDirectory;
  bool _handlingBlueprintFile = false;
  bool _hasRecoverableDrafts = false;
  bool get _fileActionActive =>
      _generating || _handlingBlueprintFile || _draft.saving;
  final _draft = DraftSession();
  String get _fileSignature =>
      _draft.current(_blueprint, _editorView, () => _fileBlueprint);
  bool get _dirty => _draft.dirty(_fileSignature);
  String? _freshDraftId;
  bool _quickStartVisible = true;
  QuickStartRequest _quickStartDraft = const QuickStartRequest(
    archetype: GameArchetype.turnBasedRoom,
    scale: ArchitectureScale.singleRegion,
    includePersistence: true,
    includeObservability: true,
  );

  @override
  void initState() {
    super.initState();
    _generator = widget.repositoryGenerator ?? RepositoryGenerationService();
    _regenerator =
        widget.repositoryRegenerator ??
        RepositoryGenerationService(
          writer: SafeProjectWriter(requireExistingProject: true),
        );
    _planOnlyGenerator =
        widget.planOnlyGenerator ??
        GeneratePlanOnlyProjectUseCase(
          renderer: const PlanOnlyProjectRenderer(),
          writer: SafeProjectWriter(),
          composer: _composer,
        );
    _blueprint = _newDraft('新的游戏原型');
    _draft.open(_blueprint, '新设计');
    _nameController = TextEditingController(text: _blueprint.project.name);
    _descriptionController = TextEditingController();
    _lifecycle = AppLifecycleListener(onExitRequested: _requestExit);
    _refreshDraftAvailability();
  }

  BlueprintDocument _newDraft(String name) {
    final id = newDraftProjectId();
    _freshDraftId = id;
    return _generationDefaults.install(BlueprintDocument(project: ProjectSpec(id: id, name: name)));
  }

  Future<void> _openGenerationDefaults() async {
    if (_fileActionActive) return;
    final choice = await editWorkbenchGenerationDefaults(context, _generationDefaults);
    if (choice == null || !mounted || _fileActionActive) return;
    if (!choice.apply) {
      _handlingBlueprintFile = true;
      try {
        await widget.generationDefaultsStore?.save(choice.scheme);
        if (!mounted) return;
        _generationDefaults = choice.scheme;
        _notify('默认方案已保存，从下一份新蓝图起使用。');
      } on FileSystemException {
        if (mounted) _notify('无法保存默认方案，请检查本机设置目录。');
      } finally {
        _handlingBlueprintFile = false;
      }
      return;
    }
    if (_hasUncommittedBoardChanges) {
      _notify('请先保存或放弃当前属性输入，再预览默认方案。');
      return;
    }
    final preview = const GenerationDefaultEditing().preview(_blueprint, choice.scheme);
    if (!await confirmGenerationDefaultImpact(context, preview) || !mounted || _fileActionActive) return;
    try {
      final next = preview.apply(_blueprint);
      _recordBoardChange((blueprint: next, view: _editorView));
      _notify('已应用默认方案。可在画板撤销此变更。');
    } on FormatException catch (failure) {
      _notify(failure.message);
    }
  }

  BlueprintDocument _withBoardSchema(BlueprintDocument draft) => BlueprintDocument.fromJson({
    ...draft.toJson(), 'schemaVersion': ModuleInstanceSpec.schemaVersion,
  });

  bool get _isFreshBlankDraft =>
      _freshDraftId == _blueprint.project.id && !_hasDraftStructure;

  BlueprintDocument _preserveGenerationDefaults(BlueprintDocument prior, BlueprintDocument next) {
    const key = GenerationDefaultScheme.extensionKey;
    if (!prior.extensions.containsKey(key)) return next;
    return BlueprintEditing.copy(next, extensions: {...next.extensions, key: prior.extensions[key]});
  }

  Future<void> _openContainerDeployment() async {
    if (_fileActionActive || !await _confirmStagedBoardChange() || !mounted) return;
    final base = _blueprint;
    final next = await editContainerDeployment(context, base, _serviceAssembly());
    if (!mounted || _fileActionActive || next == null || !identical(base, _blueprint)) return;
    _recordBoardChange((blueprint: next, view: _editorView));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _nameController.dispose();
    _descriptionController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<AppExitResponse> _requestExit() async {
    if (_fileActionActive ||
        _draft.leaving ||
        ModalRoute.of(context)?.isCurrent == false) {
      return AppExitResponse.cancel;
    }
    _draft.leaving = true;
    try {
      if (!await _confirmBlueprintReplacement(exit: true) || !mounted) {
        return AppExitResponse.cancel;
      }
      final leaving = _fileSignature;
      await widget.flushAppearance?.call();
      if (!mounted ||
          _fileActionActive ||
          leaving != _fileSignature ||
          _hasUncommittedBoardChanges) {
        return AppExitResponse.cancel;
      }
      return AppExitResponse.exit;
    } on Object catch (failure) {
      if (mounted) _notify('退出前保存失败：${_errorText(failure)}');
      return AppExitResponse.cancel;
    } finally {
      _draft.leaving = false;
    }
  }

  CompositionEvaluation get _evaluation {
    if (!identical(_evaluatedBlueprint, _blueprint)) {
      _cachedEvaluation = _composer.evaluate(
        CompositionInput(blueprint: _blueprint, catalog: _catalog),
      );
      _evaluatedBlueprint = _blueprint;
      _cachedReadiness = null;
      _cachedServiceAssembly = null;
    }
    return _cachedEvaluation;
  }

  CompositionPlan get _plan => _evaluation.plan;

  GenerationReadiness get _readiness {
    final evaluation = _evaluation;
    return _cachedReadiness ??= _readinessUseCase.checkEvaluation(evaluation);
  }

  ServiceAssemblyPlan _serviceAssembly() {
    // 组合、准入与编辑预览都取自当前已保存的蓝图快照。
    final evaluation = _evaluation;
    return evaluation.serviceAssembly ??
        (_cachedServiceAssembly ??= ServiceAssemblyPlan.resolve(evaluation.blueprint));
  }

  void _afterBoardEdits(VoidCallback action) {
    final board = _boardKey.currentState;
    if (board != null) {
      board.afterDiscard(action);
    } else {
      action();
    }
  }

  BoardSnapshot get _boardSnapshot =>
      (blueprint: _blueprint, view: _editorView);

  BlueprintDocument get _fileBlueprint => _editorView.isEmpty
      ? _blueprint
      : BlueprintEditing.copy(_blueprint, editorView: _editorView);

  bool get _hasUncommittedBoardChanges =>
      _boardKey.currentState?.hasUncommittedChanges == true;

  Future<bool> _confirmStagedBoardChange() async =>
      await _boardKey.currentState?.confirmLeave() ?? true;

  String get _designSignature => _draft.designSignature(_blueprint);
  ServiceSourceState get _sourceState => _readiness.sourceState(
    _blueprint,
    matchesReview: _reviewedDesignSignature == null
        ? null
        : _reviewedDesignSignature == _designSignature,
  );

  bool get _sourceReviewRequired => _sourceState.requiresReview;

  bool _canWriteBlueprint() {
    final board = _boardKey.currentState;
    if (board == null || board.canWriteBlueprint()) {
      return true;
    }
    if (!_boardVisible || !board.hasUncommittedRelationship) {
      _notify('请在画板应用或放弃当前属性修改，再保存草稿或导出蓝图。');
    } else {
      ScaffoldMessenger.of(context).removeCurrentSnackBar();
    }
    return false;
  }

  void _openBoard({BoardTarget? focus}) {
    if (_generating) return;
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    setState(() {
      // 只选择本次新建、尚未保存或建模的画板格式。已打开的草稿走自身版本。
      if (_isFreshBlankDraft) {
        final clean = !_dirty;
        if (_boardHistory.canUndo) {
          final upgraded = _boardHistory.rebase(
            _boardSnapshot,
            (snapshot) => (
              blueprint: _withBoardSchema(snapshot.blueprint),
              view: snapshot.view,
            ),
          );
          _blueprint = upgraded.blueprint;
        } else {
          _blueprint = _withBoardSchema(
            _generationDefaults.install(_blueprint),
          );
        }
        if (clean) _draft.open(_blueprint, '新设计');
      }
      _freshDraftId = null;
      _boardHistory.synchronize(_boardSnapshot);
      _clearRequirementNavigation();
      _boardVisible = true;
      _boardPreferred = true;
      _boardFocus =
          focus ??
          (_boardOpened || _selectedServiceId == null
              ? null
              : boardTarget(BoardSection.service, _selectedServiceId));
      _boardOpened = true;
    });
  }

  void _toggleBoard() {
    if (_boardVisible) {
      setState(() {
        _boardVisible = false;
        _boardPreferred = false;
      });
    } else {
      _openBoard();
    }
  }

  void _recordBoardChange(BoardSnapshot snapshot) {
    _boardHistory.record(_boardSnapshot, snapshot);
    _applyBoardSnapshot(snapshot);
  }

  void _applyBoardSnapshot(BoardSnapshot? snapshot) {
    if (snapshot == null) return;
    setState(() {
      _blueprint = snapshot.blueprint;
      _editorView = snapshot.view;
      if (_blueprint.architecture.roles.isNotEmpty) _quickStartVisible = false;
    });
  }

  void _setProjectName(String value) {
    final trimmed = value.trim();
    setState(
      () => _blueprint = _copyBlueprint(
        _blueprint,
        project: ProjectSpec(
          id: _blueprint.project.id,
          name: trimmed.isEmpty ? '未命名原型' : trimmed,
          description: _blueprint.project.description,
          coordinates: _blueprint.project.coordinates,
          status: _blueprint.project.status,
        ),
      ),
    );
  }

  void _setDescription(String value) {
    setState(
      () => _blueprint = _copyBlueprint(
        _blueprint,
        requirements: RequirementGraph(
          rawDescription: value,
          nodes: _blueprint.requirements.nodes,
          edges: _blueprint.requirements.edges,
          acceptanceCases: _blueprint.requirements.acceptanceCases,
          openQuestionRefs: _blueprint.requirements.openQuestionRefs,
        ),
      ),
    );
  }

  void _setRequirements(RequirementGraph requirements) => setState(
    () => _blueprint = BlueprintEditing.copy(
      _blueprint,
      requirements: requirements,
    ),
  );

  void _setArchitecture(ArchitectureBlueprint architecture) => setState(
    () => _blueprint = BlueprintEditing.copy(
      _blueprint,
      architecture: architecture,
    ),
  );

  void _setConfiguration(List<ConfigValue> configuration) => setState(
    () => _blueprint = BlueprintEditing.copy(
      _blueprint,
      configuration: configuration,
    ),
  );

  void _setArtifacts(List<ArtifactSource> artifacts) => setState(
    () => _blueprint = BlueprintEditing.copy(_blueprint, artifacts: artifacts),
  );

  void _setRepositories(List<RepositorySpec> repositories) => setState(
    () => _blueprint = BlueprintEditing.copy(
      _blueprint,
      repositories: repositories,
    ),
  );

  void _applyScenario(String recipeId) => setState(
    () => _blueprint = _scenarioPresets.apply(
      blueprint: _blueprint,
      catalog: _catalog,
      recipeId: recipeId,
    ),
  );

  void _removeScenario(String recipeId) => setState(
    () => _blueprint = _scenarioPresets.remove(
      blueprint: _blueprint,
      recipeId: recipeId,
    ),
  );

  void _addRoomLifecycleRequirement() =>
      setState(() => _blueprint = _roomLifecycle.addTo(_blueprint));

  void _addIdentityAccessRequirement() => setState(() {
    final withRoom = _roomLifecycle.addTo(_blueprint);
    _blueprint = _identityAccess.addTo(withRoom);
  });

  void _applyNetworkProbe(List<String> transports) {
    try {
      final next = const NetworkProbeRequirementUseCase().apply(
        _blueprint,
        transports,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyMonitor(MonitorSchema schema) {
    try {
      final next = const MonitorRequirementUseCase().apply(_blueprint, schema);
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyGmMaintenance(GmMaintenanceSchema schema) {
    try {
      final next = const GmMaintenanceRequirementUseCase().apply(
        _blueprint,
        schema,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyConfigMonitor(
    String profile,
    ConfigCsvSchema config,
    MonitorSchema monitor,
  ) {
    try {
      final next = switchConfigMonitor(_blueprint, profile, config, monitor);
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyConfigOperations(
    ConfigCsvSchema config,
    LocalOperationsSchema operations,
  ) {
    try {
      final next = const ConfigOperationsRequirementUseCase().apply(
        _blueprint,
        config,
        operations,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyLocalOperations(LocalOperationsSchema schema) {
    try {
      final next = const LocalOperationsRequirementUseCase().apply(
        _blueprint,
        schema,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyConfigCsv(ConfigCsvSchema schema) {
    try {
      final next = const ConfigCsvRequirementUseCase().apply(
        _blueprint,
        schema,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyRpcQuery() {
    try {
      final next = const RpcQueryRequirementUseCase().apply(_blueprint);
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkPostgresqlConfigMonitor(
    List<String> transports,
    ConfigCsvSchema schema,
    MonitorSchema monitor,
  ) {
    try {
      final next = const NetworkPostgresqlConfigMonitorRequirementUseCase()
          .apply(_blueprint, transports, schema, monitor);
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkPostgresqlConfig(
    List<String> transports,
    ConfigCsvSchema schema,
  ) {
    try {
      final next = const NetworkPostgresqlConfigRequirementUseCase().apply(
        _blueprint,
        transports,
        schema,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkRpcMonitor(List<String> transports, MonitorSchema schema) {
    try {
      final next = const NetworkRpcMonitorRequirementUseCase().apply(
        _blueprint,
        transports,
        schema,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkRpcConfigMonitor(
    List<String> transports,
    ConfigCsvSchema schema,
    MonitorSchema monitor,
  ) {
    try {
      final next = const NetworkRpcConfigMonitorRequirementUseCase().apply(
        _blueprint,
        transports,
        schema,
        monitor,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkRpcConfig(List<String> transports, ConfigCsvSchema schema) {
    try {
      final next = const NetworkRpcConfigRequirementUseCase().apply(
        _blueprint,
        transports,
        schema,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkConfig(List<String> transports, ConfigCsvSchema schema) {
    try {
      final next = const NetworkConfigRequirementUseCase().apply(
        _blueprint,
        transports,
        schema,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkPostgresqlMonitor(List<String> transports) {
    try {
      final next = const NetworkPostgresqlMonitorRequirementUseCase().apply(
        _blueprint,
        transports,
        usesNetworkPostgresqlMonitor(_blueprint)
            ? NetworkPostgresqlMonitorPlan.resolve(_blueprint).monitor ??
                  MonitorSchema.parse('{}')
            : MonitorSchema.parse('{}'),
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkMongoData(List<String> transports) {
    try {
      final next = const NetworkMongoDataRequirementUseCase().apply(
        _blueprint,
        transports,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkPostgresqlData(List<String> transports) {
    try {
      final next = const NetworkPostgresqlDataRequirementUseCase().apply(
        _blueprint,
        transports,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkRpcQuery(List<String> transports) {
    try {
      final next = const NetworkRpcQueryRequirementUseCase().apply(
        _blueprint,
        transports,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkMemoryData(List<String> transports) {
    try {
      final next = const NetworkMemoryDataRequirementUseCase().apply(
        _blueprint,
        transports,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyNetworkMonitor(List<String> transports) {
    try {
      final next = const NetworkMonitorRequirementUseCase().apply(
        _blueprint,
        transports,
        MonitorSchema.parse('{}'),
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyRpcMonitor() {
    try {
      final next = const RpcMonitorRequirementUseCase().apply(
        _blueprint,
        MonitorSchema.parse('{}'),
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _applyOwnerState(bool nacos) {
    try {
      final next = const OwnerStateRequirementUseCase().apply(
        _blueprint,
        nacos: nacos,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  void _addAccountAccessRequirement() {
    try {
      final next = const AccountAccessRequirementUseCase().addTo(
        _roomLifecycle.addTo(_blueprint),
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  /// 先补齐账号与房间需求，再追加组合根、监控组件与启动配置表。
  void _addAccountRoomComposition(AccountRoomFeatures features) {
    try {
      final account = usesAccountRoomComposition(_blueprint)
          ? _blueprint
          : const AccountAccessRequirementUseCase().addTo(
              _roomLifecycle.addTo(_blueprint),
            );
      final next = const AccountRoomCompositionRequirementUseCase().configure(
        account,
        config: features.config,
        monitoring: features.monitoring,
      );
      setState(() => _blueprint = next);
    } on ProjectGenerationException catch (error) {
      _notify(error.message);
    }
  }

  bool get _hasDraftStructure =>
      _blueprint.requirements.nodes.isNotEmpty ||
      _blueprint.requirements.edges.isNotEmpty ||
      _blueprint.requirements.acceptanceCases.isNotEmpty ||
      _blueprint.requirements.openQuestionRefs.isNotEmpty ||
      _blueprint.architecture.allObjects.isNotEmpty ||
      _blueprint.architecture.ports.isNotEmpty ||
      _blueprint.architecture.moduleInstances.isNotEmpty ||
      _blueprint.selections.isNotEmpty ||
      _blueprint.configuration.isNotEmpty ||
      _blueprint.artifacts.isNotEmpty ||
      _blueprint.repositories.isNotEmpty ||
      _blueprint.contracts.isNotEmpty ||
      _blueprint.bindings.isNotEmpty ||
      _blueprint.openQuestions.isNotEmpty ||
      _blueprint.decisions.isNotEmpty ||
      _blueprint.extensions.keys.any((key) => key != GenerationDefaultScheme.extensionKey);

  Future<void> _applyQuickStart(QuickStartRequest request) async {
    if (_fileActionActive) {
      _notify('生成任务进行中，完成后再修改草案。');
      return;
    }
    _quickStartDraft = request;
    if (!await _confirmStagedBoardChange() || !mounted) return;
    if (_hasDraftStructure) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('替换当前架构草案？'),
          content: const Text(
            '当前草案已经有需求、架构对象、配置或来源声明。快速开局会替换这些内容，'
            '项目名称与原始需求描述会保留。需要保留现有内容时，请先导出蓝图。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            if (_dirty)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('保存后替换'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('替换并生成'),
            ),
          ],
        ),
      );
      if (confirmed == null || !mounted) return;
      if (!confirmed && !await _persistDraft()) return;
      if (!mounted) return;
    }
    final merged = request.copyWith(
      projectName: _nameController.text.trim().isEmpty
          ? null
          : _nameController.text.trim(),
      description: _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim(),
    );
    final draft = _starter.apply(
      blueprint: _blueprint,
      catalog: _catalog,
      request: merged,
    );
    final next = _isFreshBlankDraft && !_boardHistory.canUndo
        ? _generationDefaults.install(draft)
        : _preserveGenerationDefaults(_blueprint, draft);
    setState(() {
      _lastProjectDirectories = null;
      _blueprint = next;
      _editorView = const {};
      _boardVisible = false;
      _nameController.text = next.project.name;
      _descriptionController.text = next.requirements.rawDescription;
      _step = 0;
      _quickStartVisible = false;
      _clearRequirementNavigation();
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    if (!mounted) return;
    _notify('已生成架构草案；所有对象和选择保持待确认，可在原步骤逐项修改。');
    await _openArchitectureOverview();
  }

  void _openQuickStart() {
    setState(() {
      _clearRequirementNavigation();
      _boardVisible = false;
      _step = 0;
      _quickStartVisible = true;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _startBlank() async {
    if (_fileActionActive) return;
    if (_hasDraftStructure) {
      if (!await _confirmBlueprintReplacement() || !mounted) return;
      final draft = _newDraft('新的游戏原型');
      _installBlueprint(draft, origin: '新设计');
      _freshDraftId = draft.project.id;
    }
    _openBoard();
  }

  Future<void> _applyRuntimeStarter(
    BlueprintDocument prepared, {
    required bool replace,
  }) async {
    if (_fileActionActive) return;
    final existing = _hasDraftStructure;
    _handlingBlueprintFile = true;
    try {
      if (existing && replace) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('替换当前设计？'),
            content: const Text('示例将替换当前草稿的架构、配置、来源绑定及画板布局。项目名称和原始描述会保留。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('替换并打开画板'),
              ),
            ],
          ),
        );
        if (confirmed != true) return;
      }
      if (!mounted) return;
      if (existing && replace) {
        if (!await _confirmBlueprintReplacement() || !mounted) return;
      } else if (!await _confirmStagedBoardChange() || !mounted) {
        return;
      }
      final source = _blueprint;
      if (existing && !replace && _dirty && !await _persistDraft()) return;
      if (!mounted || !identical(source, _blueprint)) return;
      final project = source.project;
      final firstRole = prepared.architecture.roles.first.id;
      final firstCache = prepared.architecture.moduleInstances.firstOrNull;
      final draft = BlueprintEditing.copy(
        prepared,
        project: existing && !replace
            ? ProjectSpec(
                id: newDraftProjectId(),
                name: project.name,
                description: project.description,
                coordinates: project.coordinates,
                status: project.status,
              )
            : project,
        requirements: RequirementGraph(
          rawDescription: source.requirements.rawDescription,
        ),
        editorView: firstCache == null
            ? null
            : BoardLayout({}, expandedServices: {firstRole}).write({}),
      );
      _lastGenerationOutcome = null;
      _lastGenerationAttempt = null;
      final withDefaults = existing && replace
          ? _preserveGenerationDefaults(source, draft)
          : _generationDefaults.install(draft);
      _installBlueprint(withDefaults, markSaved: false);
      _openBoard(
        focus: firstCache == null
            ? boardTarget(BoardSection.service, firstRole)
            : boardTarget(BoardSection.module, firstCache.id),
      );
    } on Object catch (failure) {
      if (mounted) _notify('未能使用示例：${_errorText(failure)}');
    } finally {
      _handlingBlueprintFile = false;
    }
  }

  Future<void> _createQuickStartRuntimeDraft() async {
    if (_fileActionActive) return;
    final snapshot = _boardSnapshot;
    final source = _fileBlueprint;
    final roles = _quickStartRuntime.sourceRoles(source);
    if (roles.isEmpty) return;
    _handlingBlueprintFile = true;
    try {
      final roleId = await chooseQuickStartRuntimeRole(
        context,
        source: source,
        roles: roles,
      );
      if (roleId == null || !mounted) return;
      if (_generating || _boardSnapshot != snapshot) {
        _notify('当前规划已变化，请重新选择角色。');
        return;
      }
      final draft = _generationDefaults.install(_quickStartRuntime.create(
        source,
        roleId: roleId,
        newProjectId: newDraftProjectId(),
      ));
      final exported = await widget.fileActions.exportBlueprint(source, _plan);
      if (!mounted) return;
      if (!exported) {
        _notify('已取消导出，原规划继续打开。');
        return;
      }
      if (_generating || _boardSnapshot != snapshot) {
        _notify('原规划已导出，当前设计已变化，请重新选择角色。');
        return;
      }
      await widget.fileActions.saveDraft(draft);
      if (!mounted) return;
      if (_generating || _boardSnapshot != snapshot) {
        _notify('运行草稿已保存，可从“打开草稿”查看。当前设计继续打开。');
        return;
      }
      _lastGenerationOutcome = null;
      _lastGenerationAttempt = null;
      _installBlueprint(draft);
      _openBoard(focus: boardTarget(BoardSection.service, roleId));
      _notify('原规划已导出，运行草稿已保存。');
    } on Object catch (error) {
      if (mounted) _notify('创建运行草稿失败：${_errorText(error)}');
    } finally {
      _handlingBlueprintFile = false;
    }
  }

  Future<void> _restartQuickStart() async {
    if (_fileActionActive) {
      _notify('生成任务进行中，完成后再修改草案。');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重新快速开局？'),
        content: const Text(
          '这会清空当前架构对象、目录选择、配置初值和需求，然后回到快速开局。'
          '已保存到磁盘的草稿不会被删除；如果需要保留，请先导出蓝图。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('清空并重新开始'),
          ),
        ],
      ),
    );
    if (confirmed != true ||
        !mounted ||
        !await _confirmBlueprintReplacement() ||
        !mounted) {
      return;
    }
    final next = _newDraft(_blueprint.project.name);
    _boardVisible = false;
    _installBlueprint(next, origin: '新设计');
    _freshDraftId = next.project.id;
    _quickStartVisible = true;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    _notify('已清空当前草案；请在“快速开局”中选择新的游戏形态。');
  }

  Future<void> _openArchitectureOverview() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => ArchitectureOverviewDialog(
        blueprint: _blueprint,
        plan: _plan,
        readiness: _readiness,
        catalog: _catalog,
        onOpenStep: (stepId) {
          Navigator.of(dialogContext).pop();
          _afterBoardEdits(() => _openStep(stepId));
        },
        onOpenReview: () {
          Navigator.of(dialogContext).pop();
          _afterBoardEdits(() => _goToStepIndex(workflowStepIndex('review')));
        },
      ),
    );
  }

  void _goToStepIndex(int index, {String? detailId}) {
    final target = index.clamp(0, workflowSteps.length - 1);
    if (target == _step &&
        detailId == _detailId &&
        _requirementNavigation == null &&
        _configurationIssue == null &&
        !_boardVisible) {
      return;
    }
    final reviewOffset = workflowSteps[target].id == 'review'
        ? _reviewReturnOffset
        : null;
    setState(() {
      _clearRequirementNavigation();
      _configurationIssue = null;
      _boardVisible = false;
      _boardFocus = null;
      _step = target;
      _detailId = detailId;
      if (reviewOffset != null) _reviewReturnOffset = null;
    });
    if (reviewOffset != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _boardVisible ||
            !_scrollController.hasClients ||
            workflowSteps[_step].id != 'review') {
          return;
        }
        final position = _scrollController.position;
        position.jumpTo(reviewOffset.clamp(0.0, position.maxScrollExtent));
      });
    } else if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _openStep(String stepId) {
    final index = workflowStepIndex(stepId);
    if (index < 0) return;
    _goToStepIndex(index, detailId: stepId);
  }

  void _rememberReviewPosition() {
    if (!_boardVisible &&
        workflowSteps[_step].id == 'review' &&
        _scrollController.hasClients) {
      _reviewReturnOffset = _scrollController.offset;
    }
  }

  void _clearRequirementNavigation() {
    _requirementNavigationRequest++;
    _requirementNavigation = null;
    _requirementNavigationBlueprint = null;
  }

  void _openReviewIssue(GenerationReadinessIssue issue) {
    _rememberReviewPosition();
    if (issue.requirementId != null ||
        (issue.diagnostic != null &&
            isTextRequirementDiagnostic(issue.diagnostic!)) ||
        (issue.diagnostic == null &&
            const {
              GenerationReadinessArea.requirementCoverage,
              GenerationReadinessArea.decision,
              GenerationReadinessArea.owner,
              GenerationReadinessArea.acceptance,
            }.contains(issue.area))) {
      _openRequirementTarget(
        RequirementIssueNavigation.resolve(
          _blueprint.requirements,
          requirementId: issue.requirementId,
          diagnostic: issue.diagnostic,
          message: issue.message,
        ),
      );
    } else if (issue.diagnostic case final diagnostic?) {
      _openReviewDiagnostic(diagnostic);
    } else {
      _openStep(reviewIssueStep(issue));
    }
  }

  void _openReviewDiagnostic(Diagnostic diagnostic) {
    _rememberReviewPosition();
    if (isTextRequirementDiagnostic(diagnostic)) {
      _openRequirementTarget(
        RequirementIssueNavigation.resolve(
          _blueprint.requirements,
          diagnostic: diagnostic,
        ),
      );
      return;
    }
    if (_boardPreferred) {
      final target = locateBoardDiagnostic(_blueprint, diagnostic);
      if (target != null) {
        _openBoard(focus: target);
        return;
      }
    }
    if (diagnostic.code ==
        ServiceAssemblyPlan.missingUserDataDomainDiagnosticCode) {
      _openUserDataRepair(diagnostic);
      return;
    }
    _openStep(reviewDiagnosticStep(diagnostic) ?? 'review');
    if (diagnostic.path.startsWith('configuration.runtime.')) {
      setState(() {
        _configurationIssue = diagnostic;
        _configurationNavigationRequest++;
      });
    }
  }

  void _openUserDataRepair(Diagnostic diagnostic) {
    _openStep('capabilities');
    final roleId = locateBoardDiagnostic(_blueprint, diagnostic)?.id;
    if (roleId == null) return;
    final blueprint = _blueprint;
    setState(() => _selectedServiceId = roleId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(blueprint, _blueprint) ||
          _boardVisible ||
          _step != workflowStepIndex('capabilities') ||
          _selectedServiceId != roleId) {
        return;
      }
      final target = _userDataRepairKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.15,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _openRequirementById(String id) {
    _rememberReviewPosition();
    _openRequirementTarget(
      RequirementIssueNavigation.resolve(
        _blueprint.requirements,
        requirementId: id,
      ),
    );
  }

  void _openRequirementTarget(RequirementIssueNavigation destination) {
    _openStep('requirements');
    final blueprint = _blueprint;
    setState(() {
      _requirementNavigation = destination;
      _requirementNavigationBlueprint = blueprint;
    });
    final request = ++_requirementNavigationRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          request != _requirementNavigationRequest ||
          !identical(blueprint, _blueprint) ||
          _step != workflowStepIndex('requirements')) {
        return;
      }
      final id = destination.requirementId;
      final unique =
          id != null &&
          _blueprint.requirements.nodes.where((node) => node.id == id).length ==
              1;
      final target = unique ? _requirementTargetKey.currentContext : null;
      final anchor = target ?? _requirementSectionKey.currentContext;
      if (anchor != null) {
        Scrollable.ensureVisible(
          anchor,
          alignment: 0.1,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _recordGenerationAttempt({
    required BlueprintDocument blueprint,
    required bool planOnly,
    required GenerationAttemptPhase phase,
    String? repository,
    String? outputDirectory,
    Object? error,
  }) {
    if (!mounted) return;
    final success = _lastGenerationOutcome;
    final attempt = GenerationAttempt(
      blueprint: blueprint,
      cancelled: error == null,
      planOnly: planOnly,
      phase: phase,
      occurredAt: DateTime.now(),
      repositoryDirectory: repository,
      outputDirectory: outputDirectory,
      error: error,
      knownGeneratedFiles: [
        ...?success?.created,
        ...?success?.updated,
        ...?success?.unchanged,
        ...?success?.removed,
      ],
    );
    setState(() => _lastGenerationAttempt = attempt);
    _notify('${attempt.title}：${attempt.message}');
  }

  Future<void> _reviewServiceSource() async {
    if (_fileActionActive) return;
    final original = _blueprint;
    setState(() {
      _generating = true;
      _generationActivity = '正在核对来源…';
    });
    try {
      final repository = await widget.fileActions.chooseRepositoryDirectory();
      if (!mounted) return;
      if (repository == null || repository.trim().isEmpty) {
        _recordGenerationAttempt(
          blueprint: original,
          planOnly: false,
          phase: GenerationAttemptPhase.sourceSelection,
        );
        return;
      }
      final review = await _generator.reviewServiceSource(
        repositoryRoot: repository,
        blueprint: original,
        catalog: _catalog,
      );
      if (!mounted) return;
      if (!await confirmServiceSourceReview(context, review) || !mounted) {
        return;
      }
      final next = review.apply(_blueprint);
      setState(() {
        _blueprint = next;
        _reviewedDesignSignature = _draft.signature(next);
        _reviewedSourceDirectory = repository;
      });
      _notify('已更新当前设计的来源与绑定；尚未生成或运行工程。');
    } on ProjectGenerationException catch (failure) {
      _notify('来源重审未应用：${failure.safeSummary ?? failure.message}');
    } on Object {
      _notify('来源重审未应用：请核对源码目录及读取权限；原设计已保留。');
    } finally {
      if (mounted) {
        setState(() {
          _generating = false;
          _generationActivity = '正在生成…';
        });
      }
    }
  }

  Future<void> _generateProject({GenerationDirectories? previous}) async {
    if (_fileActionActive) return;
    if (previous != null && previous != _lastProjectDirectories) return;
    if (_sourceReviewRequired) {
      _notify('请先审查当前设计的实现来源。');
      return;
    }
    final blueprint = _blueprint;
    final readiness = _readiness;
    if (!readiness.ready) {
      _recordGenerationAttempt(
        blueprint: blueprint,
        planOnly: false,
        phase: GenerationAttemptPhase.review,
        error: ProjectGenerationException(
          readiness.blockers.first.message,
          readiness: readiness,
        ),
      );
      _openStep('review');
      return;
    }
    String? repository;
    String? outputDirectory;
    final reviewed = _reviewedSourceDirectory;
    var phase = previous == null && reviewed == null
        ? GenerationAttemptPhase.sourceSelection
        : previous == null
        ? GenerationAttemptPhase.outputSelection
        : GenerationAttemptPhase.generation;
    setState(() => _generating = true);
    try {
      repository =
          reviewed ??
          previous?.repository ??
          await widget.fileActions.chooseRepositoryDirectory();
      if (!mounted) return;
      if (repository == null || repository.trim().isEmpty) {
        _recordGenerationAttempt(
          blueprint: blueprint,
          planOnly: false,
          phase: phase,
        );
        return;
      }
      if (previous == null) phase = GenerationAttemptPhase.outputSelection;
      outputDirectory =
          previous?.output ?? await widget.fileActions.chooseOutputDirectory();
      if (!mounted) return;
      if (outputDirectory == null || outputDirectory.trim().isEmpty) {
        _recordGenerationAttempt(
          blueprint: blueprint,
          planOnly: false,
          phase: phase,
          repository: repository,
        );
        return;
      }
      phase = GenerationAttemptPhase.generation;
      final generator = previous == null ? _generator : _regenerator;
      if (ServiceAssemblyPlan.applies(blueprint)) {
        final preview = await generator.preview(
          repositoryRoot: repository,
          blueprint: blueprint,
          catalog: _catalog,
          outputDirectory: outputDirectory,
        );
        if (!mounted ||
            !await confirmProjectWrite(context, preview) ||
            !mounted) {
          return;
        }
        if (!identical(blueprint, _blueprint)) {
          _notify('设计已变化，请重新预览。');
          return;
        }
      }
      final report = await generator.generate(
        repositoryRoot: repository,
        blueprint: blueprint,
        catalog: _catalog,
        outputDirectory: outputDirectory,
      );
      if (!mounted) return;
      final outcome = GenerationOutcome(
        blueprint: blueprint,
        report: report,
        repositoryDirectory: repository,
        planOnly: false,
        completedAt: DateTime.now(),
      );
      final directories = (
        repository: repository,
        output: outcome.outputDirectory,
      );
      setState(() {
        _lastGenerationOutcome = outcome;
        _lastGenerationAttempt = null;
        _lastProjectDirectories = directories;
      });
      final profile = readiness.summary.replaceFirst('可以生成：', '');
      final status = outcome.noChanges || outcome.ownershipOnly
          ? outcome.writeStatus
          : '已生成$profile方案';
      _notify('$status。${outcome.counts}');
    } on Object catch (error) {
      if (error is ProjectGenerationException &&
          (error.failureKind ==
                  ProjectGenerationFailureKind.repositorySourceChanged ||
              error.failureKind ==
                  ProjectGenerationFailureKind.repositoryBindingsChanged)) {
        _reviewedDesignSignature = '';
        _reviewedSourceDirectory = null;
      }
      _recordGenerationAttempt(
        blueprint: blueprint,
        planOnly: false,
        phase: phase,
        repository: repository,
        outputDirectory: outputDirectory,
        error: error,
      );
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _generatePlanOnlyProject() async {
    if (_fileActionActive) return;
    final blueprint = _blueprint;
    String? outputDirectory;
    var phase = GenerationAttemptPhase.outputSelection;
    setState(() => _generating = true);
    try {
      outputDirectory = await widget.fileActions.chooseOutputDirectory();
      if (!mounted) return;
      if (outputDirectory == null || outputDirectory.trim().isEmpty) {
        _recordGenerationAttempt(
          blueprint: blueprint,
          planOnly: true,
          phase: phase,
        );
        return;
      }
      phase = GenerationAttemptPhase.generation;
      final report = await _planOnlyGenerator.generate(
        blueprint: blueprint,
        catalog: _catalog,
        outputDirectory: outputDirectory,
      );
      if (!mounted) return;
      final outcome = GenerationOutcome(
        blueprint: blueprint,
        report: report,
        repositoryDirectory: null,
        planOnly: true,
        completedAt: DateTime.now(),
      );
      setState(() {
        _lastGenerationOutcome = outcome;
        _lastGenerationAttempt = null;
      });
      final status = outcome.noChanges || outcome.ownershipOnly
          ? outcome.writeStatus
          : '已导出计划资料包（不含运行源码）';
      _notify('$status。${outcome.counts}');
    } on Object catch (error) {
      _recordGenerationAttempt(
        blueprint: blueprint,
        planOnly: true,
        phase: phase,
        outputDirectory: outputDirectory,
        error: error,
      );
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  void _toggleCandidate(
    CatalogOption option,
    String candidate,
    String scopeRef,
  ) {
    final existingIndex = _blueprint.selections.indexWhere(
      (selection) =>
          selection.optionId == option.id &&
          selection.scope == option.scope &&
          selection.scopeRef == scopeRef,
    );
    final existing = existingIndex < 0
        ? null
        : _blueprint.selections[existingIndex];
    final values = <String>{...?existing?.values};
    final single =
        option.relation == SelectionRelation.single ||
        option.relation == SelectionRelation.repeatSingle ||
        option.relation == SelectionRelation.value;
    if (single) {
      if (values.contains(candidate)) {
        values.clear();
      } else {
        values
          ..clear()
          ..add(candidate);
      }
    } else if (!values.add(candidate)) {
      values.remove(candidate);
    }
    final next = [..._blueprint.selections];
    if (existingIndex >= 0) next.removeAt(existingIndex);
    if (values.isNotEmpty) {
      next.add(
        Selection(
          id: existing?.id ?? 'selection.${option.id}.$scopeRef',
          optionId: option.id,
          relation: option.relation,
          scope: option.scope,
          scopeRef: scopeRef,
          values: BlueprintEditing.orderedSelectionValues(option, values),
          reason: '用户在选项工作台选择',
          source: 'user',
          ruleRefs: existing?.ruleRefs ?? const [],
        ),
      );
    }
    setState(() => _blueprint = _copyBlueprint(_blueprint, selections: next));
  }

  void _togglePolicy(CatalogOption option, String policyId, String scopeRef) {
    final index = _blueprint.selections.indexWhere(
      (selection) =>
          selection.optionId == option.id &&
          selection.scope == option.scope &&
          selection.scopeRef == scopeRef,
    );
    if (index < 0) return;
    final current = _blueprint.selections[index];
    final policies = {...current.ruleRefs};
    if (!policies.add(policyId)) policies.remove(policyId);
    final next = [..._blueprint.selections];
    next[index] = Selection(
      id: current.id,
      optionId: current.optionId,
      relation: current.relation,
      scope: current.scope,
      scopeRef: current.scopeRef,
      values: current.values,
      reason: '用户在保护规则中选择',
      source: 'user',
      ruleRefs: policies.toList()..sort(),
      status: current.status,
    );
    setState(() => _blueprint = _copyBlueprint(_blueprint, selections: next));
  }

  Future<void> _saveDraft() async {
    if (_fileActionActive || !_canWriteBlueprint()) return;
    _handlingBlueprintFile = true;
    try {
      if (await _persistDraft() && mounted) _notify('草稿已保存到用户配置目录。');
    } finally {
      _handlingBlueprintFile = false;
    }
  }

  Future<bool> _persistDraft() async {
    if (_draft.saving) return false;
    final snapshot = _fileBlueprint;
    setState(() => _draft.saving = true);
    try {
      await widget.fileActions.saveDraft(snapshot);
      if (!mounted || _blueprint.project.id != snapshot.project.id) {
        return false;
      }
      _freshDraftId = null;
      _draft.saved(snapshot);
      _refreshDraftAvailability();
      if (_dirty || _hasUncommittedBoardChanges) {
        _notify('已保存先前的版本。当前设计有新的修改，请再次保存。');
        return false;
      }
      return true;
    } on Object catch (error) {
      if (mounted) _notify('保存失败：${_errorText(error)}');
      return false;
    } finally {
      if (mounted) setState(() => _draft.saving = false);
    }
  }

  Future<void> _refreshDraftAvailability() async {
    if (!widget.fileActions.supportsDraftListing) return;
    try {
      final available = (await widget.fileActions.listDrafts()).isNotEmpty;
      if (mounted && _hasRecoverableDrafts != available) {
        setState(() => _hasRecoverableDrafts = available);
      }
    } on Object {
      // 顶部的“打开草稿”仍提供读取入口与明确错误信息。
    }
  }

  Future<void> _importBlueprint({bool openInBoard = false}) async {
    if (_fileActionActive) {
      _notify('当前任务进行中，完成后再打开其他蓝图。');
      return;
    }
    _handlingBlueprintFile = true;
    try {
      final imported = await widget.fileActions.importBlueprint();
      if (imported == null || !mounted) return;
      if (!await _confirmBlueprintReplacement() || !mounted) return;
      _installBlueprint(imported, origin: '已导入');
      if (openInBoard) _openBoard();
      _notify('已导入蓝图；组合诊断和生成条件已重新计算。');
    } on Object catch (error) {
      if (mounted) _notify('导入失败：${_errorText(error)}');
    } finally {
      _handlingBlueprintFile = false;
    }
  }

  Future<BlueprintDocument?> _loadSubgraphSource() async {
    if (_fileActionActive) return null;
    _handlingBlueprintFile = true;
    try {
      return await widget.fileActions.importBlueprint();
    } on Object catch (error) {
      if (mounted) _notify('读取源蓝图失败：${_errorText(error)}');
      return null;
    } finally {
      _handlingBlueprintFile = false;
    }
  }

  Future<void> _openDraft({bool openInBoard = false}) async {
    if (_fileActionActive) {
      _notify('当前任务进行中，完成后再打开其他草稿。');
      return;
    }
    _handlingBlueprintFile = true;
    try {
      final drafts = await widget.fileActions.listDrafts();
      if (!mounted) return;
      final id = await showDialog<String>(
        context: context,
        builder: (_) => DraftPickerDialog(drafts: drafts),
      );
      if (id == null || !mounted) return;
      final saved = await widget.fileActions.loadDraft(id);
      if (!mounted) return;
      if (saved == null) {
        _notify('所选草稿已不存在，当前设计已保留。');
        return;
      }
      if (!await _confirmBlueprintReplacement() || !mounted) return;
      // 同一草稿可能刚经切换确认写入，重新读取以免用旧快照覆盖本次保存。
      final latest = id == _blueprint.project.id
          ? await widget.fileActions.loadDraft(id)
          : saved;
      if (!mounted || latest == null) return;
      _installBlueprint(latest);
      if (openInBoard) _openBoard();
      _notify('已打开草稿“${saved.project.name}”；可以继续编辑、生成和保存。');
    } on Object catch (error) {
      if (mounted) _notify('打开草稿失败：${_errorText(error)}');
    } finally {
      _handlingBlueprintFile = false;
    }
  }

  Future<bool> _confirmBlueprintReplacement({bool exit = false}) async {
    if (!mounted || !await _confirmStagedBoardChange() || !mounted) {
      return false;
    }
    if (_hasUncommittedBoardChanges) {
      // 新关系放弃后需等编辑器卸载，避免把旧控件的暂存标志带到新设计。
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _hasUncommittedBoardChanges) return false;
    }
    if (!_dirty) return true;
    final choice = await askToLeave(context, exit: exit);
    if (!mounted || choice == null) return false;
    if (choice == LeaveChoice.discard) return true;
    return _persistDraft();
  }

  void _installBlueprint(
    BlueprintDocument blueprint, {
    bool markSaved = true,
    String origin = '已保存',
  }) {
    setState(() {
      _freshDraftId = null;
      _clearRequirementNavigation();
      _lastProjectDirectories = null;
      _reviewedDesignSignature = null;
      _reviewedSourceDirectory = null;
      _editorView = blueprint.editorView;
      _blueprint = _editorView.isEmpty
          ? blueprint
          : BlueprintEditing.copy(blueprint, editorView: const {});
      _boardKey = GlobalKey();
      _boardOpened = _boardVisible;
      _boardFocus = null;
      _reviewReturnOffset = null;
      _selectedServiceId = null;
      _boardHistory.synchronize(_boardSnapshot);
      _draft.open(blueprint, origin, clean: markSaved);
      _nameController.text = blueprint.project.name;
      _descriptionController.text = blueprint.requirements.rawDescription;
      _quickStartVisible = false;
      _step = 0;
    });
  }

  Future<void> _exportBlueprint() async {
    if (!_canWriteBlueprint()) return;
    await _exportFile(
      () => widget.fileActions.exportBlueprint(_fileBlueprint, _plan),
      success: '蓝图及组合报告已导出。',
      failure: '导出失败',
    );
  }

  Future<void> _exportCatalog() => _exportFile(
    () => widget.fileActions.exportCatalog(_catalog),
    success: '完整选项目录快照已导出。',
    failure: '目录导出失败',
  );

  Future<void> _exportFile(
    Future<bool> Function() export, {
    required String success,
    required String failure,
  }) async {
    if (_fileActionActive) return;
    _handlingBlueprintFile = true;
    try {
      if (await export() && mounted) _notify(success);
    } on Object catch (error) {
      if (mounted) _notify('$failure：${_errorText(error)}');
    } finally {
      _handlingBlueprintFile = false;
    }
  }

  void _showJsonPreview() {
    final plan = _plan;
    final String source;
    try {
      source = const BlueprintCodec().encode(_fileBlueprint, composition: plan);
    } on Object catch (error) {
      _notify('蓝图无法安全预览：${_errorText(error)}');
      return;
    }
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('蓝图 JSON（含组合报告）'),
        content: SizedBox(
          width: 820,
          height: 540,
          child: SingleChildScrollView(
            child: SelectableText(
              source,
              style: const TextStyle(fontFamily: 'Consolas', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _showGenerationOutcome() {
    final outcome = _lastGenerationOutcome;
    final attempt = _lastGenerationAttempt;
    if (outcome == null && attempt == null) return;
    showDialog<void>(
      context: context,
      builder: (context) => GenerationOutcomeDialog(
        outcome: outcome,
        attempt: attempt,
        blueprint: _blueprint,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final readiness = _readiness;
    final width = MediaQuery.sizeOf(context).width;
    final step = workflowSteps[_step];
    final awaitingSource = readiness.ready && _sourceReviewRequired;
    final starting = !_boardVisible && _step == 0 && _isFreshBlankDraft;
    final workbench = Scaffold(
      body: SafeArea(
        child: Row(
          children: [
            WorkbenchSidebar(
              starting: starting,
              collapsed: _boardVisible && !_expandedNavigation,
              onToggle: _boardVisible
                  ? () => setState(
                      () => _expandedNavigation = !_expandedNavigation,
                    )
                  : null,
              currentStep: _step,
              blueprint: _blueprint,
              catalog: _catalog,
              plan: plan,
              readiness: readiness,
              awaitingSource: awaitingSource,
              serviceAssembly: ServiceAssemblyPlan.applies(_blueprint)
                  ? _serviceAssembly()
                  : null,
              onStepSelected: (index) =>
                  _afterBoardEdits(() => _goToStepIndex(index)),
              onQuickStart: _openQuickStart,
            ),
            Expanded(
              child: Column(
                children: [
                  WorkbenchHeader(
                    starting: starting,
                    draftStatus: _draft.status(_fileSignature),
                    step: step,
                    stepIndex: _step,
                    blueprint: _blueprint,
                    plan: plan,
                    readiness: readiness,
                    awaitingSource: awaitingSource,
                    onPrevious: () =>
                        _afterBoardEdits(() => _goToStepIndex(_step - 1)),
                    onNext: () =>
                        _afterBoardEdits(() => _goToStepIndex(_step + 1)),
                    onOverview: _openArchitectureOverview,
                    appearance: widget.appearance,
                    onAppearanceChanged: widget.onAppearanceChanged,
                    onGenerationDefaults: _openGenerationDefaults,
                    boardVisible: _boardVisible,
                    onToggleBoard: _generating
                        ? null
                        : _boardVisible
                        ? () => _afterBoardEdits(_toggleBoard)
                        : _toggleBoard,
                    onPreview: _showJsonPreview,
                    onSave: _saveDraft,
                    onOpenDraft: widget.fileActions.supportsDraftListing
                        ? _openDraft
                        : null,
                    onImport: _importBlueprint,
                    onExportBlueprint: _exportBlueprint,
                    onExportCatalog: _exportCatalog,
                    onGenerationResult:
                        _lastGenerationOutcome == null &&
                            _lastGenerationAttempt == null
                        ? null
                        : _showGenerationOutcome,
                  ),
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_boardOpened)
                          Visibility(
                            visible: _boardVisible,
                            maintainState: true,
                            child: ArchitectureBoard(
                              key: _boardKey,
                              snapshot: _boardSnapshot,
                              initialTarget: _boardFocus,
                              plan: plan,
                              readiness: readiness,
                              serviceAssembly: _serviceAssembly,
                              canUndo: _boardHistory.canUndo,
                              canRedo: _boardHistory.canRedo,
                              loadSubgraphSource: _loadSubgraphSource,
                              onCreateRuntimeDraft:
                                  !_generating &&
                                      _quickStartRuntime
                                          .sourceRoles(_blueprint)
                                          .isNotEmpty
                                  ? _createQuickStartRuntimeDraft
                                  : null,
                              onChanged: _recordBoardChange,
                              onServiceSelected: (id) =>
                                  _selectedServiceId = id,
                              onOpenReviewIssue: _openReviewIssue,
                              onOpenForm: _openStep,
                              onReview: () => _openStep('review'),
                              returningToReview: _reviewReturnOffset != null,
                              onUndo: () =>
                                  _applyBoardSnapshot(_boardHistory.undo()),
                              onRedo: () =>
                                  _applyBoardSnapshot(_boardHistory.redo()),
                            ),
                          ),
                        if (!_boardVisible)
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final contentWidth = constraints.maxWidth > 1600
                                  ? 1600.0
                                  : constraints.maxWidth;
                              return Center(
                                child: SizedBox(
                                  width: contentWidth,
                                  height: constraints.maxHeight,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: SingleChildScrollView(
                                          controller: _scrollController,
                                          padding: const EdgeInsets.fromLTRB(
                                            32,
                                            28,
                                            28,
                                            48,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              if (_lastGenerationAttempt !=
                                                      null &&
                                                  step.id == 'review')
                                                GenerationAttemptSummary(
                                                  attempt:
                                                      _lastGenerationAttempt!,
                                                  blueprint: _blueprint,
                                                  onOpen:
                                                      _showGenerationOutcome,
                                                ),
                                              if (_lastGenerationOutcome !=
                                                      null &&
                                                  step.id == 'review')
                                                GenerationOutcomeSummary(
                                                  outcome:
                                                      _lastGenerationOutcome!,
                                                  historical:
                                                      _lastGenerationAttempt !=
                                                      null,
                                                  blueprint: _blueprint,
                                                  onOpen:
                                                      _showGenerationOutcome,
                                                ),
                                              _buildStep(step, plan, readiness),
                                            ],
                                          ),
                                        ),
                                      ),
                                      if (width >= 1280 && !starting)
                                        OverviewPanel(
                                          blueprint: _blueprint,
                                          plan: plan,
                                          readiness: readiness,
                                          awaitingSource: awaitingSource,
                                          onOpenStep: _openStep,
                                          onOpenArchitectureOverview:
                                              _openArchitectureOverview,
                                          onOpenQuickStart: _openQuickStart,
                                          onRestartQuickStart:
                                              _quickStartVisible
                                              ? null
                                              : _restartQuickStart,
                                        ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true):
            _saveDraft,
      },
      child: NotificationListener<DraftEditNotification>(
        onNotification: (_) {
          final staged = _hasUncommittedBoardChanges;
          if (staged != _draft.staged) setState(() => _draft.staged = staged);
          return true;
        },
        child: workbench,
      ),
    );
  }

  Widget _buildStep(
    WorkflowStep step,
    CompositionPlan plan,
    GenerationReadiness readiness,
  ) {
    if (ServiceAssemblyPlan.applies(_blueprint) && step.detailIds.isNotEmpty) {
      return ServiceWorkflowStage(
        stage: step,
        selectedDetailId: _detailId,
        selectedServiceId: _selectedServiceId,
        userDataRepairKey: _userDataRepairKey,
        configurationIssue: _configurationIssue,
        configurationNavigationRequest: _configurationNavigationRequest,
        blueprint: _blueprint,
        onChanged: (next) => setState(() => _blueprint = next),
        onServiceSelected: (id) => setState(() => _selectedServiceId = id),
        onOpenStep: _openStep,
        advancedDetailBuilder: (detail) => detail.kind == StepKind.catalog
            ? _buildCatalogStep(detail)
            : _buildStep(detail, plan, readiness),
      );
    }
    if (step.detailIds.isNotEmpty) {
      final details = WorkflowDetailSections(
        stage: step,
        selectedDetailId: _detailId,
        onDetailSelected: (id) => setState(() => _detailId = id),
        detailBuilder: (detail) => _buildStep(detail, plan, readiness),
      );
      if (step.id == 'configuration' &&
          (rpcRuntimeServiceIds(_blueprint).isNotEmpty ||
              discoveryRuntimeServiceIds(_blueprint).isNotEmpty ||
              const DataDomainGenerationResolver()
                  .resolve(_blueprint)
                  .httpEnabled)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (const DataDomainGenerationResolver()
                .resolve(_blueprint)
                .httpEnabled)
              DocumentHttpConfigurationEditor(
                key: ValueKey(
                  'http-configuration-navigation:$_configurationNavigationRequest',
                ),
                blueprint: _blueprint,
                focusedIssue: _configurationIssue,
                onChanged: (next) => setState(() => _blueprint = next),
              )
            else
              ServiceConfigurationEditor(
                key: ValueKey(
                  'configuration-navigation:$_configurationNavigationRequest',
                ),
                focusedIssue: _configurationIssue,
                blueprint: _blueprint,
                onChanged: (next) => setState(() => _blueprint = next),
              ),
            ExpansionTile(
              title: const Text('高级配置与策略详情'),
              initiallyExpanded: step.detailIds.contains(_detailId),
              children: [details],
            ),
          ],
        );
      }
      return details;
    }
    switch (step.kind) {
      case StepKind.requirements:
        return ProjectRequirementsStep(
          step: step,
          stepIndex: _step,
          blueprint: _blueprint,
          requirementSectionKey: _requirementSectionKey,
          focusedRequirementId:
              identical(_blueprint, _requirementNavigationBlueprint)
              ? _requirementNavigation?.requirementId
              : null,
          focusedRequirementKey: _requirementTargetKey,
          requirementFocusNotice: _requirementNavigation == null
              ? null
              : identical(_blueprint, _requirementNavigationBlueprint)
              ? _requirementNavigation!.notice
              : '设计已更新，原问题定位已失效；请返回审查重新核对。',
          onReturnToReview: _requirementNavigation == null
              ? null
              : () => _openStep('review'),
          nameController: _nameController,
          descriptionController: _descriptionController,
          onNameChanged: _setProjectName,
          onDescriptionChanged: _setDescription,
          onRequirementsChanged: _setRequirements,
          onArchitectureChanged: _setArchitecture,
          onRuntimeBoundaryChanged: (boundary) => setState(() {
            _blueprint = BlueprintEditing.copy(
              _blueprint,
              extensions: {
                ..._blueprint.extensions,
                RuntimeBoundary.extensionKey: boundary.toJson(),
              },
            );
          }),
          onAddRoomLifecycle: _addRoomLifecycleRequirement,
          onAddIdentityAccess: _addIdentityAccessRequirement,
          onAddAccountAccess: _addAccountAccessRequirement,
          onAddAccountRoomComposition: _addAccountRoomComposition,
          onNetworkProbe: _applyNetworkProbe,
          onNetworkMonitor: _applyNetworkMonitor,
          onNetworkRpcMonitor: _applyNetworkRpcMonitor,
          onNetworkRpcQuery: _applyNetworkRpcQuery,
          onNetworkRpcConfigMonitor: _applyNetworkRpcConfigMonitor,
          onNetworkRpcConfig: _applyNetworkRpcConfig,
          onNetworkMemoryData: _applyNetworkMemoryData,
          onNetworkPostgresqlData: _applyNetworkPostgresqlData,
          onNetworkMongoData: _applyNetworkMongoData,
          onNetworkPostgresqlMonitor: _applyNetworkPostgresqlMonitor,
          onNetworkConfig: _applyNetworkConfig,
          onNetworkPostgresqlConfigMonitor:
              _applyNetworkPostgresqlConfigMonitor,
          onNetworkPostgresqlConfig: _applyNetworkPostgresqlConfig,
          onRpcQuery: _applyRpcQuery,
          onRpcMonitor: _applyRpcMonitor,
          onOwnerState: _applyOwnerState,
          onConfigCsv: _applyConfigCsv,
          onMonitor: _applyMonitor,
          onGmMaintenance: _applyGmMaintenance,
          onLocalOperations: _applyLocalOperations,
          onConfigOperations: _applyConfigOperations,
          onConfigMonitor: _applyConfigMonitor,
          quickStartDraft: _quickStartDraft,
          onQuickStart: _applyQuickStart,
          onQuickStartChanged: (request) => _quickStartDraft = request,
          onRuntimeStarter: _applyRuntimeStarter,
          hasExistingDesign: _hasDraftStructure,
          onStartBlank: _startBlank,
          onDescribe: () {
            _openBoard();
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _boardKey.currentState?.describeArchitecture();
            });
          },
          onOpenBlueprint: () => _importBlueprint(openInBoard: true),
          onContinueDraft: _hasRecoverableDrafts
              ? () => _openDraft(openInBoard: true)
              : null,
          showQuickStart: _quickStartVisible,
        );
      case StepKind.reference:
        return ScenarioCatalogStep(
          step: step,
          stepIndex: _step,
          catalog: _catalog,
          blueprint: _blueprint,
          onScenarioSelected: _applyScenario,
          onScenarioRemoved: _removeScenario,
        );
      case StepKind.catalog:
        return _buildCatalogStep(step);
      case StepKind.review:
        final previous = _lastProjectDirectories;
        return CompositionReviewStep(
          step: step,
          stepIndex: _step,
          plan: plan,
          blueprint: _blueprint,
          readiness: readiness,
          guide: readiness.ready && ServiceAssemblyPlan.applies(_blueprint)
              ? ServiceLaunchGuide(_serviceAssembly())
              : null,
          onGenerate: _generateProject,
          repeatGeneration: previous == null
              ? null
              : (
                  directories: previous,
                  generate: () => _generateProject(previous: previous),
                ),
          onGeneratePlanOnly: _generatePlanOnlyProject,
          onReviewSource: _reviewServiceSource,
          onConfigureDeployment: ServiceAssemblyPlan.applies(_blueprint) ? _openContainerDeployment : null,
          sourceReviewRequired: _sourceReviewRequired,
          sourceReviewOutdated: _sourceState == ServiceSourceState.outdated,
          sourceReviewed:
              _reviewedSourceDirectory != null && !_sourceReviewRequired,
          onOpenStep: _openStep,
          onOpenIssue: _openReviewIssue,
          onOpenDiagnostic: _openReviewDiagnostic,
          onOpenRequirement: _openRequirementById,
          generating: _generating,
          generationActivity: _generationActivity,
        );
    }
  }

  Widget _buildCatalogStep(WorkflowStep step) => CatalogStep(
    step: step,
    stepIndex: _step,
    catalog: _catalog,
    blueprint: _blueprint,
    onCandidateToggled: _toggleCandidate,
    onPolicyToggled: _togglePolicy,
    onArchitectureChanged: _setArchitecture,
    onConfigurationChanged: _setConfiguration,
    onArtifactsChanged: _setArtifacts,
    onRepositoriesChanged: _setRepositories,
    onOpenStep: _openStep,
  );

  void _notify(String message) {
    if (!mounted) return;
    // 即时替换旧结果，不把最新失败排到旧提示的退出动画之后。
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _errorText(Object error) =>
      error is ProjectGenerationException ? error.message : '$error';
}

BlueprintDocument _copyBlueprint(
  BlueprintDocument source, {
  ProjectSpec? project,
  RequirementGraph? requirements,
  List<Selection>? selections,
}) => BlueprintDocument(
  schema: source.schema,
  schemaVersion: source.schemaVersion,
  catalogVersion: source.catalogVersion,
  project: project ?? source.project,
  requirements: requirements ?? source.requirements,
  architecture: source.architecture,
  selections: selections ?? source.selections,
  configuration: source.configuration,
  contracts: source.contracts,
  bindings: source.bindings,
  artifacts: source.artifacts,
  repositories: source.repositories,
  decisions: source.decisions,
  openQuestions: source.openQuestions,
  extensions: source.extensions,
);
