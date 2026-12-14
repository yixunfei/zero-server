part of 'main.dart';

/// 处理桌面文件选择、来源审查与写入。只在异步结果仍属于当前工作台时更新视图。
extension _WorkbenchFiles on _PrototypeWorkbenchState {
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
    _updateFiles(() => _lastGenerationAttempt = attempt);
    _notify('${attempt.title}：${attempt.message}');
  }

  Future<void> _reviewServiceSource() async {
    if (_fileActionActive) return;
    final original = _blueprint;
    _updateFiles(() {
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
      _updateFiles(() {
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
        _updateFiles(() {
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
    _updateFiles(() => _generating = true);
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
      var generator = previous == null ? _generator : _regenerator;
      if (ServiceAssemblyPlan.applies(blueprint)) {
        phase = GenerationAttemptPhase.preview;
        final preview = await generator.preview(
          repositoryRoot: repository,
          blueprint: blueprint,
          catalog: _catalog,
          outputDirectory: outputDirectory,
        );
        if (!mounted) return;
        final id = preview.previewId;
        if (id == null) {
          throw const ProjectGenerationException('未取得工程预览标识。');
        }
        final accepted = await confirmProjectWrite(
          context,
          preview,
          ServiceAssemblyPlan.resolve(blueprint).deliveries,
        );
        if (!mounted) return;
        if (!accepted) {
          _recordGenerationAttempt(
            blueprint: blueprint,
            planOnly: false,
            phase: phase,
            repository: repository,
            outputDirectory: outputDirectory,
          );
          return;
        }
        if (!identical(blueprint, _blueprint)) {
          _notify('设计已变化，请重新预览。');
          return;
        }
        generator = generator.forConfirmedPreview(id);
      }
      phase = GenerationAttemptPhase.generation;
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
      _updateFiles(() {
        _lastGenerationOutcome = outcome;
        _lastGenerationAttempt = null;
        _lastProjectDirectories = directories;
      });
      final profile = readiness.summary.replaceFirst('可以生成：', '');
      final status = outcome.noChanges || outcome.ownershipOnly
          ? outcome.writeStatus
          : '已生成$profile方案';
      _notify('$status。${outcome.counts}');
      await _rememberWrite(blueprint, report, outcome);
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
      if (mounted) _updateFiles(() => _generating = false);
    }
  }

  Future<void> _generatePlanOnlyProject() async {
    if (_fileActionActive) return;
    final blueprint = _blueprint;
    String? outputDirectory;
    var phase = GenerationAttemptPhase.outputSelection;
    _updateFiles(() => _generating = true);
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
      _updateFiles(() {
        _lastGenerationOutcome = outcome;
        _lastGenerationAttempt = null;
      });
      final status = outcome.noChanges || outcome.ownershipOnly
          ? outcome.writeStatus
          : '已导出计划资料包（不含运行源码）';
      _notify('$status。${outcome.counts}');
      await _rememberWrite(blueprint, report, outcome);
    } on Object catch (error) {
      _recordGenerationAttempt(
        blueprint: blueprint,
        planOnly: true,
        phase: phase,
        outputDirectory: outputDirectory,
        error: error,
      );
    } finally {
      if (mounted) _updateFiles(() => _generating = false);
    }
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
    _updateFiles(() => _draft.saving = true);
    try {
      await widget.fileActions.saveDraft(snapshot);
      if (!mounted || _blueprint.project.id != snapshot.project.id) {
        return false;
      }
      _freshDraftId = null;
      _draft.saved(snapshot);
      if (!_dirty) await _recovery?.clear(saved: true);
      if (!mounted) return false;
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
      if (mounted) _updateFiles(() => _draft.saving = false);
    }
  }

  Future<void> _refreshDraftAvailability() async {
    if (!widget.fileActions.supportsDraftListing) return;
    try {
      final available =
          (await widget.fileActions.listDrafts()).isNotEmpty ||
          (await widget.fileActions.history?.recoveries())?.isNotEmpty == true;
      if (mounted && _hasRecoverableDrafts != available) {
        _updateFiles(() => _hasRecoverableDrafts = available);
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
      final history = widget.fileActions.history;
      List<RecoveryEntry> copies = const [];
      try {
        copies = await history?.recoveries() ?? const <RecoveryEntry>[];
      } on Object {
        if (mounted) _notify('恢复副本暂时不可用，仍可打开正式草稿。');
      }
      if (!mounted) return;
      final choice = await showDialog<Object>(
        context: context,
        builder: (_) => DraftPickerDialog(
          drafts: drafts,
          recoveries: copies
              .where((entry) => entry.slot != _recovery?.slot)
              .toList(),
        ),
      );
      if (choice == null || !mounted) return;
      if (choice is RecoveryEntry) {
        final original = await history!.recover(choice);
        if (!await _confirmBlueprintReplacement() || !mounted) return;
        _installBlueprint(
          BlueprintEditing.recoveredCopy(original, newDraftProjectId()),
          markSaved: false,
          recovery: choice,
        );
        if (openInBoard) _openBoard();
        _notify('已恢复到新项目。保存草稿后可继续使用，原草稿未改动。');
        return;
      }
      final id = choice as String;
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
    RecoveryEntry? recovery,
  }) {
    _recovery?.open(recovery);
    _loadReceipt(blueprint.project.id);
    _updateFiles(() {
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

  Future<void> _loadReceipt(String id) async {
    _receipt = null;
    final request = ++_receiptRequest;
    try {
      final stored = await widget.fileActions.history?.receipt(id);
      if (mounted &&
          stored != null &&
          request == _receiptRequest &&
          id == _blueprint.project.id) {
        _updateFiles(() => _receipt = stored);
      }
    } on Object {
      if (mounted && request == _receiptRequest) _notify('历史回执不可读，设计仍可正常编辑。');
    }
  }

  Future<void> _rememberWrite(
    BlueprintDocument doc,
    ProjectWriteReport report,
    GenerationOutcome outcome,
  ) async {
    final history = widget.fileActions.history;
    if (history == null) return;
    _receiptRequest++;
    _receipt = null;
    try {
      await history.saveReceipt(
        doc.project.id,
        WriteReceipt(
          doc,
          report,
          completedAt: outcome.completedAt,
          planOnly: outcome.planOnly,
        ),
      );
    } on Object {
      if (mounted) _notify('工程已写入，未能保存本机回执。请按输出目录复核。');
    }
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
}
