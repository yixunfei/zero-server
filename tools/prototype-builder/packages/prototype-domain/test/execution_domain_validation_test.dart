import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const actor = BlueprintObject(
    id: 'role.actor',
    kind: 'role',
    name: 'Actor',
    scope: ScopeKind.role,
  );

  BlueprintDocument document(List<BlueprintObject> domains) =>
      BlueprintDocument(
        project: const ProjectSpec(id: 'exec', name: 'Exec'),
        architecture: ArchitectureBlueprint(
          roles: const [actor],
          executionDomains: domains,
        ),
      );

  BlueprintObject domain(
    String id, {
    String? ownerRef = 'role.actor',
    String? model = 'singleThreadMailbox',
    String? shardKey = 'userId',
    String? mailbox = 'persistent',
    String? stateBacking = 'snapshotLog',
    String? fencing = 'epoch',
  }) =>
      BlueprintObject(
        id: id,
        kind: 'executionDomain',
        name: id,
        scope: ScopeKind.executionDomain,
        attributes: {
          if (ownerRef != null) 'ownerRef': ownerRef,
          if (model != null) 'model': model,
          if (shardKey != null) 'shardKey': shardKey,
          if (mailbox != null) 'mailbox': mailbox,
          if (stateBacking != null) 'stateBacking': stateBacking,
          if (fencing != null) 'fencing': fencing,
        },
      );

  List<Diagnostic> execDiagnostics(BlueprintDocument blueprint) => [
        for (final diagnostic in const BlueprintValidator().validate(blueprint))
          if (diagnostic.code.startsWith('EXEC-')) diagnostic,
      ];

  test('accepts a complete single-thread execution domain', () {
    expect(execDiagnostics(document([domain('execution.actor')])), isEmpty);
  });

  test('reports a missing shard key for a single-thread mailbox', () {
    final diagnostics = execDiagnostics(
      document([domain('execution.actor', shardKey: null)]),
    );
    expect(diagnostics, hasLength(1));
    expect(diagnostics.single.code, 'EXEC-03');
    expect(diagnostics.single.explanation, contains('分片键'));
  });

  test('reports a persistent mailbox without a state backend', () {
    final diagnostics = execDiagnostics(
      document([domain('execution.actor', stateBacking: null)]),
    );
    expect(diagnostics, hasLength(1));
    expect(diagnostics.single.code, 'EXEC-03');
    expect(diagnostics.single.explanation, contains('状态后端'));
  });

  test('reports lease fencing without a lease capability', () {
    final diagnostics = execDiagnostics(
      document([domain('execution.actor', fencing: 'lease+epoch')]),
    );
    expect(diagnostics, hasLength(1));
    expect(diagnostics.single.code, 'EXEC-03');
    expect(diagnostics.single.explanation, contains('租约'));
  });

  test('reports an unknown owner and an invalid model', () {
    final diagnostics = execDiagnostics(
      document([
        domain('execution.actor', ownerRef: 'role.ghost'),
        domain('execution.bad', model: 'threadPerRequest'),
      ]),
    );
    expect(
      diagnostics.map((item) => item.code),
      containsAll(['EXEC-01', 'EXEC-02']),
    );
  });
}
