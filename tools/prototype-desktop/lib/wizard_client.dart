import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Stable error returned by the wizard REST contract.
class WizardServiceException implements Exception {
  final int? statusCode;
  final String code;
  final String message;
  final Map<String, dynamic> details;

  const WizardServiceException(this.code, this.message,
      {this.statusCode, this.details = const {}});

  @override
  String toString() => '$code: $message';
}

/// API boundary used by the page and replaceable by an offline fake in tests.
abstract interface class WizardServiceClient {
  String get baseUrl;

  Future<List<dynamic>> loadSchema();

  Future<Map<String, dynamic>> inspectGithub(String url);

  Future<Map<String, dynamic>> createPlan(Map<String, dynamic> request);

  Future<Map<String, dynamic>> generate(Map<String, dynamic> request);

  Future<Map<String, dynamic>> task(String id);
}

/// HTTP implementation for the loopback or explicitly configured service.
class HttpWizardServiceClient implements WizardServiceClient {
  final http.Client httpClient;
  final Duration timeout;
  final Uri _baseUri;

  HttpWizardServiceClient(
      {required String baseUrl,
      http.Client? httpClient,
      this.timeout = const Duration(seconds: 12)})
      : _baseUri = _parseBaseUrl(baseUrl),
        httpClient = httpClient ?? http.Client();

  @override
  String get baseUrl => _baseUri.toString().replaceFirst(RegExp(r'/$'), '');

  @override
  Future<List<dynamic>> loadSchema() async {
    final response = await _send(() => httpClient.get(_endpoint('schema')));
    final decoded = _decode(response);
    if (decoded is! List<dynamic>) {
      throw const WizardServiceException(
          'INVALID_RESPONSE', 'schema must be an array');
    }
    return decoded;
  }

  @override
  Future<Map<String, dynamic>> inspectGithub(String url) async {
    return _post('source/github', {'url': url});
  }

  @override
  Future<Map<String, dynamic>> createPlan(Map<String, dynamic> request) async {
    return _post('plan', request);
  }

  @override
  Future<Map<String, dynamic>> generate(Map<String, dynamic> request) async {
    return _post('generate', request);
  }

  @override
  Future<Map<String, dynamic>> task(String id) async {
    final response = await _send(() => httpClient.get(_endpoint('tasks/$id')));
    return _decodeObject(response);
  }

  Future<Map<String, dynamic>> _post(
      String path, Map<String, dynamic> body) async {
    final response = await _send(() => httpClient.post(_endpoint(path),
        headers: const {'content-type': 'application/json'},
        body: jsonEncode(body)));
    return _decodeObject(response);
  }

  Future<http.Response> _send(
      Future<http.Response> Function() operation) async {
    try {
      return await operation().timeout(timeout);
    } on TimeoutException {
      throw const WizardServiceException('REQUEST_TIMEOUT', '向导服务请求超时');
    } on http.ClientException catch (exception) {
      throw WizardServiceException(
          'SERVICE_UNAVAILABLE', '无法连接向导服务：${exception.message}');
    }
  }

  dynamic _decode(http.Response response) {
    dynamic decoded;
    try {
      decoded = jsonDecode(response.body);
    } on FormatException {
      throw WizardServiceException('INVALID_RESPONSE', '向导服务返回了无效 JSON',
          statusCode: response.statusCode);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      if (decoded is Map<String, dynamic>) {
        final code = decoded['code'];
        final message = decoded['message'];
        if ((code != null && code is! String) ||
            (message != null && message is! String)) {
          throw WizardServiceException('INVALID_RESPONSE', '向导服务返回了无效的错误信息',
              statusCode: response.statusCode);
        }
        throw WizardServiceException(code as String? ?? 'HTTP_ERROR',
            message as String? ?? '向导服务请求失败',
            statusCode: response.statusCode,
            details: decoded['details'] is Map<String, dynamic>
                ? decoded['details'] as Map<String, dynamic>
                : const {});
      }
      throw WizardServiceException('HTTP_ERROR', '向导服务请求失败',
          statusCode: response.statusCode);
    }
    return decoded;
  }

  Map<String, dynamic> _decodeObject(http.Response response) {
    final decoded = _decode(response);
    if (decoded is! Map<String, dynamic>) {
      throw const WizardServiceException('INVALID_RESPONSE', '向导服务返回了非对象 JSON');
    }
    return decoded;
  }

  Uri _endpoint(String path) => _baseUri.resolve(path);

  static Uri _parseBaseUrl(String raw) {
    final trimmed = raw.trim();
    final uri = Uri.tryParse(trimmed.endsWith('/') ? trimmed : '$trimmed/');
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      throw const WizardServiceException(
          'INVALID_SERVICE_URL', '服务地址必须是 http 或 https URL');
    }
    return uri;
  }
}
