/// 监控 profile 的原始 JSON 字段检查，在通用读取器丢弃未知键之前执行。
/// 不回显输入值、字段名或潜在凭据；其他 profile 保留原有读取行为。
void validateMonitorBlueprintInput(Map<String, dynamic> json) {
  final requirements = json['requirements'];
  if (requirements is! Map || requirements['nodes'] is! List) return;
  final selected = (requirements['nodes'] as List).whereType<Map>().any((n) =>
      n['id'] == 'monitor.jvm-local' ||
      n['id'] == 'ops.local' ||
      n['attributes'] is Map &&
          (n['attributes']['runtimeProfile'] == 'monitor.jvm-local-v1' ||
              n['attributes']['runtimeProfile'] == 'ops.local-v1'));
  if (!selected) return;
  _keys(json,
      'schema schemaVersion catalogVersion project requirements architecture selections configuration contracts bindings artifacts repositories decisions openQuestions composition extensions editorView');
  _keys(json['project'], 'id name description coordinates status');
  if (json['project'] is Map) _status(json['project']['status']);
  _keys(requirements,
      'rawDescription nodes edges acceptanceCases openQuestionRefs');
  for (final n in requirements['nodes'] as List) {
    _keys(n,
        'id description decision ownerRef stateRefs constraintRefs acceptanceRefs attributes');
  }
  for (final c in (requirements['acceptanceCases'] as List? ?? const [])) {
    _keys(c, 'id requirementRef title kind steps assertions');
  }
  final architecture = json['architecture'];
  _keys(architecture,
      'regions roles deployments instanceGroups endpoints links protocols dataDomains configSets executionDomains pools tasks integrations environments placements messageContracts components');
  if (architecture is Map) {
    for (final entries in architecture.values.whereType<List>()) {
      for (final object in entries) {
        _keys(object, 'id kind name scope scopeRef refs attributes status');
        if (object is Map) _status(object['status']);
      }
    }
  }
  for (final b in (json['bindings'] as List? ?? const [])) {
    _keys(b,
        'contractRef providerId moduleId artifactRef templateRef generatedFiles verificationRefs');
  }
  for (final a in (json['artifacts'] as List? ?? const [])) {
    _keys(a,
        'id kind version digest relativeRoot repositoryId url ref credentialRef license metadata');
  }
}

void _status(Object? value) =>
    _keys(value, 'decision tool implementation verification');
void _keys(Object? value, String allowed) {
  if (value is Map &&
      value.keys.any((key) => !allowed.split(' ').contains(key))) {
    throw const FormatException('监控蓝图包含未知字段。');
  }
}
