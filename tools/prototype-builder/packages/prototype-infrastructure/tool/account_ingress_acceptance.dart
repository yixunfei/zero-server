import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'account_wallet_acceptance_session.dart';
import 'account_wallet_acceptance_wire.dart';

/// 真实组合进程的固定六序列；认证凭据只用于请求，不写日志。
Future<Map<String, double>> ingressSnapshot(
    int monitorPort, AccountWalletSession session, String bearer) async {
  final (status, text) =
      await accountWalletHttpGet(session, monitorPort, 'metrics', bearer);
  if (status != 200 ||
      !text.contains('zero_monitor_additional_metrics_up 1.0')) {
    throw StateError('game ingress snapshot unavailable');
  }
  final result = <String, double>{};
  for (final line in const LineSplitter().convert(text)) {
    if (!line.startsWith('zero_game_')) continue;
    final fields = line.split(' ');
    if (fields.length != 2) throw StateError('unexpected ingress series');
    result[fields[0]] = double.parse(fields[1]);
  }
  final expected = {
    'zero_game_connections',
    'zero_game_requests_in_flight',
    for (final outcome in ['success', 'error', 'busy', 'invalid'])
      'zero_game_requests_total{outcome="$outcome"}'
  };
  if (result.length != 6 || !expected.containsAll(result.keys)) {
    throw StateError('ingress labels or series changed');
  }
  return result;
}

/// 在首个业务请求前调用；进程重启后六个计数均从零开始。
Future<void> verifyIngressReset(
    int monitorPort, AccountWalletSession session, String bearer) async {
  final snapshot = await ingressSnapshot(monitorPort, session, bearer);
  if (snapshot.values.any((value) => value != 0)) {
    throw StateError('game ingress did not start at zero');
  }
}

/// 独占一条真实连接，核对有效 token、无效 token 和非法 JSON 的精确增量。
Future<void> verifyIngressTraffic(int gamePort, int monitorPort,
    String sessionToken, AccountWalletSession session, String bearer) async {
  final before = await ingressSnapshot(monitorPort, session, bearer);
  final connecting =
      WebSocket.connect('ws://127.0.0.1:$gamePort/ws').then((socket) async {
    if (session.cancelled || session.closing) {
      await socket.close();
      throw StateError('cancelled');
    }
    return socket;
  });
  final socket = await session.wait(connecting);
  final responses = StreamIterator<dynamic>(socket);
  try {
    Future<Map> send(Object value) async {
      socket.add(value is String ? value : jsonEncode(value));
      if (!await session.wait(responses.moveNext(),
          timeout: const Duration(seconds: 10))) {
        throw StateError('ingress probe disconnected');
      }
      final frame = responses.current;
      if (frame is! String || utf8.encode(frame).length > 65536)
        throw StateError('invalid bounded ingress response');
      return jsonDecode(frame) as Map;
    }

    final ok = await send({
      'protocolVersion': 1,
      'requestId': 'metric-ok',
      'type': 'session.status',
      'sessionToken': sessionToken
    });
    final denied = await send({
      'protocolVersion': 1,
      'requestId': 'metric-denied',
      'type': 'session.status',
      'sessionToken': 'invalid'
    });
    final invalid = await send('not-json');
    if (ok['ok'] != true ||
        denied['code'] != 'SESSION_UNAVAILABLE' ||
        invalid['code'] != 'INVALID_COMMAND') {
      throw StateError('unexpected real ingress response');
    }
    final after = await ingressSnapshot(monitorPort, session, bearer);
    final increments = {
      'zero_game_connections': 1,
      'zero_game_requests_in_flight': 0,
      'zero_game_requests_total{outcome="success"}': 1,
      'zero_game_requests_total{outcome="error"}': 1,
      'zero_game_requests_total{outcome="busy"}': 0,
      'zero_game_requests_total{outcome="invalid"}': 1,
    };
    for (final entry in increments.entries) {
      if (after[entry.key]! - before[entry.key]! != entry.value) {
        throw StateError('unexpected delta for ${entry.key}');
      }
    }
  } finally {
    try {
      await socket.close().timeout(const Duration(seconds: 3));
    } finally {
      await responses.cancel().timeout(const Duration(seconds: 3));
    }
  }
  for (var attempt = 0; attempt < 30; attempt++) {
    final after = await ingressSnapshot(monitorPort, session, bearer);
    if (after['zero_game_connections'] == before['zero_game_connections'])
      return;
    await session.delay(const Duration(milliseconds: 100));
  }
  throw StateError('closed ingress connection did not drain');
}
