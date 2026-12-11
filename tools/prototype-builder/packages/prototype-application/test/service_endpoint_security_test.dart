import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';
import 'service_process_assembly_test.dart' show twoProcesses;

void main() {
  const editing = ServiceDesignEditing();
  test('TLS是独立端点选择，地址端口修改保留，旧明文不能远端暴露', () {
    var blueprint = editing.configureEndpoint(twoProcesses(),
        roleId: 'role.alpha', transport: 'tcp', enabled: true, host: '0.0.0.0');
    expect(ServiceAssemblyPlan.resolve(blueprint).valid, isFalse);
    blueprint = editing.configureEndpoint(blueprint,
        roleId: 'role.alpha',
        transport: 'tcp',
        enabled: true,
        security: ServiceEndpointSecurity.tls,
        host: '0.0.0.0');
    expect(ServiceAssemblyPlan.resolve(blueprint).diagnostics, isEmpty);
    blueprint = editing.configureEndpoint(blueprint,
        roleId: 'role.alpha',
        transport: 'tcp',
        enabled: true,
        host: '192.0.2.20',
        port: 8443);
    final endpoint = blueprint.architecture.endpoints
        .singleWhere((e) => e.attributes['ownerRef'] == 'role.alpha');
    expect(ServiceEndpointSecurity.read(endpoint), ServiceEndpointSecurity.tls);
    final roundtrip =
        const BlueprintCodec().decode(const BlueprintCodec().encode(blueprint));
    expect(ServiceAssemblyPlan.resolve(roundtrip).diagnostics, isEmpty);
  });
  test('显式null和未知安全值拒绝且地址编辑不覆盖；用户明确选择后恢复', () {
    for (final value in [null, 'unknown']) {
      final json = jsonDecode(jsonEncode(twoProcesses().toJson()))
          as Map<String, dynamic>;
      ((json['architecture']['endpoints'] as List).first['attributes']
          as Map)['security'] = value;
      var blueprint = BlueprintDocument.fromJson(json);
      expect(ServiceAssemblyPlan.resolve(blueprint).valid, isFalse);
      blueprint = editing.configureEndpoint(blueprint,
          roleId: 'role.alpha', transport: 'tcp', enabled: true, port: 8443);
      expect(ServiceAssemblyPlan.resolve(blueprint).valid, isFalse);
      blueprint = editing.configureEndpoint(blueprint,
          roleId: 'role.alpha',
          transport: 'tcp',
          enabled: true,
          security: ServiceEndpointSecurity.plaintext);
      expect(ServiceAssemblyPlan.resolve(blueprint).valid, isTrue);
    }
  });
  test('明确绑定地址规则不解析DNS或混淆URL；TLS不代表自动选择网络', () {
    for (final address in ['127.0.0.1', '::1', 'localhost']) {
      expect(ServiceEndpointSecurity.plaintext.acceptsAddress(address), isTrue);
      expect(ServiceEndpointSecurity.tls.acceptsAddress(address), isTrue);
    }
    for (final address in ['0.0.0.0', '192.0.2.20', '::', '2001:db8::1']) {
      expect(
          ServiceEndpointSecurity.plaintext.acceptsAddress(address), isFalse);
      expect(ServiceEndpointSecurity.tls.acceptsAddress(address), isTrue);
    }
    for (final address in [
      '',
      ' 127.0.0.1',
      'localhost.',
      'server.example',
      '[::1]',
      'fe80::1%1',
      '256.0.0.1',
      '1.2.3'
    ]) {
      expect(ServiceEndpointSecurity.tls.acceptsAddress(address), isFalse,
          reason: address);
    }
    final b = twoProcesses();
    final removed = editing.configureEndpoint(b,
        roleId: 'role.alpha',
        transport: 'tcp',
        enabled: false,
        security: ServiceEndpointSecurity.tls);
    expect(removed.architecture.endpoints, hasLength(1));
    expect(ServiceAssemblyPlan.resolve(removed).valid, isFalse);
  });
}
