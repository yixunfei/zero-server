import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import '../tool/rpc_acceptance_fixtures.dart';
import '../tool/rpc_acceptance_profile.dart';

/// 独立Dart进程只检验专项编排；不实现Java/Kafka，也不充当真实provider证据。
const rpcFixtureJava = r'''
import 'dart:async';
import 'dart:convert';
import 'dart:io';
Future<void> main(List<String> args) async {
  final main=Platform.environment['FIXTURE_MAIN']!;
  final selectedMonitor=Platform.environment['FIXTURE_MONITOR']=='true';
  final custom=main.startsWith('example.');
  final role=custom?(main.endsWith('CustomProvider')?'provider':'caller'):args.first;
  final marker=selectedMonitor?'RPC_MONITOR_FAILED':'QUERY_FAILED';
  void fail(){stderr.writeln('$marker ZERO-RPC-INVALID-REQUEST');exit(1);}
  final config=Platform.environment['ZERO_RPC_CONFIG_FILE'];
  if(config==null || !(await File(config).readAsString()).contains('role=$role'))fail();
  if(selectedMonitor && Platform.environment['ZERO_MONITOR_BEARER_TOKEN']==null)fail();
  String? input;
  if(!custom && role=='caller') {
    final file=File(args.last);final bytes=await file.readAsBytes();
    if(bytes.length>4096)fail();
    try{input=utf8.decode(bytes);}on Object{fail();}
  }
  final leak=Platform.environment['FIXTURE_LEAK'];if(leak!=null)stdout.writeln(leak);
  HttpServer? http;
  if(selectedMonitor) {
    http=await HttpServer.bind(InternetAddress.loopbackIPv4,0);
    http.listen((request) async {
      if(request.headers.value('Authorization')!='Bearer ${Platform.environment['ZERO_MONITOR_BEARER_TOKEN']}')request.response.statusCode=401;
      else request.response.write(request.uri.path=='/metrics'?'zero_monitor_ready 1.0\nzero_jvm_memory_used_bytes 100\n':'ready');
      await request.response.close();
    });
    stdout.writeln('MONITOR_LISTEN 127.0.0.1:${http.port}');
  }
  final state=File('${Directory.current.parent.path}/slow-stage');
  Timer? observation;
  if(role=='provider') {
    stdout.writeln(custom?'USER_PROVIDER_READY':'QUERY_REGISTERED');
    if(custom) {
      var observed=false;
      observation=Timer.periodic(const Duration(milliseconds:10),(_){
        if(!observed && state.existsSync()){observed=true;stdout.writeln('USER_SLOW_STARTED');}
      });
      await for(final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
        if(line=='complete'){stdout.writeln('USER_INFLIGHT 1');stdout.writeln('USER_SLOW_COMPLETED');}
      }
    } else await stdin.drain<void>();
  } else if(custom) {
    stdout.writeln('USER_CALLER_READY');var sequence=0;
    await for(final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      sequence++;
      if(line=='slow'){await state.writeAsString('pending');await Future<void>.delayed(const Duration(milliseconds:100));}
      if(line=='reject' || line=='slow' || line=='during-outage')stdout.writeln('USER_FAILED $sequence ZERO-RPC-REQUEST-TIMEOUT');
      else stdout.writeln('USER_OK $sequence ${base64.encode(utf8.encode('user:$line'))}');
      stdout.writeln('USER_PENDING $sequence 0');
    }
  } else {
    if(input=='no-provider') {
      await Future<void>.delayed(const Duration(milliseconds:500));
      await http?.close(force:true);fail();
    }
    stdout.writeln('QUERY_OK ${base64.encode(utf8.encode(input!))}');
  }
  observation?.cancel();await http?.close(force:true);
  if(custom)stdout.writeln(role=='provider'?'USER_PROVIDER_CLOSED':'USER_CALLER_CLOSED');
  else {stdout.writeln('QUERY_PENDING 0');stdout.writeln('QUERY_CLOSED');}
}
''';

class RpcFixtureAdapter extends IoProcessAdapter {
  final String script;
  final bool monitor;
  final String? leak;
  RpcFixtureAdapter(this.script, {this.monitor = false, this.leak});

  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
          {required String workingDirectory,
          Map<String, String>? environment,
          bool includeParentEnvironment = true}) =>
      super.start(Platform.resolvedExecutable, [script, ...arguments.skip(3)],
          workingDirectory: workingDirectory,
          environment: {
            ...?environment,
            'FIXTURE_MAIN': arguments[2],
            'FIXTURE_MONITOR': '$monitor',
            if (leak != null) 'FIXTURE_LEAK': leak!
          },
          includeParentEnvironment: false);
}

BlueprintDocument rpcFixtureBlueprint(bool monitor) {
  const base = BlueprintDocument(
      project: ProjectSpec(id: 'rpc-fixture', name: '专项编排fixture'));
  return monitor
      ? const RpcMonitorRequirementUseCase()
          .apply(base, MonitorSchema.parse('{}'))
      : const RpcQueryRequirementUseCase().apply(base);
}

Future<void> createRpcFixtureProject(String root, String role,
    {bool monitor = false}) async {
  final blueprint = rpcFixtureBlueprint(monitor);
  final profile = RpcAcceptanceProfile.resolve(
      monitor ? rpcMonitorProfileId : rpcQueryProfileId, blueprint);
  final files = {
    'blueprint.json': const BlueprintCodec().encode(blueprint),
    'reports/repository-source.json':
        jsonEncode({'snapshotSha256': 'a' * 64, 'version': 'fixture-only'}),
    profile.implementationReport: jsonEncode({
      'diagnosticLogging': {'fixture': true}
    }),
    if (monitor) 'monitor-schema.json': MonitorSchema.parse('{}').toText(),
  };
  for (final item in files.entries) {
    final file = File(path.join(root, item.key));
    await file.parent.create(recursive: true);
    await file.writeAsString(item.value);
  }
  final ownership = OwnershipManifest(
      projectId: blueprint.project.id,
      profileId: profile.id,
      files: [
        for (final item in files.entries)
          FileOwnershipEntry(
              path: item.key,
              sha256: sha256.convert(utf8.encode(item.value)).toString(),
              sourceRef: 'fixture-only')
      ]);
  final state = File(path.join(root, '.prototype-builder', 'ownership.json'));
  await state.parent.create(recursive: true);
  await state.writeAsString(jsonEncode(ownership.toJson()));
  final sources = rpcAcceptanceFiles(role, monitor: monitor);
  for (final item in sources.entries) {
    final file = File(path.join(root, item.key));
    await file.parent.create(recursive: true);
    await file.writeAsString(item.value);
  }
  for (final main in [
    profile.mainClass,
    role == 'provider'
        ? 'example.rpcacceptance.CustomProvider'
        : 'example.rpcacceptance.InteractiveCaller'
  ]) {
    final file = File(
        path.join(root, 'target/classes/${main.replaceAll('.', '/')}.class'));
    await file.parent.create(recursive: true);
    await file.writeAsBytes([0]);
  }
  await Directory(path.join(root, 'target/dependency')).create(recursive: true);
}

Future<File> createRpcFixtureSettings(Directory root,
    {bool monitor = false}) async {
  for (final role in ['provider', 'caller']) {
    await createRpcFixtureProject(path.join(root.path, role), role,
        monitor: monitor);
  }
  final key = File(path.join(root.path, 'hmac.bin'));
  await key.writeAsBytes(List.filled(32, 1));
  for (final role in ['provider', 'caller'])
    await File(path.join(root.path, '$role.properties')).writeAsString(
        'role=$role\npassword=${'A' * 48}\nhmacKeyFile=${key.path}\nbootstrap=localhost:19093\nnamespace=fixture\nexpiresAt=${DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String()}\n');
  final settings = File(path.join(root.path, 'settings.json'));
  await settings.writeAsString(jsonEncode({
    'providerDirectory': path.join(root.path, 'provider'),
    'callerDirectory': path.join(root.path, 'caller'),
    'providerConfig': path.join(root.path, 'provider.properties'),
    'callerConfig': path.join(root.path, 'caller.properties'),
    'timeoutSeconds': 10,
  }));
  return settings;
}
