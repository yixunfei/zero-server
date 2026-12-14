import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

import 'architecture_dependency.dart';
import 'architecture_description_provider.dart';
import 'architecture_port_editing.dart';
import 'operations_schema.dart';
import 'port_edit_decoding.dart';
import 'project_generation.dart';
import 'service_assembly_plan.dart';
import 'service_call_editing.dart';
import 'service_design_editing.dart';

typedef DescriptionChange = ({
  int line,
  String kind,
  String objectId,
  String? suggestion,
});
typedef DescriptionQuestion = ({int line, String explanation});

/// 基线、候选和原文一起保留，只有明确接受才能替换当前设计。
final class ArchitectureDraftProposal {
  final BlueprintDocument _base;
  final BlueprintDocument _candidate;
  final String source;
  final List<DescriptionChange> changes;
  final List<DescriptionQuestion> questions;
  final List<Diagnostic> diagnostics;

  const ArchitectureDraftProposal._(
    this._base,
    this._candidate,
    this.source,
    this.changes,
    this.questions,
    this.diagnostics,
  );

  bool get canAccept => changes.isNotEmpty;

  /// 只读预览使用候选图。正式接纳仍由 accept 核对原始设计。
  ArchitectureBlueprint get previewArchitecture => _candidate.architecture;

  Iterable<DescriptionQuestion> get assumptions => changes
      .where((change) => change.kind == 'endpoint')
      .map(
        (change) =>
            (line: change.line, explanation: '监听地址沿用共享编辑器的回环默认值 127.0.0.1。'),
      );

  BlueprintDocument accept(BlueprintDocument current) {
    if (!identical(current, _base)) {
      throw const FormatException('设计已变化，请重新预览文字描述。');
    }
    if (!canAccept) {
      throw const FormatException('描述没有可接受的结构声明。');
    }
    return _candidate;
  }
}

/// 离线解析显式结构行。未知文本保留待确认，编辑沿用画板的用例。
final class StructuredArchitectureDescription {
  static const maxBytes = 64 * 1024;
  static const maxLines = 256;
  static final _id = RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,95}$');
  static final _whitespace = RegExp(r'\s+');
  static const _services = ServiceDesignEditing();

  const StructuredArchitectureDescription();

  ArchitectureDraftProposal preview(BlueprintDocument base, String source) {
    final lines = _inputLines(base, source);
    return _preview(base, source, [
      for (final (index, raw) in lines.indexed)
        if (raw.trim().isNotEmpty) (line: index + 1, statement: raw.trim()),
    ], assisted: false);
  }

  void validateAssistedInput(BlueprintDocument base, String source) {
    final lines = _inputLines(base, source);
    if (lines.every((line) => line.trim().isEmpty)) {
      throw const FormatException('请先填写待解析的架构描述。');
    }
  }

  ArchitectureDraftProposal previewSuggested(
    BlueprintDocument base,
    String source,
    String response,
  ) {
    final lines = _inputLines(base, source);
    final suggestions = readArchitectureDescriptionSuggestions(response);
    if (suggestions.any(
      (item) => item.line > lines.length || lines[item.line - 1].trim().isEmpty,
    )) {
      throw const FormatException('辅助建议未对应有效的原文行。');
    }
    return _preview(
      base,
      source,
      suggestions,
      assisted: true,
      sourceLines: lines,
    );
  }

  List<String> _inputLines(BlueprintDocument base, String source) {
    if (base.schemaVersion != ModuleInstanceSpec.schemaVersion) {
      throw const FormatException('描述草案需要先预览并接受 schema 2.0.0 升级。');
    }
    if (source.length > maxBytes || utf8.encode(source).length > maxBytes) {
      throw const FormatException('结构描述超过 64 KiB。');
    }
    final lines = const LineSplitter().convert(source);
    if (lines.length > maxLines) {
      throw const FormatException('结构描述最多 256 行。');
    }
    return lines;
  }

  ArchitectureDraftProposal _preview(
    BlueprintDocument base,
    String source,
    List<ArchitectureDescriptionSuggestion> statements, {
    required bool assisted,
    List<String> sourceLines = const [],
  }) {
    final changes = <DescriptionChange>[];
    final questions = <DescriptionQuestion>[];
    var candidate = base;
    for (final item in statements) {
      try {
        final next = _apply(candidate, base, item.statement);
        candidate = next.document;
        changes.add((
          line: item.line,
          kind: next.kind,
          objectId: next.id,
          suggestion: assisted ? item.statement : null,
        ));
      } on ProjectGenerationException catch (failure) {
        questions.add((line: item.line, explanation: failure.message));
      } on FormatException catch (failure) {
        questions.add((line: item.line, explanation: failure.message));
      }
    }
    if (assisted) {
      if (questions.isNotEmpty) {
        throw FormatException('原文第 ${questions.first.line} 行的辅助建议未通过结构校验。');
      }
      final covered = changes.map((change) => change.line).toSet();
      for (final (index, raw) in sourceLines.indexed) {
        if (raw.trim().isNotEmpty && !covered.contains(index + 1)) {
          questions.add((line: index + 1, explanation: '该行没有经校验的结构建议。'));
        }
      }
    }
    if (changes.isNotEmpty) candidate = _remember(candidate, source);
    final diagnostics = ServiceAssemblyPlan.resolve(candidate).diagnostics;
    return ArchitectureDraftProposal._(
      base,
      candidate,
      source,
      List.unmodifiable(changes),
      List.unmodifiable(questions),
      diagnostics,
    );
  }

  ({BlueprintDocument document, String kind, String id}) _apply(
    BlueprintDocument draft,
    BlueprintDocument base,
    String statement,
  ) {
    const portPrefix = 'port-edit ';
    if (statement.startsWith(portPrefix)) {
      return _portEdit(draft, base, statement.substring(portPrefix.length));
    }
    switch (statement.split(_whitespace)) {
      case ['runtime', 'offline']:
        return (
          document: _runtime(draft, RuntimeBoundary.offline()),
          kind: 'runtime',
          id: RuntimeBoundary.extensionKey,
        );
      case ['runtime', 'online', final deployment]:
        final selected = ServerDeployment.values
            .where(
              (value) =>
                  value.name == deployment && value != ServerDeployment.none,
            )
            .firstOrNull;
        if (selected == null) {
          throw const FormatException('请选择明确的在线部署范围。');
        }
        return (
          document: _runtime(
            draft,
            RuntimeBoundary.serverOnly().copyWith(deployment: selected),
          ),
          kind: 'runtime',
          id: RuntimeBoundary.extensionKey,
        );
      case ['service', final id, final location, ...final name]:
        return (
          document: _service(draft, id, location, name.join(' ')),
          kind: 'service',
          id: id,
        );
      case ['place', final role, final process]:
        return (
          document: _place(draft, role, process),
          kind: 'processPlacement',
          id: process,
        );
      case ['listen', final role, final transport, final security, final port]:
        return (
          document: _listen(draft, role, transport, security, port),
          kind: 'endpoint',
          id: 'endpoint.$role.$transport',
        );
      case [
        'call',
        final source,
        final target,
        'inProcess',
        final semantics,
        final operation,
      ]:
        final next = _call(draft, source, target, semantics, operation);
        return (
          document: next,
          kind: 'call',
          id: next.architecture.links.last.id,
        );
      case ['dependency', final component]:
        final type = ArchitectureDependency.values
            .where((value) => value.name == component)
            .firstOrNull;
        if (type == null) throw const FormatException('外部资源类型需要人工映射。');
        final next = const ArchitectureDependencyEditing().add(draft, type);
        return (
          document: next,
          kind: 'dependency',
          id: next.architecture.components.last.id,
        );
      default:
        throw const FormatException('需要确认结构语义或补全该行的显式字段。');
    }
  }

  ({BlueprintDocument document, String kind, String id}) _portEdit(
    BlueprintDocument draft,
    BlueprintDocument base,
    String payload,
  ) {
    const kinds = {
      'addOperationContract': 'operationContract',
      'addMessagePayloadContract': 'messageContract',
      'addPort': 'port',
      'addPortLink': 'portLink',
      'configurePortRequest': 'requestBinding',
      'configurePortMessage': 'messageBinding',
    };
    final Object? decoded;
    try {
      decoded = jsonDecode(payload);
    } on FormatException {
      throw const FormatException('端口结构声明需要一行有效 JSON。');
    }
    if (decoded is! Map ||
        decoded.containsKey('baseRevision') ||
        LocalOperationsSchema.hasDuplicateKeys(payload)) {
      throw const FormatException('端口声明需要无重复字段的编辑对象。');
    }
    final kind = kinds[decoded['op']];
    final id = decoded['id'];
    if (kind == null || id is! String || !ModuleInstanceSpec.isValidId(id)) {
      throw const FormatException('端口结构只接受新增契约、端口、关系和本次新增关系的绑定。');
    }
    if (kind == 'requestBinding' || kind == 'messageBinding') {
      if (decoded['binding'] == null ||
          base.architecture.links.any((link) => link.id == id)) {
        throw const FormatException('绑定需要本次提议新增的关系和明确配置。');
      }
    }
    final edit = decodePortEdit(decoded, id)!;
    return (
      document: const ArchitecturePortEditing().apply(draft, edit, base: draft),
      kind: kind,
      id: id,
    );
  }

  BlueprintDocument _runtime(BlueprintDocument draft, RuntimeBoundary value) {
    if (draft.extensions.containsKey(RuntimeBoundary.extensionKey)) {
      throw const FormatException('设计已有运行边界，请在画板明确修改。');
    }
    final json = draft.toJson();
    return BlueprintDocument.fromJson({
      ...json,
      'extensions': {
        ...draft.extensions,
        RuntimeBoundary.extensionKey: value.toJson(),
      },
    });
  }

  BlueprintDocument _service(
    BlueprintDocument draft,
    String id,
    String location,
    String name,
  ) {
    final roleLocation = ServiceRuntimeLocation.values
        .where((value) => value.name == location)
        .firstOrNull;
    if (!_id.hasMatch(id) ||
        !id.startsWith('role.') ||
        name.isEmpty ||
        name.length > 128 ||
        roleLocation == null) {
      throw const FormatException('服务需要 role. 开头的稳定标识、local 或 server 和名称。');
    }
    if (draft.architecture.allObjects.any((object) => object.id == id) ||
        draft.architecture.ports.any((port) => port.id == id)) {
      throw const FormatException('服务标识已使用，请在画板检查已有对象。');
    }
    return _services.save(
      draft,
      ServiceDesign(
        role: BlueprintObject(
          id: id,
          kind: 'role',
          name: name,
          scope: ScopeKind.role,
        ),
        location: roleLocation,
        features: const [],
      ),
    );
  }

  BlueprintDocument _place(
    BlueprintDocument draft,
    String role,
    String process,
  ) {
    _requireServer(draft, role);
    if (!_id.hasMatch(process) || !process.startsWith('process.')) {
      throw const FormatException('部署需要 process. 开头的稳定进程标识。');
    }
    if (draft.architecture.deployments.any((deployment) {
      final roles = deployment.attributes['roleRefs'];
      return deployment.refs.contains(role) ||
          roles is List && roles.contains(role);
    })) {
      throw const FormatException('服务已有部署，请在画板明确改置。');
    }
    final previous = draft.architecture.deployments
        .where((object) => object.id == process)
        .firstOrNull;
    return _services.placeInProcess(
      draft,
      roleId: role,
      processId: process,
      processName: previous?.name ?? process,
    );
  }

  BlueprintDocument _listen(
    BlueprintDocument draft,
    String role,
    String transport,
    String security,
    String port,
  ) {
    _requireServer(draft, role);
    final selected = ServiceEndpointSecurity.values
        .where((value) => value.name == security)
        .firstOrNull;
    final number = RegExp(r'^(0|[1-9][0-9]{0,4})$').hasMatch(port)
        ? int.tryParse(port)
        : null;
    if (!{'tcp', 'websocket'}.contains(transport) ||
        selected == null ||
        number == null ||
        number < 0 ||
        number > 65535) {
      throw const FormatException('监听需要明确的 TCP/WebSocket、安全方式及 0 至 65535 的端口。');
    }
    if (draft.architecture.endpoints.any(
      (endpoint) =>
          endpoint.attributes['ownerRef'] == role &&
          endpoint.attributes['transport'] == transport,
    )) {
      throw const FormatException('同类监听已存在，请在画板明确修改。');
    }
    return _services.configureEndpoint(
      draft,
      roleId: role,
      transport: transport,
      enabled: true,
      security: selected,
      port: number,
    );
  }

  BlueprintDocument _call(
    BlueprintDocument draft,
    String source,
    String target,
    String semantics,
    String operation,
  ) {
    final selected = ServiceOperationSemantics.values
        .where(
          (value) =>
              value.name == semantics &&
              value != ServiceOperationSemantics.unspecified,
        )
        .firstOrNull;
    if (selected == null || !_id.hasMatch(operation)) {
      throw const FormatException('调用需要明确的操作语义和操作标识。');
    }
    return const ServiceCallEditing().add(
      draft,
      source: source,
      target: target,
      operations: [operation],
      semantics: selected,
    );
  }

  void _requireServer(BlueprintDocument draft, String role) {
    final match = draft.architecture.roles.where(
      (candidate) => candidate.id == role,
    );
    if (match.length != 1 || ServiceDesign.read(match.single)?.remote != true) {
      throw const FormatException('请选择已声明的唯一服务器职责。');
    }
  }

  BlueprintDocument _remember(BlueprintDocument draft, String source) {
    final previous = draft.requirements.rawDescription;
    final raw = previous.isEmpty ? source : '$previous\n\n$source';
    return BlueprintDocument.fromJson({
      ...draft.toJson(),
      'requirements': {...draft.requirements.toJson(), 'rawDescription': raw},
    });
  }
}
