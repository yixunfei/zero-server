import 'models.dart';
import 'module_instance.dart';

/// 用户声明的跨作用域迁移意图。版本与规则引用均由用户指定。
final class ScopeMigrationSpec {
  static const extensionKey = 'scopeMigrations';
  static const diagnosticCode = 'SCOPE-MIGRATION-01';
  static const maxVersion = 9007199254740991;
  static final _id = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]{0,95}$');

  final String id;
  final String sourceDomainRef;
  final String targetDomainRef;
  final int sourceRoutingEpoch;
  final int targetRoutingEpoch;
  final int sourceCheckpointVersion;
  final int targetCheckpointVersion;
  final String schemaVersion;
  final String codecVersion;
  final String? ruleRef;
  final String? aliasMappingRef;

  const ScopeMigrationSpec._({
    required this.id,
    required this.sourceDomainRef,
    required this.targetDomainRef,
    required this.sourceRoutingEpoch,
    required this.targetRoutingEpoch,
    required this.sourceCheckpointVersion,
    required this.targetCheckpointVersion,
    required this.schemaVersion,
    required this.codecVersion,
    required this.ruleRef,
    required this.aliasMappingRef,
  });

  int get nextTargetRoutingEpoch => targetRoutingEpoch + 1;

  static bool isIdentifier(Object? value) =>
      value is String && _id.hasMatch(value);
  static bool isVersion(Object? value) =>
      value is int && value >= 0 && value <= maxVersion;

  factory ScopeMigrationSpec.fromJson(Object? input) {
    const required = {
      'id',
      'sourceDomainRef',
      'targetDomainRef',
      'sourceRoutingEpoch',
      'targetRoutingEpoch',
      'sourceCheckpointVersion',
      'targetCheckpointVersion',
      'schemaVersion',
      'codecVersion',
    };
    const allowed = {...required, 'ruleRef', 'aliasMappingRef'};
    if (input is! Map ||
        !required.every(input.containsKey) ||
        !input.keys.every(allowed.contains) ||
        !isIdentifier(input['id']) ||
        !isIdentifier(input['sourceDomainRef']) ||
        !isIdentifier(input['targetDomainRef']) ||
        input['sourceDomainRef'] == input['targetDomainRef'] ||
        !isVersion(input['sourceRoutingEpoch']) ||
        !isVersion(input['targetRoutingEpoch']) ||
        input['targetRoutingEpoch'] == maxVersion ||
        !isVersion(input['sourceCheckpointVersion']) ||
        !isVersion(input['targetCheckpointVersion']) ||
        !isIdentifier(input['schemaVersion']) ||
        !isIdentifier(input['codecVersion']) ||
        (input.containsKey('ruleRef') && !isIdentifier(input['ruleRef'])) ||
        (input.containsKey('aliasMappingRef') &&
            !isIdentifier(input['aliasMappingRef']))) {
      throw const FormatException(
        '迁移意图需要两个不同的持久域、可推进的路由版本、检查点 schema 与 codec 版本。',
      );
    }
    return ScopeMigrationSpec._(
      id: input['id'] as String,
      sourceDomainRef: input['sourceDomainRef'] as String,
      targetDomainRef: input['targetDomainRef'] as String,
      sourceRoutingEpoch: input['sourceRoutingEpoch'] as int,
      targetRoutingEpoch: input['targetRoutingEpoch'] as int,
      sourceCheckpointVersion: input['sourceCheckpointVersion'] as int,
      targetCheckpointVersion: input['targetCheckpointVersion'] as int,
      schemaVersion: input['schemaVersion'] as String,
      codecVersion: input['codecVersion'] as String,
      ruleRef: input['ruleRef'] as String?,
      aliasMappingRef: input['aliasMappingRef'] as String?,
    );
  }

  static List<ScopeMigrationSpec> readAll(BlueprintDocument blueprint) {
    if (!blueprint.extensions.containsKey(extensionKey)) return const [];
    final input = blueprint.extensions[extensionKey];
    if (blueprint.schemaVersion != ModuleInstanceSpec.schemaVersion ||
        input is! List ||
        input.length > 32) {
      throw const FormatException('作用域迁移需要 schema 2.0.0，每个蓝图最多声明 32 条迁移。');
    }
    final migrations = input.map(ScopeMigrationSpec.fromJson).toList();
    if (migrations.map((migration) => migration.id).toSet().length !=
        migrations.length) {
      throw const FormatException('迁移意图标识必须唯一。');
    }
    return List.unmodifiable(migrations);
  }

  Map<String, Object> toJson() => {
    'id': id,
    'sourceDomainRef': sourceDomainRef,
    'targetDomainRef': targetDomainRef,
    'sourceRoutingEpoch': sourceRoutingEpoch,
    'targetRoutingEpoch': targetRoutingEpoch,
    'sourceCheckpointVersion': sourceCheckpointVersion,
    'targetCheckpointVersion': targetCheckpointVersion,
    'schemaVersion': schemaVersion,
    'codecVersion': codecVersion,
    if (ruleRef case final rule?) 'ruleRef': rule,
    if (aliasMappingRef case final mapping?) 'aliasMappingRef': mapping,
  };
}
