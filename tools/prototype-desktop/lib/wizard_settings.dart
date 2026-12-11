import 'package:shared_preferences/shared_preferences.dart';

const defaultWizardServiceUrl = 'http://127.0.0.1:8765/api/v1';

/// Persistence boundary for the configured wizard service URL.
abstract interface class WizardSettingsStore {
  Future<String?> loadServiceUrl();

  Future<void> saveServiceUrl(String value);
}

/// Shared Preferences implementation used by the desktop client.
class SharedWizardSettingsStore implements WizardSettingsStore {
  static const _serviceUrlKey = 'wizard.serviceUrl';
  final Future<SharedPreferences> _preferences =
      SharedPreferences.getInstance();

  @override
  Future<String?> loadServiceUrl() async =>
      (await _preferences).getString(_serviceUrlKey);

  @override
  Future<void> saveServiceUrl(String value) async {
    await (await _preferences).setString(_serviceUrlKey, value);
  }
}
