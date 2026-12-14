import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

abstract interface class BlueprintFilePickerPort {
  Future<String?> chooseBlueprintToOpen();
  Future<String?> chooseJsonToSave(String suggestedName);
  Future<String?> chooseOutputDirectory();
  Future<String?> chooseRepositoryDirectory();
}

abstract interface class JsonFileAccessPort {
  Future<String> read(String path);
  Future<void> write(String path, String contents);
}

class IoJsonFileAccess implements JsonFileAccessPort {
  const IoJsonFileAccess();

  @override
  Future<String> read(String path) => const BlueprintFileReader().read(path);

  @override
  Future<void> write(String path, String contents) =>
      File(path).writeAsString(contents, flush: true);
}

class FileSelectorBlueprintFilePicker implements BlueprintFilePickerPort {
  const FileSelectorBlueprintFilePicker();

  Future<T> _showPicker<T>(Future<T> Function() show) async {
    if (!Platform.isWindows) return show();
    final manager = FocusManager.instance;
    final focus = manager.primaryFocus;
    if (focus == null || focus is FocusScopeNode) return show();
    try {
      return await show();
    } finally {
      // View activation parks focus on the view's scope when the native dialog
      // closes. Let that event settle before returning to the previous control.
      await WidgetsBinding.instance.endOfFrame;
      if (manager.primaryFocus is FocusScopeNode &&
          focus.context?.mounted == true &&
          focus.canRequestFocus) {
        focus.requestFocus();
      }
    }
  }

  @override
  Future<String?> chooseBlueprintToOpen() async {
    const group = XTypeGroup(
      label: 'Prototype blueprint',
      extensions: ['json'],
    );
    return (await _showPicker(
      () => openFile(acceptedTypeGroups: [group]),
    ))?.path;
  }

  @override
  Future<String?> chooseJsonToSave(String suggestedName) async {
    final location = await _showPicker(
      () => getSaveLocation(
        suggestedName: suggestedName,
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON', extensions: ['json']),
        ],
      ),
    );
    return location?.path;
  }

  @override
  Future<String?> chooseOutputDirectory() =>
      _showPicker(() => getDirectoryPath(confirmButtonText: '选择此输出目录'));

  @override
  Future<String?> chooseRepositoryDirectory() => _showPicker(
    () => getDirectoryPath(confirmButtonText: '使用此 zeroServer 源码目录'),
  );
}

/// Bridges the desktop file picker and the injected blueprint store.
class BlueprintFileActions {
  final BlueprintStorePort store;
  final WorkbenchHistory? history;
  final BlueprintFilePickerPort filePicker;
  final JsonFileAccessPort files;
  final BlueprintCodec codec;
  final CatalogCodec catalogCodec;

  const BlueprintFileActions({
    required this.store,
    this.history,
    this.filePicker = const FileSelectorBlueprintFilePicker(),
    this.files = const IoJsonFileAccess(),
    this.codec = const BlueprintCodec(),
    this.catalogCodec = const CatalogCodec(),
  });

  factory BlueprintFileActions.forCurrentUser() {
    return BlueprintFileActions(
      store: JsonFileBlueprintStore(root: currentUserRoot()),
    );
  }

  static Directory currentUserRoot() {
    final environment = Platform.environment;
    final appData = environment['APPDATA'] ?? environment['LOCALAPPDATA'];
    final rootPath = appData == null || appData.isEmpty
        ? Directory.systemTemp.path
        : appData;
    return Directory(
      '$rootPath${Platform.pathSeparator}zeroServer${Platform.pathSeparator}prototype-builder',
    );
  }

  /// 存储能力可选扩展，现有只实现load/save的内存或外部实现保持可用。
  bool get supportsDraftListing => store is BlueprintDraftStorePort;

  Future<List<BlueprintDraftInfo>> listDrafts() {
    final current = store;
    if (current is! BlueprintDraftStorePort) {
      throw const BlueprintStoreException('当前存储不支持列举草稿，请使用“导入蓝图”。');
    }
    return current.listDrafts();
  }

  Future<BlueprintDocument?> loadDraft(String id) async {
    final draft = await store.load(id);
    if (draft == null) return null;
    codec.encode(draft);
    if (draft.project.id != id) {
      throw const BlueprintStoreException('草稿项目标识与所选条目不一致。');
    }
    return draft;
  }

  Future<void> saveDraft(BlueprintDocument blueprint) async {
    codec.encode(blueprint);
    await store.save(blueprint);
  }

  Future<String?> chooseOutputDirectory() => filePicker.chooseOutputDirectory();
  Future<String?> chooseRepositoryDirectory() =>
      filePicker.chooseRepositoryDirectory();

  Future<BlueprintDocument?> importBlueprint() async {
    final path = await filePicker.chooseBlueprintToOpen();
    if (path == null) return null;
    return codec.decode(await files.read(path));
  }

  Future<bool> exportBlueprint(
    BlueprintDocument blueprint,
    CompositionPlan composition,
  ) async {
    final path = await filePicker.chooseJsonToSave(
      '${blueprint.project.id}.prototype.json',
    );
    if (path == null) return false;
    final contents = codec.encode(blueprint, composition: composition);
    final access = files;
    if (access is IoJsonFileAccess) {
      await const BlueprintFileWriter().write(
        path,
        contents,
        createNew: blueprint.schemaVersion == ModuleInstanceSpec.schemaVersion,
      );
    } else {
      BlueprintFileWriter.checkedBytes(contents);
      await access.write(path, contents);
    }
    return true;
  }

  Future<bool> exportCatalog(CatalogSnapshot catalog) async {
    final path = await filePicker.chooseJsonToSave(
      'catalog-${catalog.version}.json',
    );
    if (path == null) return false;
    await files.write(path, catalogCodec.encode(catalog));
    return true;
  }
}
