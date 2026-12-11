import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'network_acceptance_config.dart';

/// 已连接业务通道关闭；不把超时冒充服务端拒绝。
class NetworkPeerClosed implements Exception {
  const NetworkPeerClosed();
}

/// 共享独立线缆客户端：910001、严格UTF8、有界TCP前缀/WS binary帧。
/// 每个实例一次调用，close可取消在途/晚到连接；不自动重试。
class NetworkBusinessWire {
  final Duration timeout;
  Socket? _socket;
  WebSocket? _websocket;
  StreamIterator<List<int>>? _tcp;
  StreamIterator<dynamic>? _ws;
  final List<int> _buffer = [];
  bool _closed = false;
  NetworkBusinessWire(this.timeout);

  Future<void> connect(String transport, int port) async {
    if (_closed) throw const NetworkPeerClosed();
    if (transport == 'tcp') {
      final socket = await Socket.connect('127.0.0.1', port, timeout: timeout);
      if (_closed) {
        socket.destroy();
        throw const NetworkPeerClosed();
      }
      _socket = socket;
      _tcp = StreamIterator<List<int>>(socket);
    } else if (transport == 'websocket') {
      final socket = await WebSocket.connect('ws://127.0.0.1:$port/business')
          .then((lateSocket) async {
        if (_closed) {
          await lateSocket.close();
        } else {
          _websocket = lateSocket;
        }
        return lateSocket;
      }).timeout(timeout);
      if (_closed) {
        await socket.close();
        throw const NetworkPeerClosed();
      }
      _websocket = socket;
      _ws = StreamIterator<dynamic>(socket);
    } else {
      throw const NetworkAcceptanceFailure('unsupported business transport');
    }
  }

  Future<String> request(String text, {int requestId = 77}) async {
    _send(encodeNetworkBusinessFrame(text, requestId: requestId));
    final response = await _frame().timeout(timeout);
    return decodeNetworkBusinessFrame(response, requestId: requestId);
  }

  /// 已建立连接后发送错误协议版本，必须由对端关闭；超时/正常响应均失败。
  Future<void> requireInvalidFrameRejected() async {
    _send(encodeNetworkBusinessFrame('invalid', protocolVersion: 2));
    try {
      await _frame().timeout(timeout);
    } on NetworkPeerClosed {
      return;
    } on SocketException {
      return; // 对端在无效帧后reset同样为明确拒绝；connect发生在本方法之外。
    } on WebSocketException {
      return;
    }
    throw const NetworkAcceptanceFailure(
        'invalid business frame received a response');
  }

  void _send(List<int> bytes) {
    if (_closed) throw const NetworkPeerClosed();
    if (_socket != null) {
      final prefix = ByteData(4)..setUint32(0, bytes.length);
      _socket!.add([...prefix.buffer.asUint8List(), ...bytes]);
    } else if (_websocket != null) {
      _websocket!.add(bytes);
    } else {
      throw const NetworkAcceptanceFailure('business channel is not connected');
    }
  }

  Future<List<int>> _read(int length) async {
    if (length < 0 || length > 8192) {
      throw const NetworkAcceptanceFailure('TCP frame exceeds budget');
    }
    while (_buffer.length < length) {
      if (!await _tcp!.moveNext()) throw const NetworkPeerClosed();
      if (_buffer.length + _tcp!.current.length > 16384) {
        throw const NetworkAcceptanceFailure(
            'TCP receive buffer exceeds budget');
      }
      _buffer.addAll(_tcp!.current);
    }
    final result = _buffer.sublist(0, length);
    _buffer.removeRange(0, length);
    return result;
  }

  Future<List<int>> _frame() async {
    if (_tcp != null) {
      final prefix = await _read(4);
      final length =
          ByteData.sublistView(Uint8List.fromList(prefix)).getUint32(0);
      return _read(length);
    }
    if (_ws == null || !await _ws!.moveNext()) throw const NetworkPeerClosed();
    final data = _ws!.current;
    if (data is! List<int> || data.length > 8192) {
      throw const NetworkAcceptanceFailure(
          'expected bounded WebSocket binary frame');
    }
    return data;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _socket?.destroy();
    try {
      if (_websocket != null) {
        await _websocket!.close().timeout(const Duration(seconds: 1));
      }
    } finally {
      await _tcp?.cancel();
      await _ws?.cancel();
    }
  }
}

/// 编码独立协议客户端输入；仅测试可指定非法版本用于拒绝场景。
List<int> encodeNetworkBusinessFrame(String text,
    {int requestId = 77, int protocolVersion = 1}) {
  final bytes = utf8.encode(text);
  if (bytes.length > 4096) {
    throw const NetworkAcceptanceFailure('business text exceeds 4096 bytes');
  }
  final id = ByteData(8)..setInt64(0, requestId);
  final payload = [...id.buffer.asUint8List(), ...bytes];
  return [
    90,
    82,
    79,
    49,
    ..._uint(1),
    ..._uint(protocolVersion),
    ..._uint(0),
    ..._uint(910001),
    ..._uint(0),
    ..._uint(payload.length),
    ...payload
  ];
}

List<int> _uint(int value) {
  final bytes = <int>[];
  while (value > 127) {
    bytes.add((value & 127) | 128);
    value >>= 7;
  }
  return [...bytes, value];
}

String decodeNetworkBusinessFrame(List<int> bytes, {int requestId = 77}) {
  if (bytes.length > 8192 ||
      bytes.length < 12 ||
      bytes.take(4).join(',') != '90,82,79,49') {
    throw const NetworkAcceptanceFailure('invalid business response header');
  }
  var offset = 4;
  int uint() {
    var value = 0;
    for (var shift = 0; shift < 35; shift += 7) {
      if (offset >= bytes.length) break;
      final current = bytes[offset++];
      value |= (current & 127) << shift;
      if (current < 128) return value;
    }
    throw const NetworkAcceptanceFailure('invalid response varint');
  }

  if (uint() != 1 ||
      uint() != 1 ||
      uint() != 0 ||
      uint() != 910001 ||
      uint() != 0) {
    throw const NetworkAcceptanceFailure('unexpected business protocol');
  }
  final length = uint();
  if (length < 8 || length > 4104 || offset + length != bytes.length) {
    throw const NetworkAcceptanceFailure('invalid response payload length');
  }
  final payload = Uint8List.fromList(bytes.sublist(offset));
  if (ByteData.sublistView(payload).getInt64(0) != requestId) {
    throw const NetworkAcceptanceFailure('business correlation mismatch');
  }
  return utf8.decode(payload.sublist(8));
}
