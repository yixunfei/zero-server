/// GM profile 的原始 JSON 字段守卫；在通用解析丢弃未知字段前执行。
void validateGmBlueprintInput(Map<String, dynamic> json) {
  final requirements = json['requirements'];
  if (requirements is! Map || requirements['nodes'] is! List) return;
  final selected = (requirements['nodes'] as List).whereType<Map>().any(
      (node) =>
          node['id'] == 'gm.maintenance-local' ||
          node['id'] == 'ops.local' ||
          node['id'] == 'ops.config-local' ||
          node['attributes'] is Map &&
              const {'gm.maintenance-local-v1', 'ops.local-v1', 'ops.config-local-v1'}
                  .contains(node['attributes']['runtimeProfile']));
  if (!selected) return;
  _keys(json,
      'schema schemaVersion catalogVersion project requirements architecture selections configuration contracts bindings artifacts repositories decisions openQuestions composition extensions editorView');
  _keys(json['project'], 'id name description coordinates status');
  if (json['project'] is Map)
    _keys(
        json['project']['status'], 'decision tool implementation verification');
  _keys(requirements,
      'rawDescription nodes edges acceptanceCases openQuestionRefs');
  for (final node in requirements['nodes'] as List) {
    _keys(node,
        'id description decision ownerRef stateRefs constraintRefs acceptanceRefs attributes');
  }
  for (final item in (requirements['acceptanceCases'] as List? ?? const [])) {
    _keys(item, 'id requirementRef title kind steps assertions');
  }
  final architecture = json['architecture'];
  _keys(architecture,
      'regions roles deployments instanceGroups endpoints links protocols dataDomains configSets executionDomains pools tasks integrations environments placements messageContracts components');
  if (architecture is Map) {
    for (final values in architecture.values.whereType<List>()) {
      for (final object in values) {
        _keys(object, 'id kind name scope scopeRef refs attributes status');
        if (object is Map)
          _keys(object['status'], 'decision tool implementation verification');
      }
    }
  }
  for (final binding in (json['bindings'] as List? ?? const [])) {
    _keys(binding,
        'contractRef providerId moduleId artifactRef templateRef generatedFiles verificationRefs');
  }
  for (final artifact in (json['artifacts'] as List? ?? const [])) {
    _keys(artifact,
        'id kind version digest relativeRoot repositoryId url ref credentialRef license metadata');
  }
}

void _keys(Object? value, String allowed) {
  if (value is Map &&
      value.keys.any((key) => !allowed.split(' ').contains(key))) {
    throw const FormatException('GM 蓝图包含未知字段。');
  }
}
