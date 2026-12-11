part of 'architecture_starter.dart';

/// 通用组件选择与派生。
///
/// 组件是独立于逻辑职责的设计对象；本文件只负责选择、归属、依赖缺口和
/// 反向引用，不实现真实数据库/消息代理/观测后端的 provisioning。
extension _ComponentComposition on _StarterBuilder {
  /// 选择用户显式组件，或从数据存储、观测、运营和消息派生推荐组件。
  ///
  /// 默认集合只覆盖蓝图已经声明的事实，不因为“常见”就默认加入搜索、数仓、
  /// CI/CD 等运营组件；这些仍需用户显式选择。
  List<String> _resolveComponentIds() {
    final explicit = request.components
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (!request.deriveDefaultComponents) return explicit..sort();
    if (explicit.isNotEmpty) return explicit..sort();

    final result = <String>{};
    if (_persistent) {
      for (final data in [..._spec.data, ..._capability.dataDomains]) {
        if (data.identityOnly && !request.includeIdentity) continue;
        final componentId = _componentIdForStore(data.store);
        if (componentId != null) result.add(componentId);
      }
      result.add('component.objectStore');
    }
    if (request.includeObservability) {
      result.addAll([
        'component.metrics',
        'component.logging',
        'component.tracing',
      ]);
    }
    if (request.includeOperations) result.add('component.configCenter');
    if (_capability.messages.any(
      (message) => message.message.dlq || message.message.semantic == 'event',
    )) {
      result.add('component.kafka');
    }
    if (_capability.capabilities.any(
      (capability) => capability.id == 'commerce.checkout',
    )) {
      result.add('component.paymentGateway');
    }
    if (_commercial &&
        !_monolith &&
        _activeSlots.any((slot) => slot.key == 'gateway')) {
      result.addAll(['component.apiGateway', 'component.configCenter']);
    }
    return result.toList()..sort();
  }

  /// 数据存储候选到组件的稳定映射；内嵌/内存存储不绑定外部组件。
  String? _componentIdForStore(String store) {
    if (store.contains('PostgreSQL')) return 'component.postgres';
    if (store.contains('MySQL')) return 'component.mysql';
    if (store.contains('MongoDB')) return 'component.mongodb';
    if (store.contains('Redis')) return 'component.redis';
    if (store.contains('对象存储')) return 'component.objectStore';
    if (store.contains('事件日志')) return 'component.kafka';
    return null;
  }

  String? _componentRefForStore(String store) {
    final id = _componentIdForStore(store);
    return id != null && _componentIds.contains(id) ? id : null;
  }

  void _buildComponents() {
    for (final id in _componentIds) {
      final definition = architectureComponentById(id);
      if (definition == null) {
        _diagnostics.add(
          Diagnostic(
            code: 'COMPONENT-00',
            severity: DiagnosticSeverity.gap,
            path: 'quickStart.components.$id',
            relatedIds: [id],
            explanation: '未知组件 $id 未生成组件对象；已保留为缺口。',
            suggestions: const ['在组件目录中登记该组件，或移除选择。'],
            blocking: false,
          ),
        );
        continue;
      }
      final deploymentRef = _componentDeploymentRef(definition);
      if (definition.requiresDeployment && deploymentRef == null) {
        _diagnostics.add(
          Diagnostic(
            code: 'COMPONENT-05',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.components.$id.deploymentRef',
            relatedIds: [id],
            explanation: '组件 ${definition.label} 需要项目内服务器承载，但当前拓扑'
                '没有可解析的部署；组件已生成但没有归属服务器。',
            suggestions: const ['补充对应服务器节点，或改为外部托管组件。'],
            blocking: false,
          ),
        );
      }
      for (final dependency in definition.dependencies) {
        if (!_componentIds.contains(dependency)) {
          _diagnostics.add(
            Diagnostic(
              code: 'COMPONENT-06',
              severity: DiagnosticSeverity.gap,
              path: 'architecture.components.$id.dependencies',
              relatedIds: [id, dependency],
              explanation: '组件 ${definition.label} 声明依赖 $dependency，但当前'
                  '选择没有该组件；依赖关系保留为缺口，不静默补全。',
              suggestions: const ['同时选择依赖组件，或调整组件实现。'],
              blocking: false,
            ),
          );
        }
      }
      _object(
        id,
        'component',
        definition.label,
        ScopeKind.component,
        target: _components,
        refs: [if (deploymentRef != null) deploymentRef],
        attributes: {
          'category': definition.category,
          'runtime': definition.runtime,
          'summary': definition.summary,
          'port': definition.defaultPort,
          'security': definition.security,
          'health': definition.health,
          'dependencies': definition.dependencies,
          'operationalCost': definition.operationalCost,
          if (deploymentRef != null) 'deploymentRef': deploymentRef,
          if (deploymentRef == null) 'ownerRef': 'external',
          if (definition.runtime == 'external') 'managedBy': 'provider',
          if (definition.runtime == 'managed') 'managedBy': 'managed-service',
          if (definition.runtime == 'selfHosted') 'managedBy': 'platform-team',
        },
      );
    }
  }

  String? _componentDeploymentRef(ArchitectureComponent definition) {
    if (!definition.requiresDeployment) return null;
    final preferred = 'deployment.${definition.defaultDeploymentKey}';
    if (_deployments.any((deployment) => deployment.id == preferred)) {
      return preferred;
    }
    const fallback = 'deployment.game';
    if (_deployments.any((deployment) => deployment.id == fallback)) {
      if (!_monolith && definition.defaultDeploymentKey.isNotEmpty) {
        _diagnostics.add(
          Diagnostic(
            code: 'COMPONENT-05',
            severity: DiagnosticSeverity.warning,
            path: 'architecture.components.${definition.id}.deploymentRef',
            relatedIds: [definition.id, preferred, fallback],
            explanation: '组件 ${definition.label} 的推荐部署 $preferred 不存在，'
                '已与主业务部署共同放置；容量、故障域和网络跳数需要重新评估。',
            suggestions: const ['增加对应服务器节点，或改用外部托管组件。'],
            blocking: false,
          ),
        );
      }
      return fallback;
    }
    return null;
  }

  /// 将已生成的数据域、消息和集成反向写入组件，便于总览与校验使用。
  void _linkComponentReferences() {
    final dataRefs = <String, List<String>>{};
    for (final data in _dataDomains) {
      final componentRef = data.attributes['componentRef'];
      if (componentRef is String && componentRef.isNotEmpty) {
        dataRefs.putIfAbsent(componentRef, () => []).add(data.id);
      }
    }
    final messageRefs = <String, List<String>>{};
    for (final message in _messageContracts) {
      final componentRef = message.attributes['brokerComponentRef'];
      if (componentRef is String && componentRef.isNotEmpty) {
        messageRefs.putIfAbsent(componentRef, () => []).add(message.id);
      }
    }
    final integrationRefs = <String, List<String>>{};
    for (final integration in _integrations) {
      final componentRef = integration.attributes['componentRef'];
      if (componentRef is String && componentRef.isNotEmpty) {
        integrationRefs.putIfAbsent(componentRef, () => []).add(integration.id);
      }
    }
    for (var index = 0; index < _components.length; index++) {
      final component = _components[index];
      final data = dataRefs[component.id];
      final messages = messageRefs[component.id];
      final integrations = integrationRefs[component.id];
      if (data == null && messages == null && integrations == null) continue;
      _components[index] = component.copyWith(
        attributes: {
          ...component.attributes,
          if (data != null) 'dataRefs': data,
          if (messages != null) 'messageRefs': messages,
          if (integrations != null) 'integrationRefs': integrations,
        },
      );
    }
  }
}
