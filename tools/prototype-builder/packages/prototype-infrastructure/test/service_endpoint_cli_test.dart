import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  const roleId = 'role.service';
  const tcpId = 'endpoint.role.service.tcp';
  const websocketId = 'endpoint.role.service.websocket';
  const editing = ServiceDesignEditing();
  const codec = BlueprintCodec();
  late Directory directory;
  late File source;
  late BlueprintDocument initial;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('service-endpoint-cli-');
    source = File('${directory.path}/input.json');
    initial = editing.save(
      const BlueprintDocument(
        project:
            ProjectSpec(id: 'service-endpoints', name: 'Service endpoints'),
      ),
      ServiceDesign(
        role: const BlueprintObject(
          id: roleId,
          kind: 'role',
          name: 'Service',
          scope: ScopeKind.role,
        ),
        location: ServiceRuntimeLocation.server,
        features: [],
      ),
    );
    source.writeAsStringSync(codec.encode(initial));
  });

  tearDown(() => directory.deleteSync(recursive: true));

  Future<ProcessResult> replay(List<Map<String, Object?>> steps, File output) {
    final commands = File('${directory.path}/commands.json')
      ..writeAsStringSync(jsonEncode(steps));
    return Process.run(
      Platform.resolvedExecutable,
      [
        'run',
        'tool/edit_service_modules.dart',
        'replay',
        source.path,
        commands.path,
        output.path,
      ],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  }

  Map<String, Object?> command(int revision, String transport) => {
        'op': 'configureEndpoint',
        'id': roleId,
        'baseRevision': revision,
        'transport': transport,
        'enabled': true,
        'host': '127.0.0.1',
        'port': 0,
      };

  test('replay creates, updates and removes the same listeners as the editor',
      () async {
    final output = File('${directory.path}/edited.json');
    final result = await replay([
      {...command(0, 'websocket'), 'security': 'tls'},
      {...command(1, 'tcp'), 'security': 'plaintext', 'port': 8200},
      {
        ...command(2, 'websocket'),
        'endpointId': websocketId,
        'host': '::1',
        'port': 8443,
      },
    ], output);
    expect(result.exitCode, 0, reason: '${result.stderr}');

    final websocket = editing.configureEndpoint(initial,
        roleId: roleId,
        transport: 'websocket',
        enabled: true,
        security: ServiceEndpointSecurity.tls);
    final both = editing.configureEndpoint(websocket,
        roleId: roleId,
        transport: 'tcp',
        enabled: true,
        security: ServiceEndpointSecurity.plaintext,
        port: 8200);
    final expected = editing.configureEndpoint(both,
        roleId: roleId,
        transport: 'websocket',
        enabled: true,
        endpointId: websocketId,
        host: '::1',
        port: 8443);
    final actual = codec.decode(output.readAsStringSync());
    expect(actual.architecture.toJson(), expected.architecture.toJson());
    expect(ServiceEndpointSecurity.read(actual.architecture.endpoints.last),
        ServiceEndpointSecurity.tls);
    expect(source.readAsStringSync(), codec.encode(initial));

    source = output;
    final removed = File('${directory.path}/removed.json');
    final removal = await replay([
      {...command(0, 'tcp'), 'endpointId': tcpId, 'enabled': false},
    ], removed);
    expect(removal.exitCode, 0, reason: '${removal.stderr}');
    final remaining = codec.decode(removed.readAsStringSync());
    expect(remaining.architecture.endpoints.map((endpoint) => endpoint.id),
        [websocketId]);
  });

  test('invalid protection or mismatched listener leaves a replay unwritten',
      () async {
    final output = File('${directory.path}/refused.json');
    final before = source.readAsStringSync();
    final unknown = await replay([
      command(0, 'tcp'),
      {...command(1, 'websocket'), 'security': null},
    ], output);
    expect(unknown.exitCode, 1);
    expect(unknown.stderr, contains('监听保护必须显式选择'));
    expect(output.existsSync(), isFalse);

    final crossTransport = await replay([
      command(0, 'tcp'),
      {...command(1, 'websocket'), 'endpointId': tcpId},
    ], output);
    expect(crossTransport.exitCode, 1);
    expect(crossTransport.stderr, contains('入口与当前服务或传输方式不匹配'));
    expect(output.existsSync(), isFalse);
    expect(source.readAsStringSync(), before);
  });
}
