import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:test/test.dart';
import '../tool/network_acceptance_config.dart';
import '../tool/network_acceptance_wire.dart';

// 独立固定协议向量：ZRO1/v1/version1/flags0/id910001/ext0/payload9/id7/'A'。
const oracleFrame = [
  90,
  82,
  79,
  49,
  1,
  1,
  0,
  177,
  197,
  55,
  0,
  9,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
  7,
  65
];

Future<List<int>> readBytes(
    StreamIterator<List<int>> input, int length, List<int> pending) async {
  while (pending.length < length) {
    if (!await input.moveNext()) throw StateError('fixture EOF');
    pending.addAll(input.current);
  }
  final result = pending.sublist(0, length);
  pending.removeRange(0, length);
  return result;
}

void main() {
  test('independent fixed vector, correlation, framing and UTF8 rejection', () {
    expect(encodeNetworkBusinessFrame('A', requestId: 7), oracleFrame);
    expect(decodeNetworkBusinessFrame(oracleFrame, requestId: 7), 'A');
    expect(() => decodeNetworkBusinessFrame(oracleFrame, requestId: 8),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(() => decodeNetworkBusinessFrame([...oracleFrame, 0], requestId: 7),
        throwsA(isA<NetworkAcceptanceFailure>()));
    expect(
        () => decodeNetworkBusinessFrame([...oracleFrame.take(20), 255],
            requestId: 7),
        throwsFormatException);
    expect(() => encodeNetworkBusinessFrame('x' * 4097),
        throwsA(isA<NetworkAcceptanceFailure>()));
  });

  test('TCP real socket handles split prefix and exact correlation', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final client = NetworkBusinessWire(const Duration(seconds: 2));
    Socket? peer;
    final served = () async {
      peer = await server.first;
      final reader = StreamIterator<List<int>>(peer!);
      final pending = <int>[];
      final prefix = await readBytes(reader, 4, pending);
      final length =
          ByteData.sublistView(Uint8List.fromList(prefix)).getUint32(0);
      expect(await readBytes(reader, length, pending), oracleFrame);
      peer!.add([0, 0]);
      await peer!.flush();
      peer!.add([0, 21, ...oracleFrame]);
      await peer!.flush();
      await reader.cancel();
    }();
    try {
      await client.connect('tcp', server.port);
      expect(await client.request('A', requestId: 7), 'A');
      await served;
    } finally {
      await client.close();
      peer?.destroy();
      await server.close();
    }
  });

  test('WebSocket real binary socket uses business path and fixed frame',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final client = NetworkBusinessWire(const Duration(seconds: 2));
    WebSocket? peer;
    final served = () async {
      final request = await server.first;
      expect(request.uri.path, '/business');
      peer = await WebSocketTransformer.upgrade(request);
      final frame = await peer!.first;
      expect(frame, oracleFrame);
      peer!.add(oracleFrame);
    }();
    try {
      await client.connect('websocket', server.port);
      expect(await client.request('A', requestId: 7), 'A');
      await served;
    } finally {
      await client.close();
      await peer?.close();
      await server.close(force: true);
    }
  });

  test('invalid frame peer close is accepted but silent timeout is not refusal',
      () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final peers = <Socket>[];
    var close = true;
    final subscription = server.listen((peer) {
      peers.add(peer);
      peer.listen((_) {
        if (close) peer.destroy();
      });
    });
    try {
      final rejected = NetworkBusinessWire(const Duration(milliseconds: 250));
      await rejected.connect('tcp', server.port);
      await rejected.requireInvalidFrameRejected();
      await rejected.close();
      close = false;
      final silent = NetworkBusinessWire(const Duration(milliseconds: 250));
      try {
        await silent.connect('tcp', server.port);
        await expectLater(silent.requireInvalidFrameRejected(),
            throwsA(isA<TimeoutException>()));
      } finally {
        await silent.close();
      }
    } finally {
      for (final peer in peers) {
        peer.destroy();
      }
      await subscription.cancel();
      await server.close();
    }
  });
}
