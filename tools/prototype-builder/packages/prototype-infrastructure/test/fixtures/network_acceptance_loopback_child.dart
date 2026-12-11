import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../tool/network_acceptance_config.dart';
import '../../tool/network_acceptance_wire.dart';

Future<void> main(List<String> arguments) async {
  // 独立Dart子进程拥有线缆夹具和关闭流程，避免把测试进程的监听器当Java资源。
  if (arguments.isNotEmpty) {
    if (arguments.single == '--reject') {
      exitCode = 64;
      return;
    }
    final fixture = await _LoopbackFixture.start();
    stdout.writeln(
        'BUSINESS_READY tcp=${fixture.tcp.port} websocket=${fixture.websocket.port}');
    await stdin.drain<void>();
    await fixture.close();
    stdout
        .writeln('FIXTURE_CUSTOM_REQUESTS ${fixture.customRequests.join(',')}');
    return;
  }
}

class _LoopbackFixture {
  final ServerSocket tcp;
  final HttpServer websocket;
  final customRequests = <String>[];
  final _peers = <Socket>[];
  final _websockets = <WebSocket>[];
  _LoopbackFixture(this.tcp, this.websocket);
  static Future<_LoopbackFixture> start() async {
    final fixture = _LoopbackFixture(
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
        await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    fixture.tcp.listen((socket) {
      fixture._peers.add(socket);
      unawaited(fixture._serveTcp(socket));
    });
    fixture.websocket.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      fixture._websockets.add(socket);
      socket.listen((frame) {
        try {
          socket.add(fixture._reply(frame as List<int>, 'websocket'));
        } on NetworkAcceptanceFailure {
          unawaited(socket.close());
        }
      });
    });
    return fixture;
  }

  List<int> _reply(List<int> frame, String transport) {
    final id =
        ByteData.sublistView(Uint8List.fromList(frame), 12, 20).getInt64(0);
    final text = decodeNetworkBusinessFrame(frame, requestId: id);
    if (text == 'user-create:用户业务规则') {
      customRequests.add(transport);
      stdout.writeln('FIXTURE_CUSTOM_REQUEST $transport');
    }
    return encodeNetworkBusinessFrame(
        text == 'user-create:用户业务规则' ? 'OK\n用户业务规则' : 'Hello, $text',
        requestId: id);
  }

  Future<void> _serveTcp(Socket socket) async {
    final input = StreamIterator<List<int>>(socket);
    final pending = <int>[];
    Future<List<int>> read(int size) async {
      while (pending.length < size) {
        if (!await input.moveNext()) throw const NetworkPeerClosed();
        pending.addAll(input.current);
      }
      final bytes = pending.sublist(0, size);
      pending.removeRange(0, size);
      return bytes;
    }

    try {
      final prefix = await read(4);
      final size =
          ByteData.sublistView(Uint8List.fromList(prefix)).getUint32(0);
      final response = _reply(await read(size), 'tcp');
      final encoded = ByteData(4)..setUint32(0, response.length);
      socket.add([...encoded.buffer.asUint8List(), ...response]);
      await socket.flush();
    } on NetworkAcceptanceFailure {
      socket.destroy();
    } finally {
      await input.cancel();
      socket.destroy();
    }
  }

  Future<void> close() async {
    for (final peer in _peers) {
      peer.destroy();
    }
    for (final peer in _websockets) {
      await peer.close();
    }
    await tcp.close();
    await websocket.close(force: true);
  }
}
