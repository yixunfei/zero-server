import 'dart:convert';

import 'network_acceptance_config.dart';

/// Only diagnostic generated entry points, with external path references.
class NetworkProbeAcceptanceSettings {
  final String generatedDirectory;
  final String? environmentFile;
  final String? badTokenFile;
  final String? untrustedCertificateFile;
  final Duration timeout;
  const NetworkProbeAcceptanceSettings(this.generatedDirectory,
      {this.environmentFile,
      this.badTokenFile,
      this.untrustedCertificateFile,
      this.timeout = const Duration(seconds: 40)});

  void validate() {
    absoluteNetworkPath(generatedDirectory);
    for (final value in [
      environmentFile,
      badTokenFile,
      untrustedCertificateFile
    ].whereType<String>()) {
      absoluteNetworkPath(value);
    }
    if (timeout < const Duration(seconds: 1) ||
        timeout > const Duration(seconds: 300)) {
      throw const NetworkAcceptanceFailure('timeout must be 1..300 seconds');
    }
  }

  static Future<NetworkProbeAcceptanceSettings> load(String file) async {
    final json = jsonDecode(await readNetworkText(file, 65536));
    if (json is! Map ||
        json.keys.any((key) => !const {
              'generatedDirectory',
              'environmentFile',
              'badTokenFile',
              'untrustedCertificateFile',
              'timeoutSeconds'
            }.contains(key))) {
      throw const NetworkAcceptanceFailure(
          'invalid probe acceptance settings fields');
    }
    final seconds = json['timeoutSeconds'] ?? 40;
    if (seconds is! int)
      throw const NetworkAcceptanceFailure('invalid timeout');
    final result = NetworkProbeAcceptanceSettings(
        absoluteNetworkPath(json['generatedDirectory']),
        environmentFile: json['environmentFile'] == null
            ? null
            : absoluteNetworkPath(json['environmentFile']),
        badTokenFile: json['badTokenFile'] == null
            ? null
            : absoluteNetworkPath(json['badTokenFile']),
        untrustedCertificateFile: json['untrustedCertificateFile'] == null
            ? null
            : absoluteNetworkPath(json['untrustedCertificateFile']),
        timeout: Duration(seconds: seconds));
    result.validate();
    return result;
  }
}

const probeEnvironmentKeys = {
  'ZERO_PROBE_KEYSTORE',
  'ZERO_PROBE_KEYSTORE_PASSWORD_FILE',
  'ZERO_PROBE_AUTH_FILE',
  'ZERO_PROBE_TRUST_CERT',
  'ZERO_PROBE_TOKEN_FILE'
};
const probeMainClass = 'group.zn.zero.prototype.NetworkProbeMain';
const probeFixtureClass = 'example.ProbeBoundaryAcceptance';
