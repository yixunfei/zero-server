import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'network_acceptance_config.dart';

/// Only selected generated data profiles; no arbitrary command/provider input.
class DataDomainAcceptanceSettings {
  final String generatedDirectory;
  final String? environmentFile;
  final String? negativeEnvironmentFile;
  final String? userMainClass;
  final Duration timeout;
  const DataDomainAcceptanceSettings(this.generatedDirectory,
      {this.environmentFile,
      this.negativeEnvironmentFile,
      this.userMainClass,
      this.timeout = const Duration(seconds: 40)});

  void validate() {
    absoluteNetworkPath(generatedDirectory);
    networkUserMainClass(userMainClass);
    if (environmentFile != null) absoluteNetworkPath(environmentFile);
    if (negativeEnvironmentFile != null) {
      absoluteNetworkPath(negativeEnvironmentFile);
      if (environmentFile == null ||
          environmentFile == negativeEnvironmentFile) {
        throw const NetworkAcceptanceFailure(
            'distinct positive environment required');
      }
    }
    if (timeout < const Duration(seconds: 1) ||
        timeout > const Duration(seconds: 300)) {
      throw const NetworkAcceptanceFailure('timeout must be 1..300 seconds');
    }
  }

  static Future<DataDomainAcceptanceSettings> load(String file) async {
    final value = jsonDecode(await readNetworkText(file, 65536));
    if (value is! Map ||
        value.keys.any((key) => !const {
              'generatedDirectory',
              'environmentFile',
              'negativeEnvironmentFile',
              'userMainClass',
              'timeoutSeconds'
            }.contains(key))) {
      throw const NetworkAcceptanceFailure(
          'invalid data acceptance settings fields');
    }
    final seconds = value['timeoutSeconds'] ?? 40;
    if (seconds is! int)
      throw const NetworkAcceptanceFailure('invalid timeout');
    final result = DataDomainAcceptanceSettings(
      absoluteNetworkPath(value['generatedDirectory']),
      environmentFile: value['environmentFile'] == null
          ? null
          : absoluteNetworkPath(value['environmentFile']),
      negativeEnvironmentFile: value['negativeEnvironmentFile'] == null
          ? null
          : absoluteNetworkPath(value['negativeEnvironmentFile']),
      userMainClass: networkUserMainClass(value['userMainClass']),
      timeout: Duration(seconds: seconds),
    );
    result.validate();
    return result;
  }
}

class DataDomainAcceptanceProfile {
  final String id;
  final String provider;
  final bool http;
  final List<String> domains;
  const DataDomainAcceptanceProfile(
      this.id, this.provider, this.http, this.domains);
  bool get persistent => provider != 'json';
  String get mainClass =>
      'group.zn.zero.prototype.${persistent ? 'DataDocumentAcceptance' : 'JsonDocumentAcceptance'}';
  String get exampleClass => 'group.zn.zero.prototype.${switch (provider) {
        'postgresql' => 'PostgresqlJsonDocumentExample',
        'mongo' => 'MongoJsonDocumentExample',
        'redis' => 'RedisJsonDocumentExample',
        _ => 'JsonDocumentExample',
      }}';
  Set<String> get requiredEnvironment => {
        ...switch (provider) {
          'postgresql' => {
              'ZERO_POSTGRESQL_URL',
              'ZERO_POSTGRES_USER',
              'ZERO_POSTGRES_PASSWORD'
            },
          'mongo' => {'ZERO_MONGO_URI', 'ZERO_MONGO_DATABASE'},
          'redis' => {'ZERO_REDIS_URI'},
          _ => <String>{},
        },
        if (http) ...{
          'ZERO_DOCUMENT_HTTP_AUTH_FILE',
          'ZERO_DOCUMENT_HTTP_TOKEN',
          'ZERO_DOCUMENT_HTTP_READ_TOKEN'
        },
      };
  Set<String> get allowedEnvironment => {
        ...requiredEnvironment,
        if (provider == 'postgresql') 'ZERO_POSTGRESQL_TABLE',
      };

  static DataDomainAcceptanceProfile resolve(
      String id, BlueprintDocument blueprint) {
    final plan = const DataDomainGenerationResolver().resolve(blueprint);
    final provider = switch (id) {
      genericJsonDataProfileId when plan.supportsJsonCrud => 'json',
      genericPostgresqlDataProfileId when plan.supportsPostgresqlJsonCrud =>
        'postgresql',
      genericMongoDataProfileId when plan.supportsMongoJsonCrud => 'mongo',
      genericRedisDataProfileId when plan.supportsRedisJsonCrud => 'redis',
      _ => throw const NetworkAcceptanceFailure(
          'unsupported data profile or blueprint'),
    };
    if (plan.blockers.isNotEmpty || plan.bindings.isEmpty) {
      throw const NetworkAcceptanceFailure('data design is not runnable');
    }
    return DataDomainAcceptanceProfile(id, provider, plan.httpEnabled,
        List.unmodifiable(plan.bindings.map((value) => value.dataDomainRef)));
  }
}
