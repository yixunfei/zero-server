import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import '../tool/network_rpc_acceptance_config.dart';

/// 仅测试专项编排的独立Dart进程；没有Kafka/Java实现，不作为provider运行证据。
const networkRpcFixtureJavaReplacement = r'''
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
Future<void> main(List<String> args) async {
  final config = Platform.environment['FIXTURE_CONFIG'] == 'true';
  final monitor = Platform.environment['FIXTURE_MONITOR'] == 'true';
  final controlled = Platform.environment['FIXTURE_CONTROLLED'] == 'true' && Platform.environment['FIXTURE_CUSTOM'] == 'true';
  final state = File('${Directory.current.parent.path}/controlled-state.json');
  var inFlight = 0;
  var observedSequence = 0;
  Map<String,dynamic> readState() {
    try {return jsonDecode(state.readAsStringSync()) as Map<String,dynamic>;}
    on Object {return {};}
  }
  Timer? providerObservation;
  final role = args.isEmpty ? '' : args[0];
  void fail(String code) { stderr.writeln('NETWORK_RPC_QUERY_FAILED $code'); exit(1); }
  if (args.length != 1 + (config ? 1 : 0) + (monitor ? 1 : 0) || (role != 'provider' && role != 'caller')) fail('ZERO-RPC-INVALID-REQUEST');
  final file = Platform.environment['ZERO_RPC_CONFIG_FILE'];
  if (file == null || !(await File(file).readAsString()).contains('role=$role')) fail('ZERO-RPC-INVALID-REQUEST');
  if (monitor && Platform.environment['ZERO_MONITOR_BEARER_TOKEN'] == null) fail('ZERO-RPC-INVALID-REQUEST');
  if (config && !await File('${args[1]}/fixture.csv').exists()) fail('ZERO-CONFIG-IO-FAILED');
  if (Platform.environment['FIXTURE_HANG'] == 'true') { await Completer<void>().future; }
  final leaked = Platform.environment['FIXTURE_LEAK'];
  if (leaked != null) stdout.writeln(leaked);
  ServerSocket? business;
  HttpServer? http;
  if (monitor) {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen((request) async {
      if (request.headers.value('Authorization') != 'Bearer ${Platform.environment['ZERO_MONITOR_BEARER_TOKEN']}') request.response.statusCode = 401;
      else { request.response.statusCode = 200; request.response.write(request.uri.path == '/metrics' ? 'zero_monitor_ready 1.0\nzero_jvm_memory_used_bytes 100\n' : 'ready'); }
      await request.response.close();
    });
  }
  if (role == 'caller') {
    business = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    business.listen((socket) {
      final buffer = <int>[];
      socket.listen((chunk) async {
        buffer.addAll(chunk);
        if (buffer.length < 4) return;
        final length = ByteData.sublistView(Uint8List.fromList(buffer.sublist(0,4))).getUint32(0);
        if (buffer.length < length+4) return;
        final frame = buffer.sublist(4,4+length); var offset = 4;
        int uint() { var v=0; var shift=0; while(true) { final b=frame[offset++]; v|=(b&127)<<shift; if(b<128)return v; shift+=7; } }
        uint(); final version=uint(); uint(); uint(); uint(); uint();
        if(version!=1){socket.destroy(); return;}
        final id=frame.sublist(offset,offset+8); final text=utf8.decode(frame.sublist(offset+8));
        inFlight++;
        var reply=text.startsWith('absent-provider') ? 'ERROR\nZERO-RPC-REQUEST-TIMEOUT' : utf8.encode(text).length>4093 ? 'ERROR\nZERO-RPC-CODEC-FAILED' : 'OK\n${Platform.environment['FIXTURE_CUSTOM']=='true'?'user:':''}$text';
        if(controlled && text.startsWith('slow:')) {
          final sequence=int.parse(text.substring(5));
          final previous=readState();
          state.writeAsStringSync(jsonEncode({'sequence':sequence,'calls':(previous['calls'] as int? ?? 0)+1,'complete':false}));
          final deadline=DateTime.now().add(const Duration(milliseconds:300));
          while(readState()['complete']!=true && (sequence==2 || DateTime.now().isBefore(deadline))) {
            await Future<void>.delayed(const Duration(milliseconds:10));
          }
          if(sequence==1)reply='ERROR\nZERO-RPC-REQUEST-TIMEOUT';
        }
        List<int> variable(int n){final r=<int>[];while(n>127){r.add((n&127)|128);n>>=7;}return [...r,n];}
        final bytes=utf8.encode(reply); final result=[90,82,79,49,1,1,0,...variable(910001),0,...variable(bytes.length+8),...id,...bytes];
        final prefix=ByteData(4)..setUint32(0,result.length);socket.add([...prefix.buffer.asUint8List(),...result]);
        buffer.clear();
        inFlight--;
      },onError:(_){socket.destroy();},onDone:(){socket.destroy();});
    });
  }
  if(controlled && role=='provider') {
    providerObservation=Timer.periodic(const Duration(milliseconds:10),(_){
      final value=readState(); final sequence=value['sequence'] as int?;
      if(sequence!=null && sequence!=observedSequence) {
        observedSequence=sequence;stdout.writeln('USER_SLOW_STARTED $sequence');
      }
    });
  }
  if(config) stdout.writeln('CONFIG_OK schemaSha256=${Platform.environment['FIXTURE_SCHEMA_HASH']} rows=1');
  if(monitor) stdout.writeln('MONITOR_LISTEN 127.0.0.1:${http!.port}');
  if(role=='provider') stdout.writeln('QUERY_REGISTERED');
  else stdout.writeln('BUSINESS_READY tcp=${business!.port} websocket=-1');
  await stdout.flush();
  if(controlled) {
    await for(final line in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
      final command=line.split(' '); final sequence=int.parse(command[1]);
      if(role=='caller')stdout.writeln('USER_PENDING $sequence $inFlight');
      else {
        final value=readState();
        if(command[0]=='complete') {
          value['complete']=true;state.writeAsStringSync(jsonEncode(value));
          stdout.writeln('USER_SLOW_COMPLETED $sequence calls=${value['calls']}');
        } else stdout.writeln('USER_STAGE $sequence pending=${value['sequence']==sequence && value['complete']!=true} calls=${value['calls']}');
      }
    }
    stdout.writeln('USER_CLOSING $role');
    while(inFlight>0)await Future<void>.delayed(const Duration(milliseconds:10));
  } else await stdin.drain<void>();
  providerObservation?.cancel();
  await business?.close(); await http?.close(force:true);
}
''';

class NetworkRpcFixtureAdapter extends IoProcessAdapter {
  final String script;
  final bool config;
  final bool monitor;
  final bool hang;
  final bool controlled;
  final String? leak;
  final environments = <Map<String, String>>[];
  NetworkRpcFixtureAdapter(this.script,
      {this.config = false,
      this.monitor = false,
      this.hang = false,
      this.controlled = false,
      this.leak});
  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
      {required String workingDirectory,
      Map<String, String>? environment,
      bool includeParentEnvironment = true}) async {
    environments.add(Map.of(environment ?? const {}));
    return super
        .start(Platform.resolvedExecutable, [script, ...arguments.skip(3)],
            workingDirectory: workingDirectory,
            environment: {
              ...?environment,
              'FIXTURE_CONFIG': '$config',
              if (config)
                'FIXTURE_SCHEMA_HASH': sha256
                    .convert(await File(
                            path.join(workingDirectory, 'config-schema.json'))
                        .readAsBytes())
                    .toString(),
              'FIXTURE_MONITOR': '$monitor',
              'FIXTURE_CONTROLLED': '$controlled',
              'FIXTURE_CUSTOM': '${arguments[2].startsWith('example.')}',
              if (hang) 'FIXTURE_HANG': 'true',
              if (leak != null) 'FIXTURE_LEAK': leak!
            },
            includeParentEnvironment: false);
  }
}

BlueprintDocument networkRpcFixtureBlueprint(String profile,
    {List<String> transports = const ['tcp']}) {
  const base = BlueprintDocument(
      project: ProjectSpec(id: 'fixture-rpc', name: '编排测试fixture'));
  return switch (profile) {
    networkRpcQueryProfileId =>
      const NetworkRpcQueryRequirementUseCase().apply(base, transports),
    networkRpcMonitorProfileId => const NetworkRpcMonitorRequirementUseCase()
        .apply(base, transports, MonitorSchema.parse('{}')),
    networkRpcConfigProfileId => const NetworkRpcConfigRequirementUseCase()
        .apply(base, transports, ConfigCsvSchema.parse(configCsvExample)),
    networkRpcConfigMonitorProfileId =>
      const NetworkRpcConfigMonitorRequirementUseCase().apply(base, transports,
          ConfigCsvSchema.parse(configCsvExample), MonitorSchema.parse('{}')),
    _ => throw ArgumentError('fixture profile'),
  };
}

Future<void> createNetworkRpcFixtureProject(String directory, String profile,
    {bool user = false}) async {
  final root = Directory(directory);
  await root.create(recursive: true);
  final blueprint = networkRpcFixtureBlueprint(profile);
  final descriptor = NetworkRpcAcceptanceProfile.resolve(profile, blueprint);
  final files = <String, String>{
    'blueprint.json': const BlueprintCodec().encode(blueprint),
    'reports/repository-source.json':
        jsonEncode({'snapshotSha256': 'a' * 64, 'version': 'fixture-only'}),
    if (descriptor.config)
      'config-schema.json': ConfigCsvSchema.parse(configCsvExample).toText(),
    if (descriptor.monitor)
      'monitor-schema.json': MonitorSchema.parse('{}').toText(),
  };
  for (final item in files.entries) {
    final file = File(path.join(root.path, item.key));
    await file.parent.create(recursive: true);
    await file.writeAsString(item.value);
  }
  final ownership = OwnershipManifest(
      projectId: blueprint.project.id,
      profileId: profile,
      files: [
        for (final item in files.entries)
          FileOwnershipEntry(
              path: item.key,
              sha256: sha256.convert(utf8.encode(item.value)).toString(),
              sourceRef: 'orchestration-fixture')
      ]);
  final owned =
      File(path.join(root.path, '.prototype-builder', 'ownership.json'));
  await owned.parent.create(recursive: true);
  await owned.writeAsString(jsonEncode(ownership.toJson()));
  final main = File(path.join(root.path, 'target', 'classes',
      '${descriptor.mainClass.replaceAll('.', '/')}.class'));
  await main.parent.create(recursive: true);
  await main.writeAsBytes([0]);
  await Directory(path.join(root.path, 'target', 'dependency'))
      .create(recursive: true);
  if (descriptor.config) {
    final csv = File(path.join(root.path, 'config', 'fixture.csv'));
    await csv.parent.create(recursive: true);
    await csv.writeAsString('fixture');
    for (final table in ConfigCsvSchema.parse(configCsvExample).tables) {
      await File(path.join(csv.parent.path, table.file))
          .writeAsString('fixture schema input');
    }
  }
  if (user) {
    for (final role in ['Provider', 'Caller']) {
      final file = File(path.join(
          root.path, 'src', 'main', 'java', 'example', 'User$role.java'));
      await file.parent.create(recursive: true);
      await file.writeAsString('// user fixture');
      final compiled = File(path.join(
          root.path, 'target', 'classes', 'example', 'User$role.class'));
      await compiled.parent.create(recursive: true);
      await compiled.writeAsBytes([1]);
    }
  }
}

Future<Map<String, dynamic>> createNetworkRpcFixtureSettings(
    Directory root, String profile,
    {int timeout = 10, bool user = false}) async {
  for (final role in ['provider', 'caller']) {
    await createNetworkRpcFixtureProject(path.join(root.path, role), profile,
        user: user);
  }
  final key = File(path.join(root.path, 'hmac.bin'));
  await key.writeAsBytes(List.generate(32, (i) => i));
  for (final role in ['provider', 'caller']) {
    await File(path.join(root.path, '$role.properties')).writeAsString(
        'role=$role\npassword=${'A' * 48}\nhmacKeyFile=${key.path}\nbootstrap=localhost:19093\nnamespace=zero.rpc.query.fixture\nexpiresAt=${DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String()}\n');
  }
  final json = <String, dynamic>{
    'providerDirectory': path.join(root.path, 'provider'),
    'callerDirectory': path.join(root.path, 'caller'),
    'providerConfig': path.join(root.path, 'provider.properties'),
    'callerConfig': path.join(root.path, 'caller.properties'),
    'timeoutSeconds': timeout,
    if (user)
      'user': <String, dynamic>{
        'providerMainClass': 'example.UserProvider',
        'callerMainClass': 'example.UserCaller',
        'request': 'hello',
        'expectedResponse': 'OK\nuser:hello'
      }
  };
  await File(path.join(root.path, 'settings.json'))
      .writeAsString(jsonEncode(json));
  return json;
}
