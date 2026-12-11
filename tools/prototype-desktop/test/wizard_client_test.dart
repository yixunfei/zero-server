import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zero_wizard/wizard_client.dart';
import 'package:zero_wizard/wizard_settings.dart';

void main() {
  test('rejects service URLs without an HTTP scheme and host', () {
    expect(() => HttpWizardServiceClient(baseUrl: 'localhost:8765'),
        throwsA(isA<WizardServiceException>()));
  });

  test('parses the stable Java error envelope', () async {
    final client = HttpWizardServiceClient(
      baseUrl: 'http://127.0.0.1:8765/api/v1',
      httpClient: MockClient((request) async => http.Response(
            '{"code":"INVALID_REQUEST","message":"request validation failed","details":{"fields":"projectName is required"}}',
            422,
          )),
    );

    try {
      await client.createPlan(const {});
      fail('expected request validation failure');
    } on WizardServiceException catch (exception) {
      expect(exception.code, 'INVALID_REQUEST');
      expect(exception.statusCode, 422);
      expect(exception.details['fields'], 'projectName is required');
    }
  });

  test('uses the configured API base path for endpoint requests', () async {
    String? requestedPath;
    final client = HttpWizardServiceClient(
      baseUrl: 'http://localhost:9900/api/v1/',
      httpClient: MockClient((request) async {
        requestedPath = request.url.path;
        return http.Response('[]', 200);
      }),
    );

    expect(await client.loadSchema(), isEmpty);
    expect(requestedPath, '/api/v1/schema');
  });

  test('classifies malformed HTTP error fields with their status', () async {
    for (final payload in ['{"code":12}', '{"message":[]}']) {
      final client = HttpWizardServiceClient(
          baseUrl: 'http://localhost:9900/api/v1',
          httpClient: MockClient((_) async => http.Response(payload, 502)));
      await expectLater(client.loadSchema(), throwsA(isA<WizardServiceException>()
          .having((error) => error.code, 'code', 'INVALID_RESPONSE')
          .having((error) => error.statusCode, 'HTTP status', 502)));
    }
  });

  test('persists and restores the configured service URL', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SharedWizardSettingsStore();

    expect(await settings.loadServiceUrl(), isNull);
    await settings.saveServiceUrl('http://localhost:9900/api/v1');

    expect(await settings.loadServiceUrl(), 'http://localhost:9900/api/v1');
  });
}
