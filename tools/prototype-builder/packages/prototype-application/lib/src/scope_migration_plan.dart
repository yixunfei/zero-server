import 'package:prototype_domain/prototype_domain.dart';

import 'scope_migration_evidence.dart';

/// 持久地址由项目、命名空间、域和代际组成，负责进程只用于路由预览。
final class ScopeMigrationSide {
  final ServiceStateDomain domain;
  final DataScope scope;
  final String process;

  const ScopeMigrationSide._(this.domain, this.scope, this.process);

  Map<String, Object> describe(String projectId, int routingEpoch) => {
        'projectId': projectId,
        'domainRef': domain.id,
        'scopeRef': scope.id,
        'namespace': scope.namespace,
        'generation': domain.generation,
        'ownerService': domain.owner,
        'ownerProcess': process,
        'routingEpoch': routingEpoch,
      };
}

final class ScopeMigrationPlan {
  static const phases = [
    'validate-plan-and-checkpoints',
    'stop-new-writes-and-drain',
    'freeze-original-fence',
    'export-and-import-through-user-rules',
    'verify-checkpoint-and-aliases',
    'publish-next-routing-epoch',
    'resume',
  ];

  final String projectId;
  final ScopeMigrationSpec spec;
  final ScopeMigrationSide source;
  final ScopeMigrationSide target;

  const ScopeMigrationPlan._(
      this.projectId, this.spec, this.source, this.target);

  Map<String, Object> describe() => {
        ...spec.toJson(),
        'source': source.describe(projectId, spec.sourceRoutingEpoch),
        'target': target.describe(projectId, spec.targetRoutingEpoch),
        'proposedTargetRoutingEpoch': spec.nextTargetRoutingEpoch,
        'phases': phases,
        'executionAllowed': false,
      };

  ScopeMigrationPreview preview(ScopeMigrationEvidence evidence) {
    final issues = <ScopeMigrationIssue>[
      ..._checkpointIssues(
        'source',
        source,
        spec.sourceRoutingEpoch,
        spec.sourceCheckpointVersion,
        evidence.source,
      ),
      ..._checkpointIssues(
        'target',
        target,
        spec.targetRoutingEpoch,
        spec.targetCheckpointVersion,
        evidence.target,
      ),
      if (spec.ruleRef == null)
        const ScopeMigrationIssue('RULES_REQUIRED', 'ruleRef'),
      if (spec.aliasMappingRef != evidence.aliasMappingRef ||
          (evidence.aliases.isNotEmpty && spec.aliasMappingRef == null))
        const ScopeMigrationIssue('ALIAS_MAPPING_MISMATCH', 'aliasMappingRef'),
    ];
    final sources = <String>{};
    final targets = <String>{};
    for (final (index, alias) in evidence.aliases.indexed) {
      if (!sources.add(alias.source)) {
        issues.add(
          ScopeMigrationIssue('DUPLICATE_SOURCE_ALIAS', 'aliases.$index'),
        );
      }
      if (!targets.add(alias.target)) {
        issues.add(
          ScopeMigrationIssue('TARGET_ALIAS_CONFLICT', 'aliases.$index'),
        );
      }
    }
    return ScopeMigrationPreview._(this, evidence, List.unmodifiable(issues));
  }

  Iterable<ScopeMigrationIssue> _checkpointIssues(
    String path,
    ScopeMigrationSide side,
    int routingEpoch,
    int checkpointVersion,
    ScopeCheckpointEvidence observation,
  ) sync* {
    if (observation.projectId != projectId ||
        observation.domainRef != side.domain.id ||
        observation.namespace != side.scope.namespace ||
        observation.generation != side.domain.generation) {
      yield ScopeMigrationIssue('PERSISTENT_IDENTITY_MISMATCH', path);
    }
    if (observation.routingEpoch != routingEpoch) {
      yield ScopeMigrationIssue('ROUTING_EPOCH_MISMATCH', path);
    }
    if (observation.checkpointVersion != checkpointVersion) {
      yield ScopeMigrationIssue('CHECKPOINT_VERSION_MISMATCH', path);
    }
    if (observation.schemaVersion != spec.schemaVersion ||
        observation.codecVersion != spec.codecVersion) {
      yield ScopeMigrationIssue('CHECKPOINT_COMPATIBILITY_MISMATCH', path);
    }
    if (!observation.historyComplete) {
      yield ScopeMigrationIssue('CHECKPOINT_HISTORY_INCOMPLETE', path);
    }
  }
}

final class ScopeMigrationIssue {
  final String code;
  final String path;

  const ScopeMigrationIssue(this.code, this.path);

  Map<String, String> toJson() => {'code': code, 'path': path};
}

final class ScopeMigrationPreview {
  final ScopeMigrationPlan plan;
  final ScopeMigrationEvidence evidence;
  final List<ScopeMigrationIssue> issues;

  const ScopeMigrationPreview._(this.plan, this.evidence, this.issues);

  bool get readyForReview => issues.isEmpty;

  Map<String, Object> toJson() => {
        'migration': plan.describe(),
        'status': readyForReview ? 'readyForReview' : 'blocked',
        'sourceCheckpointVersion': evidence.source.checkpointVersion,
        'targetCheckpointVersion': evidence.target.checkpointVersion,
        'issues': issues.map((issue) => issue.toJson()).toList(),
        'observationsVerifiedAgainstLiveState': false,
        'executionAllowed': false,
      };
}

({List<ScopeMigrationPlan> plans, List<Diagnostic> diagnostics})
    resolveScopeMigrationPlans(
  BlueprintDocument blueprint,
  List<ServiceStateDomain> stateDomains,
  Map<String, DataScope> stateScopes,
  Map<String, String?> processByService,
) {
  if (!blueprint.extensions.containsKey(ScopeMigrationSpec.extensionKey)) {
    return (plans: const [], diagnostics: const []);
  }
  final diagnostics = <Diagnostic>[];
  void reject(String? id, String reason) {
    final root = 'extensions.${ScopeMigrationSpec.extensionKey}';
    diagnostics.add(
      Diagnostic(
        code: ScopeMigrationSpec.diagnosticCode,
        path: id == null ? root : '$root.$id',
        relatedIds: id == null ? const [] : [id],
        severity: DiagnosticSeverity.error,
        explanation: reason,
        blocking: true,
      ),
    );
  }

  final List<ScopeMigrationSpec> specs;
  try {
    specs = ScopeMigrationSpec.readAll(blueprint);
  } on FormatException catch (failure) {
    reject(null, failure.message);
    return (plans: const [], diagnostics: List.unmodifiable(diagnostics));
  }

  final domains = {for (final domain in stateDomains) domain.id: domain};
  ScopeMigrationSide? side(String id) {
    final domain = domains[id];
    final scope = stateScopes[id];
    if (domain == null || scope == null) return null;
    final process = processByService[domain.owner];
    if (process == null) return null;
    return ScopeMigrationSide._(domain, scope, process);
  }

  final plans = <ScopeMigrationPlan>[];
  final targetEpochs = <(String, int)>{};
  for (final spec in specs) {
    final source = side(spec.sourceDomainRef);
    final target = side(spec.targetDomainRef);
    if (source == null ||
        target == null ||
        source.scope.id == target.scope.id) {
      reject(spec.id, '迁移需要两个不同作用域中的已绑定持久域及各自明确的负责进程。');
      continue;
    }
    if (!targetEpochs.add((target.domain.id, spec.nextTargetRoutingEpoch))) {
      reject(spec.id, '多个迁移意图竞争同一目标持久域的下一路由版本。');
      continue;
    }
    plans.add(ScopeMigrationPlan._(blueprint.project.id, spec, source, target));
  }
  return (
    plans: List.unmodifiable(plans),
    diagnostics: List.unmodifiable(diagnostics),
  );
}
