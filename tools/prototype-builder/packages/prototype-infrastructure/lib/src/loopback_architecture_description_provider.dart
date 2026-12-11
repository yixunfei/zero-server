import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';

/// The optional adapter sends only the selected text to a local provider.
final class LoopbackArchitectureDescriptionProvider
    implements ArchitectureDescriptionProvider {
  static const path = '/architecture-description/v1';
  final int port;
  final Duration timeout;

  const LoopbackArchitectureDescriptionProvider(
    this.port, {
    this.timeout = const Duration(seconds: 5),
  });

  @override
  ArchitectureDescriptionRequest submit(String description) {
    if (port < 1 || port > 65535) {
      throw const FormatException('本机辅助端口需要 1 至 65535。');
    }
    if (description.length > StructuredArchitectureDescription.maxBytes ||
        utf8.encode(description).length >
            StructuredArchitectureDescription.maxBytes) {
      throw const FormatException('结构描述超过 64 KiB。');
    }
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = timeout
      ..findProxy = (_) => 'DIRECT';
    void cancel() => client.close(force: true);
    final response = _read(client, description).timeout(
      timeout,
      onTimeout: () {
        cancel();
        throw const FormatException('本机辅助响应已超时。');
      },
    ).whenComplete(cancel);
    return ArchitectureDescriptionRequest(response, cancel);
  }

  Future<String> _read(HttpClient client, String description) async {
    final request = await client.postUrl(
      Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path),
    );
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    final body = utf8.encode(
      jsonEncode({
        'schema': architectureDescriptionProviderSchema,
        'description': description,
      }),
    );
    request.contentLength = body.length;
    request.add(body);
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok ||
        response.headers.contentType?.mimeType != ContentType.json.mimeType) {
      throw const FormatException('本机辅助服务需要返回 200 和 JSON。');
    }
    if (response.contentLength > architectureDescriptionProviderMaximumBytes) {
      throw const FormatException('辅助响应超过 64 KiB。');
    }
    var count = 0;
    final bounded = response.map((chunk) {
      count += chunk.length;
      if (count > architectureDescriptionProviderMaximumBytes) {
        throw const FormatException('辅助响应超过 64 KiB。');
      }
      return chunk;
    });
    try {
      return await utf8.decoder.bind(bounded).join();
    } on FormatException {
      throw const FormatException('辅助响应的编码或大小不合法。');
    }
  }
}
