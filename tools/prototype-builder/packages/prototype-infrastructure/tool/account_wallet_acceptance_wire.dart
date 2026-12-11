import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'account_wallet_acceptance_project.dart';
import 'account_wallet_acceptance_session.dart';
import 'network_acceptance_config.dart';

/// Existing version-1 account/wallet JSON protocol, one bounded correlation map.
class AccountWalletClient {
  final WebSocket socket;
  final AccountWalletSession session;
  final Map<String, Completer<Map<String, dynamic>>> _pending = {};
  late final StreamSubscription<dynamic> _subscription;
  int _sequence = 0;
  late final int _clientId = ++session.protocolClientSequence;
  String? _wireFailure;
  String? _lastMessageKind;
  final Queue<_Notification> _notifications = Queue();
  Completer<void>? _notificationChanged;
  int _notificationSequence = 0;
  bool _observing = false;
  bool _closed = false;
  int get notificationSequence => _notificationSequence;
  AccountWalletClient(this.socket, this.session) {
    _subscription = socket.listen(_response,
        onDone: () => _fail('socket closed'),
        onError: (Object _) => _fail('socket transport failed'));
  }

  static Future<AccountWalletClient> connect(
      int port, AccountWalletContext context) async {
    final session = context.session;
    session.ensureActive();
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    context.onClose(() async {
      http.close(force: true);
    });
    final connecting =
        WebSocket.connect('ws://127.0.0.1:$port/ws', customClient: http)
            .then((socket) async {
      if (session.cancelled || session.closing) {
        await socket.close();
        throw const NetworkAcceptanceFailure('cancelled');
      }
      final client = AccountWalletClient(socket, session);
      context.onClose(client.close);
      return client;
    });
    return session.wait(connecting);
  }

  void _response(dynamic frame) {
    try {
      requireAccountWallet(
          frame is String && utf8.encode(frame).length <= 65536,
          'response exceeds text frame budget');
      final response = jsonDecode(frame as String);
      requireAccountWallet(
          response is Map<String, dynamic> && response.length <= 128,
          'invalid protocol response');
      final value = response as Map<String, dynamic>;
      _lastMessageKind = value['type'] == 'room.stateChanged'
          ? 'room.stateChanged'
          : value['type'] == 'error'
              ? 'error'
              : 'response-or-unlisted-type';
      final id = value['requestId'];
      // A copied push may retain another request's ID. Route its declared type
      // before correlation, never letting a push complete a request future.
      if (value['type'] == 'room.stateChanged' && value['ok'] == true) {
        requireAccountWallet(
            value['roomId'] is String &&
                RegExp(r'^[A-Za-z0-9_.-]{1,128}$').hasMatch(value['roomId']) &&
                _roomStates.contains(value['state']),
            'invalid declared room notification');
        _event('room.stateChanged', 'OK',
            roomId: value['roomId'], state: value['state']);
        return;
      }
      if (id == null &&
          value['type'] == 'error' &&
          value['ok'] == false &&
          _codes.contains(value['code']) &&
          value['code'] != 'OK') {
        _event('error', _stableCode(value['code']));
        return;
      }
      requireAccountWallet(id is String && _pending.containsKey(id),
          'unexpected response correlation');
      _pending.remove(id)!.complete(value);
    } on Object catch (failure) {
      session.invalidProtocol = true;
      _fail(failure is NetworkAcceptanceFailure
          ? failure.message
          : 'invalid bounded protocol response');
      unawaited(close().catchError((Object _) {
        session.cleanupFailures.add('invalid response client cleanup failed');
      }));
    }
  }

  void _event(String kind, String code, {String? roomId, String? state}) {
    requireAccountWallet(
        session.protocolEvents.length < 1024 && _notifications.length < 64,
        'asynchronous protocol diagnostic budget exceeded');
    final evidence = <String, Object?>{
      'client': _clientId,
      'kind': kind,
      'code': code,
      if (state != null) 'state': state,
      'assertion': 'not-asserted',
      'observedAt': DateTime.now().toUtc().toIso8601String()
    };
    session.protocolEvents.add(evidence);
    _notifications.add(_Notification(
        ++_notificationSequence, kind, code, roomId, state, evidence));
    final changed = _notificationChanged;
    _notificationChanged = null;
    if (changed != null && !changed.isCompleted) changed.complete();
  }

  Future<void> expectRoomPush(String roomId, String state,
      {required int after}) async {
    requireAccountWallet(
        _roomStates.contains(state), 'unknown expected room state');
    await _observe(
        (event) =>
            event.kind == 'room.stateChanged' &&
            event.roomId == roomId &&
            event.state == state,
        after,
        rejectErrors: true);
  }

  Future<void> expectAsyncError(String code, {required int after}) async {
    requireAccountWallet(_codes.contains(code) && code != 'OK',
        'unknown expected asynchronous error');
    await _observe(
        (event) => event.kind == 'error' && event.code == code, after);
  }

  Future<_Notification> _observe(
      bool Function(_Notification) matches, int after,
      {bool rejectErrors = false}) async {
    requireAccountWallet(!_observing && after >= 0,
        'one bounded notification observer per client');
    _observing = true;
    final clock = Stopwatch()..start();
    try {
      _notifications.removeWhere((event) =>
          event.kind == 'room.stateChanged' && event.sequence <= after);
      while (true) {
        if (rejectErrors &&
            _notifications.any(
                (event) => event.sequence > after && event.kind == 'error')) {
          throw const NetworkAcceptanceFailure(
              'asynchronous error while awaiting healthy room push');
        }
        final found = _notifications
            .where((event) => event.sequence > after && matches(event));
        if (found.isNotEmpty) {
          final event = found.first;
          _notifications.remove(event);
          event.evidence['assertion'] = 'explicitly-expected';
          return event;
        }
        requireAccountWallet(!_closed, 'notification connection closed');
        final remaining = const Duration(seconds: 15) - clock.elapsed;
        if (remaining <= Duration.zero)
          throw TimeoutException('notification observation timed out');
        final changed = _notificationChanged ??= Completer<void>();
        await session.wait(changed.future, timeout: remaining);
      }
    } finally {
      _observing = false;
    }
  }

  /// A finite negative observation after the explicit rejected push result.
  Future<void> expectNoRoomPush(String roomId, {required int after}) async {
    void check() => requireAccountWallet(
        !_notifications.any((event) =>
            event.sequence > after &&
            event.kind == 'room.stateChanged' &&
            event.roomId == roomId),
        'revoked session received a room state notification');
    check();
    await session.delay(const Duration(milliseconds: 200));
    check();
  }

  void _fail(String diagnostic) {
    _wireFailure ??= diagnostic;
    for (final pending in _pending.values) {
      if (!pending.isCompleted)
        pending.completeError(NetworkAcceptanceFailure(diagnostic));
    }
    _pending.clear();
    final changed = _notificationChanged;
    _notificationChanged = null;
    if (changed != null && !changed.isCompleted)
      changed.completeError(NetworkAcceptanceFailure(diagnostic));
  }

  Future<Map<String, dynamic>> request(String type, Map<String, Object?> fields,
      {String? expectation}) async {
    session.ensureActive();
    requireAccountWallet(session.protocolOperations.length < 1024,
        'protocol diagnostic budget exceeded');
    final row = <String, Object?>{
      'client': _clientId,
      'operation': _operations.contains(type) ? type : 'unlisted-operation',
      'expectation':
          expectation == null ? 'response' : _stableCode(expectation),
      'status': 'sent',
      'startedAt': DateTime.now().toUtc().toIso8601String()
    };
    session.protocolOperations.add(row);
    final id = 'r-${_sequence++}';
    try {
      requireAccountWallet(!_closed && _pending.length < 64,
          'closed client or in-flight budget exceeded');
      requireAccountWallet(
          !fields.keys
              .any(const {'protocolVersion', 'requestId', 'type'}.contains),
          'request fields cannot override protocol envelope');
      final text = jsonEncode(
          {'protocolVersion': 1, 'requestId': id, 'type': type, ...fields});
      requireAccountWallet(
          utf8.encode(text).length <= 65536, 'request exceeds byte budget');
      final pending = Completer<Map<String, dynamic>>();
      _pending[id] = pending;
      socket.add(text);
      final response = await session.wait(pending.future);
      // Register actual successful credentials, not arbitrary negative fixture
      // inputs. External provider material and generated passwords are already
      // registered at their explicit sources before any process is started.
      if (response['ok'] == true &&
          (type == 'account.login' || type == 'account.register')) {
        final password = fields['password'];
        final token = response['sessionToken'];
        if (password is String) session.protect(password);
        if (token is String) session.protect(token);
      }
      final actual =
          response['ok'] == true ? 'OK' : _stableCode(response['code']);
      final matched = expectation == null ||
          (expectation == 'OK'
              ? response['ok'] == true
              : response['ok'] == false && expectation == actual);
      row.addAll({
        'actualCode': actual,
        'responseOk': response['ok'] is bool ? response['ok'] : null,
        'status': matched ? 'passed' : 'failed'
      });
      return response;
    } on Object catch (failure) {
      row.addAll({
        'status': session.cancelled
            ? 'cancelled'
            : failure is TimeoutException
                ? 'timed-out'
                : 'failed',
        'diagnostic': failure.runtimeType.toString(),
        'wireFailure': _wireFailure,
        'lastMessageKind': _lastMessageKind
      });
      rethrow;
    } finally {
      _pending.remove(id);
      row['finishedAt'] = DateTime.now().toUtc().toIso8601String();
    }
  }

  Future<Map<String, dynamic>> ok(
      String type, Map<String, Object?> fields) async {
    final response = await request(type, fields, expectation: 'OK');
    requireAccountWallet(
        response['ok'] == true, 'expected successful protocol response');
    return response;
  }

  Future<void> error(
      String type, Map<String, Object?> fields, String expected) async {
    final response = await request(type, fields, expectation: expected);
    requireAccountWallet(
        response['ok'] == false && response['code'] == expected,
        'expected exact protocol failure code');
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (_notifications.any((event) => event.kind == 'error')) {
      session.invalidProtocol = true;
    }
    _fail('client closed');
    try {
      await socket.close().timeout(const Duration(seconds: 3));
    } finally {
      await _subscription.cancel().timeout(const Duration(seconds: 3));
    }
  }
}

class _Notification {
  final int sequence;
  final String kind;
  final String code;
  final String? roomId;
  final String? state;
  final Map<String, Object?> evidence;
  const _Notification(this.sequence, this.kind, this.code, this.roomId,
      this.state, this.evidence);
}

const _roomStates = {'WAITING', 'READY', 'ACTIVE', 'FINISHED', 'CLOSED'};

String _stableCode(Object? value) =>
    _codes.contains(value) ? value as String : 'unlisted-error-code';
const _operations = {
  'account.register',
  'account.login',
  'session.revoke',
  'session.status',
  'player.profile',
  'player.rename',
  'room.create',
  'room.join',
  'room.ready',
  'room.start',
  'room.finish',
  'room.snapshot',
  'room.commandStatus',
  'match.status',
  'wallet.query',
  'wallet.grant',
  'wallet.result'
};
// Only finite public protocol/error identifiers; never echo an arbitrary code.
const _codes = {
  'OK',
  'ACCOUNT_EXISTS',
  'AUTH_FAILED',
  'AUTH_RATE_LIMITED',
  'AUTH_BACKEND_UNAVAILABLE',
  'IDENTITY_MISMATCH',
  'SESSION_UNAVAILABLE',
  'INVALID_COMMAND',
  'INVALID_STATE',
  'SERVER_BUSY',
  'SERVER_CLOSED',
  'UNKNOWN_TYPE',
  'ROOM_UNAVAILABLE',
  'ROOM_EXISTS',
  'ROOM_CAPACITY',
  'COMMAND_UNKNOWN',
  'COMMAND_ID_REUSED',
  'IDEMPOTENCY_CAPACITY',
  'FORBIDDEN',
  'GAME_DATA_UNAVAILABLE',
  'PROFILE_UNAVAILABLE',
  'PROFILE_CONFLICT',
  'SETTLEMENT_UNAVAILABLE',
  'SETTLEMENT_FORBIDDEN',
  'SETTLEMENT_CONFLICT',
  'SETTLEMENT_REQUIRES_TWO',
  'OPPONENT_RECONNECTING',
  'VERSION_CONFLICT',
  'WALLET_UNKNOWN_CURRENCY',
  'WALLET_RESULT_UNKNOWN',
  'WALLET_INSUFFICIENT_BALANCE',
  'WALLET_AMOUNT_OVERFLOW',
  'WALLET_IDEMPOTENCY_CONFLICT',
  'WALLET_WRITE_UNKNOWN'
};

/// Local monitor only; bounded body, deadline, cancellation and forced HTTP close.
Future<(int, String)> accountWalletHttpGet(AccountWalletSession session,
    int port, String endpoint, String? bearer) async {
  requireAccountWallet(const {'metrics', 'health', 'ready'}.contains(endpoint),
      'unknown monitor endpoint');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  Future<T> bounded<T>(Future<T> operation) {
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      return Future.error(
          TimeoutException('monitor request deadline exceeded'));
    }
    return session.wait(operation, timeout: remaining);
  }

  try {
    final request = await bounded(
        client.getUrl(Uri.parse('http://127.0.0.1:$port/$endpoint')));
    if (bearer != null) request.headers.set('Authorization', 'Bearer $bearer');
    final response = await bounded(request.close());
    final bytes = <int>[];
    final iterator = StreamIterator(response);
    try {
      while (await bounded(iterator.moveNext())) {
        bytes.addAll(iterator.current);
        requireAccountWallet(
            bytes.length <= 65536, 'monitor body exceeds byte budget');
      }
    } finally {
      client.close(force: true);
      await iterator.cancel().timeout(const Duration(seconds: 3));
    }
    return (response.statusCode, utf8.decode(bytes));
  } finally {
    client.close(force: true);
  }
}
