import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

const _base = BlueprintDocument(
  schemaVersion: '2.0.0',
  project: ProjectSpec(id: 'assistant-transport', name: 'Transport fixture'),
);
const _description = '本地运行一个探针职责。\n外部依赖待决定。';
const _reply = '{"schema":"architecture-description-v1","suggestions":['
    '{"line":1,"statement":"runtime offline"},'
    '{"line":1,"statement":"service role.probe local 探针"}]}';

Future<HttpServer> _listen() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  return server;
}

void main() {
  test('sends only the selected text and applies reviewed suggestions',
      () async {
    final server = await _listen();
    final received = Completer<({String method, String path, Object? body})>();
    server.listen((request) async {
      received.complete((
        method: request.method,
        path: request.uri.path,
        body: jsonDecode(await utf8.decoder.bind(request).join()),
      ));
      await (request.response
            ..headers.contentType = ContentType.json
            ..write(_reply))
          .close();
    });
    final request = LoopbackArchitectureDescriptionProvider(server.port)
        .submit(_description);
    final response = await request.response;
    final payload = await received.future;
    expect((payload.method, payload.path),
        ('POST', '/architecture-description/v1'));
    expect(payload.body, {
      'schema': 'architecture-description-v1',
      'description': _description,
    });
    final proposal = const StructuredArchitectureDescription()
        .previewSuggested(_base, _description, response);
    expect(proposal.changes.map((item) => item.suggestion),
        ['runtime offline', 'service role.probe local 探针']);
    expect(proposal.questions.single.line, 2);
    final accepted = proposal.accept(_base);
    expect(accepted.requirements.rawDescription, _description);
    expect(accepted.architecture.roles.single.id, 'role.probe');
    expect(_base.architecture.roles, isEmpty);
  });

  test('does not follow a redirect', () async {
    final server = await _listen();
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      await request.drain<void>();
      await (request.response
            ..statusCode = HttpStatus.temporaryRedirect
            ..headers.set(HttpHeaders.locationHeader, '/unexpected'))
          .close();
    });
    final response = LoopbackArchitectureDescriptionProvider(server.port)
        .submit(_description)
        .response;
    await expectLater(response, throwsFormatException);
    expect(paths, ['/architecture-description/v1']);
  });

  test('rejects a chunked response over the byte budget', () async {
    final server = await _listen();
    server.listen((request) async {
      await request.drain<void>();
      await (request.response
            ..headers.contentType = ContentType.json
            ..bufferOutput = false
            ..add(List.filled(64 * 1024 + 1, 32)))
          .close();
    });
    final response = LoopbackArchitectureDescriptionProvider(server.port)
        .submit(_description)
        .response;
    await expectLater(
        response,
        throwsA(isA<FormatException>().having(
          (issue) => issue.message,
          'message',
          contains('大小'),
        )));
  });

  test('rejects malformed UTF-8 from the provider', () async {
    final server = await _listen();
    server.listen((request) async {
      await request.drain<void>();
      await (request.response
            ..headers.contentType = ContentType.json
            ..add([0xff]))
          .close();
    });
    final response = LoopbackArchitectureDescriptionProvider(server.port)
        .submit(_description)
        .response;
    await expectLater(
        response,
        throwsA(isA<FormatException>().having(
          (issue) => issue.message,
          'message',
          contains('编码'),
        )));
  });

  test('a provider that withholds its body times out', () async {
    final server = await _listen();
    final entered = Completer<void>();
    server.listen((request) async {
      await request.drain<void>();
      entered.complete();
    });
    final response = LoopbackArchitectureDescriptionProvider(
      server.port,
      timeout: const Duration(milliseconds: 350),
    ).submit(_description).response;
    final timeout = expectLater(
        response,
        throwsA(isA<FormatException>().having(
          (issue) => issue.message,
          'message',
          contains('超时'),
        )));
    await entered.future;
    await timeout;
  });

  test('cancels a live request after the local server reads it', () async {
    final server = await _listen();
    final received = Completer<String>();
    server.listen((request) async {
      received.complete(await utf8.decoder.bind(request).join());
    });
    final request = LoopbackArchitectureDescriptionProvider(server.port)
        .submit(_description);
    final cancelled =
        expectLater(request.response, throwsA(isA<HttpException>()));
    expect(await received.future, contains(_description.split('\n').first));
    request.cancel();
    await cancelled;
  });
}
