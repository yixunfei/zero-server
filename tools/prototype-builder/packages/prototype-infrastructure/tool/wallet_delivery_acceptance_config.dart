import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;

import 'acceptance_managed_project.dart';
import 'account_wallet_acceptance_project.dart';
import 'network_acceptance_config.dart';
import 'network_acceptance_docker_fault.dart';

/// Outbox专项只接受引用；不会读取未选择的登录、Redis或PostgreSQL配置。
class WalletDeliverySettings {
  final String generatedDirectory;
  final String environmentFile;
  final String kafkaPropertiesFile;
  final String kafkaAdminPropertiesFile;
  final String bootstrapServers;
  final String topic;
  final String? runtimeClasspathFile;
  final bool controlled;
  final NetworkDockerFaultTarget? kafkaFault;
  final String? settingsFile;
  final String? settingsSha256;
  final String? negativeKafkaPropertiesFile;
  final String? negativeMongoEnvironmentFile;
  const WalletDeliverySettings(
      this.generatedDirectory,
      this.environmentFile,
      this.kafkaPropertiesFile,
      this.kafkaAdminPropertiesFile,
      this.bootstrapServers,
      this.topic,
      {this.runtimeClasspathFile,
      this.controlled = false,
      this.kafkaFault,
      this.settingsFile,
      this.settingsSha256,
      this.negativeKafkaPropertiesFile,
      this.negativeMongoEnvironmentFile});

  String get group => '$topic.projection';
  String get runId => topic.split('.').last;
  AccountWalletSettings get projectSettings =>
      AccountWalletSettings(generatedDirectory,
          runtimeClasspathFile: runtimeClasspathFile);

  static Future<WalletDeliverySettings> load(String file) async {
    final actual = await File(file).resolveSymbolicLinks();
    requireAccountWallet(path.equals(file, actual), 'linked settings refused');
    final bytes = await readAcceptanceBytes(actual, 65536);
    final value = jsonDecode(utf8.decode(bytes));
    requireAccountWallet(
        value is Map<String, dynamic>, 'settings object required');
    final parsed =
        WalletDeliverySettings.fromJson(value as Map<String, dynamic>);
    return WalletDeliverySettings(
        parsed.generatedDirectory,
        parsed.environmentFile,
        parsed.kafkaPropertiesFile,
        parsed.kafkaAdminPropertiesFile,
        parsed.bootstrapServers,
        parsed.topic,
        runtimeClasspathFile: parsed.runtimeClasspathFile,
        controlled: parsed.controlled,
        kafkaFault: parsed.kafkaFault,
        negativeKafkaPropertiesFile: parsed.negativeKafkaPropertiesFile,
        negativeMongoEnvironmentFile: parsed.negativeMongoEnvironmentFile,
        settingsFile: actual,
        settingsSha256: sha256.convert(bytes).toString());
  }

  factory WalletDeliverySettings.fromJson(Map<String, dynamic> map) {
    const required = {
      'generatedDirectory',
      'environmentFile',
      'kafkaPropertiesFile',
      'kafkaAdminPropertiesFile',
      'bootstrapServers',
      'topic'
    };
    requireAccountWallet(
        map.keys.toSet().containsAll(required) &&
            map.keys.every({
              ...required,
              'runtimeClasspathFile',
              'controlled',
              'kafkaFault',
              'negativeKafkaPropertiesFile',
              'negativeMongoEnvironmentFile'
            }.contains),
        'invalid delivery settings fields');
    final bootstrap = map['bootstrapServers'];
    final topic = map['topic'];
    requireAccountWallet(
        bootstrap is String &&
            RegExp(r'^(127\.0\.0\.1|localhost):[1-9][0-9]{0,4}$')
                .hasMatch(bootstrap) &&
            int.parse(bootstrap.substring(bootstrap.lastIndexOf(':') + 1)) <=
                65535,
        'local bootstrap host and port required');
    // createTopics must succeed before this run owns any record. Existing topics
    // are refused, including another interrupted acceptance run's topic.
    requireAccountWallet(
        topic is String &&
            RegExp(r'^zero\.(?:acceptance\.wallet|goal026\.delivery)\.[a-f0-9]{32}$')
                .hasMatch(topic),
        'fresh acceptance topic namespace required');
    final controlled = map['controlled'] ?? false;
    requireAccountWallet(controlled is bool, 'controlled must be boolean');
    requireAccountWallet(controlled == true || map['kafkaFault'] == null,
        'Kafka fault requires explicit controlled checks');
    return WalletDeliverySettings(
        absoluteNetworkPath(map['generatedDirectory']),
        absoluteNetworkPath(map['environmentFile']),
        absoluteNetworkPath(map['kafkaPropertiesFile']),
        absoluteNetworkPath(map['kafkaAdminPropertiesFile']),
        bootstrap as String,
        topic as String,
        runtimeClasspathFile: map['runtimeClasspathFile'] == null
            ? null
            : absoluteNetworkPath(map['runtimeClasspathFile']),
        controlled: controlled as bool,
        negativeKafkaPropertiesFile: map['negativeKafkaPropertiesFile'] == null
            ? null
            : absoluteNetworkPath(map['negativeKafkaPropertiesFile']),
        negativeMongoEnvironmentFile:
            map['negativeMongoEnvironmentFile'] == null
                ? null
                : absoluteNetworkPath(map['negativeMongoEnvironmentFile']),
        kafkaFault: map['kafkaFault'] == null
            ? null
            : NetworkDockerFaultTarget.fromJson(map['kafkaFault']));
  }

  List<String> get externalFiles => [
        environmentFile,
        kafkaPropertiesFile,
        kafkaAdminPropertiesFile,
        if (negativeKafkaPropertiesFile != null) negativeKafkaPropertiesFile!,
        if (negativeMongoEnvironmentFile != null) negativeMongoEnvironmentFile!,
        if (settingsFile != null) settingsFile!
      ];

  Future<void> verifyUnchanged() async {
    if (settingsFile == null) return;
    final actual = await File(settingsFile!).resolveSymbolicLinks();
    requireAccountWallet(
        path.equals(actual, settingsFile!) &&
            sha256
                    .convert(await readAcceptanceBytes(actual, 65536))
                    .toString() ==
                settingsSha256,
        'settings changed during acceptance');
  }
}

/// Only a new, unaliased, disjoint directory may become evidence.
Future<Directory> createWalletDeliveryEvidence(
    WalletDeliverySettings settings, String output) async {
  final root = await networkProspectivePath(settings.generatedDirectory);
  final destination = await networkProspectivePath(output);
  requireAccountWallet(
      path.equals(path.normalize(path.absolute(output)), destination) &&
          !networkPathsOverlap(root, destination) &&
          await FileSystemEntity.type(destination, followLinks: false) ==
              FileSystemEntityType.notFound,
      'evidence must be new, unaliased and outside project');
  for (final reference in settings.externalFiles) {
    final actual = await File(reference).resolveSymbolicLinks();
    requireAccountWallet(
        path.equals(reference, actual) &&
            !networkPathsOverlap(root, actual) &&
            !networkPathsOverlap(destination, actual),
        'security references must be unaliased and outside project/evidence');
  }
  return Directory(destination).create(recursive: true);
}

const walletDeliveryMongoKeys = {
  'ZERO_MONGO_URI',
  'ZERO_MONGO_DATABASE',
  'ZERO_OUTBOX_SOURCE_ID'
};
const _kafkaKeys = {
  'security.protocol',
  'sasl.mechanism',
  'sasl.jaas.config',
  'ssl.truststore.type',
  'ssl.truststore.location',
  'ssl.endpoint.identification.algorithm'
};

/// Selected credentials stay in memory; reports contain reference/hash/key names.
class WalletDeliveryMaterials {
  final Map<String, String> mongo;
  final Map<String, String>? negativeMongo;
  final Map<String, Object?> report;
  final List<String> secrets;
  final Map<String, String> _digests;
  const WalletDeliveryMaterials(
      this.mongo, this.report, this.secrets, this._digests,
      {this.negativeMongo});

  static Future<WalletDeliveryMaterials> load(
      WalletDeliverySettings settings, String evidence) async {
    final reports = <String, Object?>{};
    final secrets = <String>[];
    final digests = <String, String>{};
    final roots = [settings.generatedDirectory, evidence];
    Future<Map<String, String>> read(String file, Set<String> allowed) async {
      final actual = await File(file).resolveSymbolicLinks();
      requireAccountWallet(
          path.equals(file, actual) &&
              roots.every((root) => !networkPathsOverlap(root, actual)),
          'external reference alias or overlap refused');
      final bytes = await readAcceptanceBytes(actual, 65536);
      final values = parseWalletDeliveryProperties(utf8.decode(bytes), allowed);
      final digest = sha256.convert(bytes).toString();
      digests[actual] = digest;
      reports[actual] = {
        'sha256': digest,
        'keys': values.keys.toList()..sort()
      };
      return values;
    }

    Future<Map<String, String>> readMongo(String file) async {
      final values = await read(file, walletDeliveryMongoKeys);
      requireAccountWallet(
          values.keys.toSet().containsAll(walletDeliveryMongoKeys) &&
              values.values.every((value) => value.isNotEmpty),
          'selected Mongo configuration is incomplete');
      final uri = Uri.tryParse(values['ZERO_MONGO_URI']!);
      requireAccountWallet(
          uri != null && {'mongodb', 'mongodb+srv'}.contains(uri.scheme),
          'Mongo URI required');
      secrets.add(values['ZERO_MONGO_URI']!);
      if (uri!.userInfo.contains(':')) {
        final password = uri.userInfo.substring(uri.userInfo.indexOf(':') + 1);
        secrets.addAll([password, Uri.decodeComponent(password)]);
      }
      return values;
    }

    final mongo = await readMongo(settings.environmentFile);
    final negativeMongo = settings.negativeMongoEnvironmentFile == null
        ? null
        : await readMongo(settings.negativeMongoEnvironmentFile!);
    requireAccountWallet(
        negativeMongo == null ||
            (negativeMongo['ZERO_MONGO_DATABASE'] ==
                    mongo['ZERO_MONGO_DATABASE'] &&
                negativeMongo['ZERO_OUTBOX_SOURCE_ID'] ==
                    mongo['ZERO_OUTBOX_SOURCE_ID']),
        'negative Mongo configuration must retain database and source identity');
    for (final file in {
      settings.kafkaPropertiesFile,
      settings.kafkaAdminPropertiesFile,
      if (settings.negativeKafkaPropertiesFile != null)
        settings.negativeKafkaPropertiesFile!
    }) {
      final values = await read(file, _kafkaKeys);
      requireAccountWallet(
          values.keys.toSet().containsAll(_kafkaKeys) &&
              values['security.protocol'] == 'SASL_SSL' &&
              values['sasl.mechanism'] == 'PLAIN' &&
              values['ssl.truststore.type'] == 'PEM' &&
              values['ssl.endpoint.identification.algorithm'] == 'https',
          'authenticated TLS properties and hostname verification required');
      final jaas = values['sasl.jaas.config']!;
      final password =
          RegExp(r'password="([^"\r\n]+)"').firstMatch(jaas)?.group(1);
      requireAccountWallet(password != null && password.isNotEmpty,
          'Kafka credential reference is incomplete');
      secrets.addAll([jaas, password!]);
      final certificate =
          absoluteNetworkPath(values['ssl.truststore.location']);
      final actual = await File(certificate).resolveSymbolicLinks();
      requireAccountWallet(
          path.equals(certificate, actual) &&
              roots.every((root) => !networkPathsOverlap(root, actual)),
          'trust certificate must remain external and unaliased');
      final digest =
          sha256.convert(await readAcceptanceBytes(actual, 262144)).toString();
      digests[actual] = digest;
      reports[actual] = {'sha256': digest, 'kind': 'public-trust-certificate'};
    }
    return WalletDeliveryMaterials(
        Map.unmodifiable(mongo),
        Map.unmodifiable(reports),
        List.unmodifiable(secrets),
        Map.unmodifiable(digests),
        negativeMongo:
            negativeMongo == null ? null : Map.unmodifiable(negativeMongo));
  }

  Map<String, String> worker(WalletDeliverySettings settings, String worker,
          {int seconds = 20, String? metricsFile}) =>
      {
        ...mongo,
        'ZERO_OUTBOX_KAFKA_BOOTSTRAP': settings.bootstrapServers,
        'ZERO_OUTBOX_KAFKA_TOPIC': settings.topic,
        'ZERO_OUTBOX_KAFKA_GROUP_ID': settings.group,
        'ZERO_OUTBOX_KAFKA_PROPERTIES_FILE': settings.kafkaPropertiesFile,
        'ZERO_OUTBOX_WORKER_ID': worker,
        'ZERO_OUTBOX_RUN_SECONDS': '$seconds',
        if (metricsFile != null) 'ZERO_OUTBOX_METRICS_FILE': metricsFile,
      };

  /// No inherited values: QA admin access is deliberately absent in workers.
  Map<String, String> fixture(WalletDeliverySettings settings) => {
        ...worker(settings, 'acceptance-control'),
        'ZERO_ACCEPTANCE_ADMIN_KAFKA_PROPERTIES_FILE':
            settings.kafkaAdminPropertiesFile,
        'ZERO_ACCEPTANCE_RUN_ID': settings.runId,
      };

  Future<void> verifyUnchanged() async {
    for (final entry in _digests.entries) {
      final actual = await File(entry.key).resolveSymbolicLinks();
      requireAccountWallet(
          path.equals(entry.key, actual) &&
              sha256
                      .convert(await readAcceptanceBytes(actual, 262144))
                      .toString() ==
                  entry.value,
          'selected material changed during acceptance');
    }
  }
}

/// Deliberately small UTF-8 subset, matching java.util.Properties for these keys.
Map<String, String> parseWalletDeliveryProperties(
    String input, Set<String> allowed) {
  final result = <String, String>{};
  for (final line in const LineSplitter()
      .convert(input.replaceFirst(RegExp('^\uFEFF'), ''))) {
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    final index = line.indexOf('=');
    requireAccountWallet(
        index > 0 && !line.contains('\\') && !line.contains('\x00'),
        'simple UTF-8 key=value properties required');
    final key = line.substring(0, index).trim();
    final value = line.substring(index + 1).trim();
    requireAccountWallet(
        allowed.contains(key) &&
            !result.containsKey(key) &&
            key.isNotEmpty &&
            value.isNotEmpty,
        'unknown, duplicate or empty selected configuration');
    result[key] = value;
  }
  return result;
}
