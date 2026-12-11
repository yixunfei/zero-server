import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

import 'operations_schema.dart';

/// 预览使用调用者提供的元数据，生命周期与真实数据库无关。
final class ScopeCheckpointEvidence {
  final String projectId;
  final String domainRef;
  final String namespace;
  final int generation;
  final int routingEpoch;
  final int checkpointVersion;
  final String schemaVersion;
  final String codecVersion;
  final bool historyComplete;

  const ScopeCheckpointEvidence._({
    required this.projectId,
    required this.domainRef,
    required this.namespace,
    required this.generation,
    required this.routingEpoch,
    required this.checkpointVersion,
    required this.schemaVersion,
    required this.codecVersion,
    required this.historyComplete,
  });

  factory ScopeCheckpointEvidence.fromJson(Object? input) {
    const fields = {
      'projectId',
      'domainRef',
      'namespace',
      'generation',
      'routingEpoch',
      'checkpointVersion',
      'schemaVersion',
      'codecVersion',
      'historyComplete',
    };
    if (input is! Map ||
        input.length != fields.length ||
        !input.keys.every(fields.contains) ||
        input['projectId'] is! String ||
        (input['projectId'] as String).trim().isEmpty ||
        !ScopeMigrationSpec.isIdentifier(input['domainRef']) ||
        !ScopeMigrationSpec.isIdentifier(input['namespace']) ||
        !ScopeMigrationSpec.isVersion(input['generation']) ||
        !ScopeMigrationSpec.isVersion(input['routingEpoch']) ||
        !ScopeMigrationSpec.isVersion(input['checkpointVersion']) ||
        !ScopeMigrationSpec.isIdentifier(input['schemaVersion']) ||
        !ScopeMigrationSpec.isIdentifier(input['codecVersion']) ||
        input['historyComplete'] is! bool) {
      throw const FormatException('检查点需要完整的持久身份、路由及检查点版本、编码和历史标记。');
    }
    return ScopeCheckpointEvidence._(
      projectId: input['projectId'] as String,
      domainRef: input['domainRef'] as String,
      namespace: input['namespace'] as String,
      generation: input['generation'] as int,
      routingEpoch: input['routingEpoch'] as int,
      checkpointVersion: input['checkpointVersion'] as int,
      schemaVersion: input['schemaVersion'] as String,
      codecVersion: input['codecVersion'] as String,
      historyComplete: input['historyComplete'] as bool,
    );
  }
}

final class ScopeMigrationEvidence {
  final ScopeCheckpointEvidence source;
  final ScopeCheckpointEvidence target;
  final String? aliasMappingRef;
  final List<({String source, String target})> aliases;

  const ScopeMigrationEvidence._(
    this.source,
    this.target,
    this.aliasMappingRef,
    this.aliases,
  );

  static const maximumBytes = 256 * 1024;

  factory ScopeMigrationEvidence.parse(String text) {
    if (text.length > maximumBytes || utf8.encode(text).length > maximumBytes) {
      throw const FormatException('检查点证据超过 256 KiB。');
    }
    final Object? value;
    try {
      value = jsonDecode(text);
    } on FormatException {
      throw const FormatException('检查点证据必须是有效的 JSON。');
    }
    if (LocalOperationsSchema.hasDuplicateKeys(text)) {
      throw const FormatException('检查点证据含重复字段。');
    }
    return ScopeMigrationEvidence.fromJson(value);
  }

  factory ScopeMigrationEvidence.fromJson(Object? input) {
    const required = {'source', 'target'};
    const allowed = {...required, 'aliasMappingRef', 'aliases'};
    if (input is! Map ||
        !required.every(input.containsKey) ||
        !input.keys.every(allowed.contains) ||
        (input.containsKey('aliasMappingRef') &&
            !ScopeMigrationSpec.isIdentifier(input['aliasMappingRef']))) {
      throw const FormatException('预览输入需要源和目标检查点，可声明别名映射。');
    }
    final aliasInput =
        input.containsKey('aliases') ? input['aliases'] : const [];
    if (aliasInput is! List || aliasInput.length > 1024) {
      throw const FormatException('每份预览最多核对 1024 条显式别名映射。');
    }
    final aliases = <({String source, String target})>[];
    for (final entry in aliasInput) {
      if (entry is! Map ||
          entry.length != 2 ||
          !ScopeMigrationSpec.isIdentifier(entry['source']) ||
          !ScopeMigrationSpec.isIdentifier(entry['target'])) {
        throw const FormatException('别名映射需要源与目标稳定实体标识。');
      }
      aliases.add((
        source: entry['source'] as String,
        target: entry['target'] as String,
      ));
    }
    return ScopeMigrationEvidence._(
      ScopeCheckpointEvidence.fromJson(input['source']),
      ScopeCheckpointEvidence.fromJson(input['target']),
      input['aliasMappingRef'] as String?,
      List.unmodifiable(aliases),
    );
  }
}
