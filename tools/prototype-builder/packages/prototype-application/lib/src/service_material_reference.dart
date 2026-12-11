import 'package:prototype_domain/prototype_domain.dart';

/// 一个实际装配的受保护文件入口。设计只能指定覆盖键，不能携带文件或秘密。
class ServiceMaterialReference {
  static const attribute = 'materialAliases';
  static const externalPrefix = 'material.';
  static const identityField = 'credentialsFile';
  static const stateField = 'state.credentialsFile';
  static const discoveryField = 'discovery.credentialsFile';
  static const rpcField = 'rpc.credentialsFile';
  static final _alias = RegExp(r'^[a-z][a-z0-9-]{0,31}$');
  static final _query = RegExp(
    r'^stateQuery\.[A-Za-z0-9][A-Za-z0-9_.-]{0,95}\.credentialsFile$',
  );
  static final _directTrust = RegExp(
    r'^(?:https|grpcTls)\.trust\.[A-Za-z0-9][A-Za-z0-9_.-]{0,95}\.certificateFile$',
  );

  final String roleId;
  final String roleName;
  final String field;
  final String? alias;
  final String? linkId;

  const ServiceMaterialReference._(
    this.roleId,
    this.roleName,
    this.field,
    this.alias, [
    this.linkId,
  ]);

  String get key => '$roleId.$field';
  String get externalKey => alias == null ? key : '$externalPrefix$alias';
  bool get tls =>
      field.startsWith('tcp.tls.') || field.startsWith('websocket.tls.') ||
      field.startsWith('kcp.tls.') || field.startsWith('http.tls.');
  String get label => switch (field) {
        identityField => '业务接入身份',
        stateField => 'PostgreSQL 状态写入',
        discoveryField => 'Nacos 发现',
        rpcField => 'Kafka 调用身份与签名',
        'tcp.tls.keyStoreFile' => 'TCP 证书库',
        'tcp.tls.passwordFile' => 'TCP 证书库口令文件',
        'websocket.tls.keyStoreFile' => 'WebSocket 证书库',
        'websocket.tls.passwordFile' => 'WebSocket 证书库口令文件',
        'kcp.tls.keyStoreFile' => 'KCP 控制端证书库',
        'kcp.tls.passwordFile' => 'KCP 控制端证书库口令文件',
        'http.tls.keyStoreFile' => 'Web 入口证书库',
        'http.tls.passwordFile' => 'Web 入口证书库口令文件',
        'https.tls.keyStoreFile' => 'HTTPS 接收端证书库',
        'https.tls.passwordFile' => 'HTTPS 证书库口令文件',
        'grpcTls.tls.keyStoreFile' => 'gRPC TLS 接收端证书库',
        'grpcTls.tls.passwordFile' => 'gRPC TLS 证书库口令文件',
        _ when _directTrust.hasMatch(field) => '直连目标信任证书',
        _ when linkId != null => '直连签名密钥',
        _ => '状态原结果只读查询',
      };

  static bool validAlias(String value) => _alias.stringMatch(value) == value;

  static bool supportsField(String field) =>
      const {
        identityField,
        stateField,
        discoveryField,
        rpcField,
        'tcp.tls.keyStoreFile',
        'tcp.tls.passwordFile',
        'websocket.tls.keyStoreFile',
        'websocket.tls.passwordFile',
        'kcp.tls.keyStoreFile',
        'kcp.tls.passwordFile',
        'http.tls.keyStoreFile',
        'http.tls.passwordFile',
        'https.tls.keyStoreFile',
        'https.tls.passwordFile',
        'grpcTls.tls.keyStoreFile',
        'grpcTls.tls.passwordFile',
      }.contains(field) ||
      _query.stringMatch(field) == field ||
      _directTrust.stringMatch(field) == field;

  static String stateQueryField(String target) =>
      'stateQuery.$target.credentialsFile';

  static String directTrustField(
          ServiceCallTransport transport, String target) =>
      '${transport.name}.trust.$target.certificateFile';

  static Iterable<String> directSigningKeys(ServiceCallLink call) sync* {
    final route = call.direct!;
    yield '${call.source}.${route.materialField(call.id, outbound: true)}';
    yield '${call.target}.${route.materialField(call.id, outbound: false)}';
  }

  static Iterable<String> directTlsFields(
      ServiceCallLink call, String service) sync* {
    if (!call.transport.encrypted) return;
    if (service == call.source) {
      yield directTrustField(call.transport, call.target);
    } else if (service == call.target) {
      yield '${call.transport.name}.tls.keyStoreFile';
      yield '${call.transport.name}.tls.passwordFile';
    }
  }

  static Iterable<String> callKeys(ServiceCallLink call) sync* {
    if (call.direct != null) {
      yield* directSigningKeys(call);
      for (final id in [call.source, call.target]) {
        for (final field in directTlsFields(call, id)) {
          yield '$id.$field';
        }
      }
      return;
    }
    if (call.transport != ServiceCallTransport.kafka) return;
    yield '${call.source}.$rpcField';
    yield '${call.target}.$rpcField';
    if (call.discoverTarget) {
      yield '${call.source}.$discoveryField';
      yield '${call.target}.$discoveryField';
    }
    if (call.stateDomainRef != null) {
      yield '${call.source}.${stateQueryField(call.target)}';
    }
  }

  static Map<String, ServiceMaterialReference> resolve(
    Iterable<ServiceDesign> services,
    Iterable<ServiceStateDomain> stateDomains,
    Iterable<ServiceCallLink> calls,
    Map<String, List<BlueprintObject>> endpoints,
    List<Diagnostic> diagnostics, {
    Set<String> kafkaServices = const {},
  }) {
    final result = <String, ServiceMaterialReference>{};
    final claimed = <String, List<ServiceMaterialReference>>{};
    final rpc = calls
        .where((call) => call.transport == ServiceCallTransport.kafka)
        .toList();
    final direct = <String, List<ServiceCallLink>>{};
    for (final call in calls.where((call) => call.direct != null)) {
      (direct[call.source] ??= []).add(call);
      (direct[call.target] ??= []).add(call);
    }
    for (final service in services) {
      final aliases = _readAliases(service, diagnostics);
      if (!service.remote) continue;
      final fields = <String>{
        identityField,
        if (service.nacosDiscovery) discoveryField,
        if (stateDomains.any((domain) => domain.owner == service.id))
          stateField,
        for (final call in rpc)
          if (call.source == service.id && call.stateDomainRef != null)
            stateQueryField(call.target),
        if (kafkaServices.contains(service.id) || rpc.any(
          (call) => call.source == service.id || call.target == service.id,
        ))
          rpcField,
        for (final call in direct[service.id] ?? const <ServiceCallLink>[])
          ...directTlsFields(call, service.id),
      };
      for (final endpoint
          in endpoints[service.id] ?? const <BlueprintObject>[]) {
        final transport = endpoint.attributes['transport'];
        if (endpoint.attributes['security'] ==
                ServiceEndpointSecurity.tls.name &&
            const {'tcp', 'websocket', 'kcp', 'http'}.contains(transport)) {
          fields.addAll([
            '$transport.tls.keyStoreFile',
            '$transport.tls.passwordFile',
          ]);
        }
      }
      final references = [
        for (final field in fields)
          ServiceMaterialReference._(
              service.id, service.name, field, aliases[field]),
        for (final call in direct[service.id] ?? const <ServiceCallLink>[])
          ServiceMaterialReference._(
            service.id,
            service.name,
            call.direct!
                .materialField(call.id, outbound: call.source == service.id),
            call.source == service.id
                ? call.direct!.outboundAlias
                : call.direct!.inboundAlias,
            call.id,
          ),
      ];
      for (final reference in references) {
        final previous = result[reference.key];
        if (previous != null) {
          for (final owner in [previous, reference]) {
            _reject(
              diagnostics,
              owner.roleId,
              '两个服务用途推导出同一个内部材料键，请修正服务稳定标识。',
              field: owner.field,
              linkId: owner.linkId,
            );
          }
          continue;
        }
        result[reference.key] = reference;
        claimed.putIfAbsent(reference.externalKey, () => []).add(reference);
      }
    }
    for (final group in claimed.values.where((owners) => owners.length > 1)) {
      for (final reference in group) {
        _reject(
          diagnostics,
          reference.roleId,
          '当前部署材料别名与另一用途重复，请使用不同名称。',
          field: reference.field,
          linkId: reference.linkId,
        );
      }
    }
    return Map.unmodifiable(result);
  }

  static Map<String, String> _readAliases(
    ServiceDesign service,
    List<Diagnostic> diagnostics,
  ) {
    if (!service.role.attributes.containsKey(attribute)) return const {};
    final raw = service.role.attributes[attribute];
    if (raw is! Map) {
      _reject(diagnostics, service.id, '部署材料别名需要按用途记录。');
      return const {};
    }
    final aliases = <String, String>{};
    for (final entry in raw.entries) {
      final field = entry.key;
      final alias = entry.value;
      if (field is! String || !supportsField(field)) {
        _reject(diagnostics, service.id, '有未知的部署材料用途，请核对来源。');
      } else if (alias is! String || !validAlias(alias)) {
        _reject(
          diagnostics,
          service.id,
          '部署材料别名需要 1–32 位小写字母、数字或横线，首位是字母。',
          field: field,
        );
      } else {
        aliases[field] = alias;
      }
    }
    return aliases;
  }

  static void _reject(
    List<Diagnostic> diagnostics,
    String role,
    String message, {
    String? field,
    String? linkId,
  }) =>
      diagnostics.add(
        Diagnostic(
          code: 'SERVICE-MATERIAL-01',
          severity: DiagnosticSeverity.error,
          path: linkId == null
              ? 'architecture.roles.$role.$attribute${field == null ? '' : '.$field'}'
              : 'architecture.links.$linkId',
          relatedIds: [if (linkId != null) linkId, role],
          explanation: message,
          blocking: true,
        ),
      );
}
