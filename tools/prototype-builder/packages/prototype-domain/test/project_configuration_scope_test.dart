import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

ConfigValue setting(String? reference, int value,
        {ScopeKind scope = ScopeKind.project}) =>
    ConfigValue(
        path: 'runtime.memory.records',
        type: 'int',
        value: value,
        unit: '条',
        source: 'test',
        scope: scope,
        scopeRef: reference);

List<Diagnostic> configIssues(List<ConfigValue> values) =>
    const BlueprintValidator()
        .validate(BlueprintDocument(
          project: const ProjectSpec(id: 'project.actual', name: '当前项目'),
          architecture: const ArchitectureBlueprint(
            roles: [
              BlueprintObject(
                  id: 'role.player',
                  kind: 'role',
                  name: '数据服务',
                  scope: ScopeKind.role),
              BlueprintObject(
                  id: 'role.legacy',
                  kind: 'role',
                  name: '旧职责',
                  scope: ScopeKind.project),
            ],
            deployments: [
              BlueprintObject(
                  id: 'process.main',
                  kind: 'deployment',
                  name: '主进程',
                  scope: ScopeKind.deployment)
            ],
          ),
          configuration: values,
        ))
        .where((issue) => issue.code.startsWith('CONFIG-'))
        .toList();

void main() {
  test('省略引用和实际项目ID分别合法且不会查询架构对象', () {
    for (final reference in [null, 'project.actual']) {
      expect(configIssues([setting(reference, 100)]), isEmpty);
    }
  });

  test('项目默认两种表示属于同一位置，冲突不受声明顺序影响', () {
    for (final values in [
      [setting(null, 100), setting('project.actual', 200)],
      [setting('project.actual', 200), setting(null, 100)],
    ]) {
      final issues = configIssues(values);
      expect(issues.single.code, 'CONFIG-02');
      expect(issues.single.blocking, isTrue);
    }
  });

  test('其他项目或架构对象都不能冒充当前项目，空字符串不是省略引用', () {
    for (final reference in [
      'project.other',
      'role.player',
      'role.legacy',
      ''
    ]) {
      final issues = configIssues([setting(reference, 100)]);
      expect(issues.single.code, 'CONFIG-01', reason: reference);
      expect(issues.single.blocking, isTrue);
    }
  });

  test('对象覆盖仍要求存在且scope精确匹配，项目默认不冒充角色或部署', () {
    expect(configIssues([setting('role.player', 100, scope: ScopeKind.role)]),
        isEmpty);
    expect(
        configIssues(
            [setting('process.main', 100, scope: ScopeKind.deployment)]),
        isEmpty);
    expect(
        configIssues([setting('role.player', 100, scope: ScopeKind.deployment)])
            .single
            .code,
        'CONFIG-03');
    expect(
        configIssues([setting('role.missing', 100, scope: ScopeKind.role)])
            .single
            .code,
        'CONFIG-01');
    expect(
        configIssues([setting('project.actual', 100, scope: ScopeKind.role)])
            .single
            .code,
        'CONFIG-01');
  });
}
