import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import '../tool/owner_acceptance_project.dart';

BlueprintDocument ownerFixtureBlueprint(bool nacos) =>
    const OwnerStateRequirementUseCase().apply(
        const BlueprintDocument(
            project: ProjectSpec(id: 'owner-fixture', name: 'owner fixture')),
        nacos: nacos);

Future<File> createOwnerFixtureSettings(Directory root,
    {bool nacos = false}) async {
  final blueprint = ownerFixtureBlueprint(nacos);
  final id = nacos ? 'ownership.kafka-nacos-v1' : 'ownership.kafka-static-v1';
  final profile = OwnerAcceptanceProfile.resolve(id, blueprint);
  for (final role in ['provider', 'caller']) {
    final output = path.join(root.path, role);
    final files = {
      'blueprint.json': const BlueprintCodec().encode(blueprint),
      'reports/repository-source.json':
          jsonEncode({'snapshotSha256': 'a' * 64, 'version': 'fixture-only'})
    };
    for (final entry in files.entries) {
      final file = File(path.join(output, entry.key));
      await file.parent.create(recursive: true);
      await file.writeAsString(entry.value);
    }
    final ownership = OwnershipManifest(
        projectId: blueprint.project.id,
        profileId: id,
        files: [
          for (final entry in files.entries)
            FileOwnershipEntry(
                path: entry.key,
                sha256: sha256.convert(utf8.encode(entry.value)).toString(),
                sourceRef: 'fixture-only')
        ]);
    final state = File(path.join(output, '.prototype-builder/ownership.json'));
    await state.parent.create(recursive: true);
    await state.writeAsString(jsonEncode(ownership.toJson()));
    final main = File(path.join(output,
        'target/classes/${profile.mainClass.replaceAll('.', '/')}.class'));
    await main.parent.create(recursive: true);
    await main.writeAsBytes([0]);
    await Directory(path.join(output, 'target/dependency'))
        .create(recursive: true);
  }
  final key = File(path.join(root.path, 'hmac.bin'));
  await key.writeAsBytes(List.filled(32, 3));
  final password = File(path.join(root.path, 'password.txt'));
  await password.writeAsString('safe-fixture-password-canary-123456');
  final kafka = File(path.join(root.path, 'kafka.properties'));
  await kafka.writeAsString(
      'sasl.jaas.config=PlainLoginModule required username="fixture" password="safe-kafka-password-canary-123456";\n');
  final configs = <String, String>{};
  final expiry =
      DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String();
  for (final entry in const {
    'providerA': ['provider', 'p1', 'a'],
    'providerB': ['provider', 'p2', 'b'],
    'callerA': ['caller', 'c1', 'a'],
    'callerB': ['caller', 'c2', 'b'],
    'claimA': ['provider', 'p2', 'a']
  }.entries) {
    final file = File(path.join(root.path, '${entry.key}.properties'));
    final properties = {
      'role': entry.value[0],
      'processId': entry.value[1],
      'resourceId': entry.value[2],
      'bootstrap': 'localhost:19095',
      'namespace': 'zero.owner.fixture',
      'processes': 'p1,p2',
      'databaseUrl': 'jdbc:postgresql://localhost:15432/fixture',
      'databaseUser': 'fixture',
      'databasePasswordFile': password.path.replaceAll('\\', '/'),
      'tablePrefix': 'fixture',
      'hmacKeyFile': key.path.replaceAll('\\', '/'),
      'kafkaPropertiesFile': kafka.path.replaceAll('\\', '/'),
      'subject': 'fixture-${entry.value[0]}',
      'allowedSubject': 'fixture-caller',
      'expiresAt': expiry,
      'resourceType': 'fixture',
      'generation': '1',
      'leaseMillis': '5000',
      'requestMillis': '1000',
      'discovery': nacos ? 'nacos' : 'static',
      'claim': entry.key == 'claimA' ? 'true' : 'false'
    };
    await file.writeAsString(properties.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('\n'));
    configs[entry.key] = file.path;
  }
  final settings = File(path.join(root.path, 'settings.json'));
  await settings.writeAsString(jsonEncode({
    'providerDirectory': path.join(root.path, 'provider'),
    'callerDirectory': path.join(root.path, 'caller'),
    'configurations': configs,
    'timeoutSeconds': 10
  }));
  return settings;
}

class OwnerFixtureAdapter extends IoProcessAdapter {
  final String script;
  final String? leak;
  OwnerFixtureAdapter(this.script, {this.leak});
  @override
  Future<ManagedProcess> start(String executable, List<String> arguments,
          {required String workingDirectory,
          Map<String, String>? environment,
          bool includeParentEnvironment = true}) =>
      super.start(Platform.resolvedExecutable, [script, ...arguments.skip(3)],
          workingDirectory: workingDirectory,
          environment: {
            ...?environment,
            if (leak != null) 'FIXTURE_LEAK': leak!
          },
          includeParentEnvironment: false);
}

// Uses real local Dart subprocess/EOF, with no Java/Docker/middleware. Only runner orchestration proof.
const ownerFixtureProcess = r'''
import 'dart:convert';
import 'dart:io';
import 'dart:math';
Future<void> main(List<String> args) async {
  void fail(String code) { stderr.writeln('OWNER_FAILED $code'); exit(1); }
  final reference=Platform.environment['ZERO_OWNER_CONFIG_FILE'];
  if(reference==null)fail('ZERO-OWNERSHIP-INVALID-REQUEST');
  final cfg=<String,String>{for(final row in (await File(reference!).readAsLines()))
    if(row.contains('='))row.substring(0,row.indexOf('=')):row.substring(row.indexOf('=')+1)};
  final resource=cfg['resourceId']!;
  final file=File('${Directory.current.parent.path}/state-$resource.json');
  Map<String,dynamic> read()=>file.existsSync()?jsonDecode(file.readAsStringSync()) as Map<String,dynamic>:{'version':0,'receipts':<String,dynamic>{}};
  void write(Map<String,dynamic> value)=>file.writeAsStringSync(jsonEncode(value));
  if(Platform.environment['FIXTURE_LEAK'] case final String value)stdout.writeln(value);
  if(args.first=='provider') {
    if(cfg['role']!='provider')fail('ZERO-OWNERSHIP-INVALID-REQUEST');
    final state=read();if(state['owner']!=null)fail('ZERO-OWNERSHIP-STALE-FENCE');
    final incarnation=List.generate(16,(_)=>Random.secure().nextInt(256).toRadixString(16).padLeft(2,'0')).join();
    state['owner']=incarnation;write(state);
    stdout.writeln('OWNER_READY process=${cfg['processId']} incarnation=$incarnation restoredVersion=${state['version']}');
    await stdin.drain<void>();
    final after=read();if(after['owner']==incarnation){after.remove('owner');write(after);}
    return;
  }
  if(cfg['role']!='caller')fail('ZERO-OWNERSHIP-INVALID-REQUEST');
  final state=read();if(state['owner']==null)fail('ZERO-OWNERSHIP-NO-OWNER');
  final id=args[1];final version=int.parse(args[2]);final value=args[3];
  final receipts=state['receipts'] as Map;
  var replayed=false;
  if(receipts[id]!=null){
    final receipt=receipts[id] as Map;
    if(receipt['expected']!=version || receipt['value']!=value)fail('ZERO-OWNERSHIP-REQUEST-CONFLICT');
    replayed=true;
  } else {
    if(state['version']!=version)fail('ZERO-OWNERSHIP-VERSION-CONFLICT');
    state['version']=version+1;receipts[id]={'expected':version,'value':value,'version':version+1};write(state);
  }
  stdout.writeln('OWNER_COMMITTED version=${(receipts[id] as Map)['version']} replayed=$replayed valueBase64=${base64.encode(utf8.encode(value))}');
}
''';
