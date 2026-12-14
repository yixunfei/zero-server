import 'dart:async';

import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 同一窗口串行更新独立副本。延时内的编辑合并，写入期间仅保留最新待存快照。
class DraftRecovery {
  DraftRecovery(this.store, this.warn);
  final WorkbenchHistory store;
  final void Function(String) warn;
  String _slot = newRecoveryId();
  String get slot => _slot;
  String? _seen;
  Timer? _timer;
  Future<void> _queue = Future.value();
  bool _pending = false;
  bool _reported = false;
  RecoveryEntry? _original;

  void observe(
    String signature,
    bool dirty,
    BlueprintDocument Function() snapshot,
  ) {
    if (signature == _seen) return;
    _seen = signature;
    if (!dirty) {
      clear();
      return;
    }
    final id = slot;
    _pending = true;
    _timer ??= Timer(const Duration(seconds: 1), () {
      _timer = null;
      final doc = snapshot();
      final revision = _seen;
      _enqueue(() async {
        if (id == slot && revision == _seen) await store.saveRecovery(id, doc);
      });
    });
  }

  void _enqueue(Future<void> Function() work) {
    _queue = _queue.then((_) => work()).catchError((Object error) {
      if (!_reported) warn('恢复副本未能更新，请手动保存草稿并检查本机存储。');
      _reported = true;
    });
  }

  /// 只释放本窗口的临时副本。恢复来源保留到正式草稿保存成功。
  Future<void> clear({bool saved = false}) {
    _timer?.cancel();
    _timer = null;
    if (_pending) {
      final id = slot;
      _pending = false;
      _enqueue(() => store.forget(id));
    }
    final entry = _original;
    if (saved && entry != null) {
      _original = null;
      _enqueue(() => store.forget(entry.slot, expected: entry.digest));
    }
    return _queue;
  }

  void open(RecoveryEntry? original) {
    clear();
    _slot = newRecoveryId();
    _original = original;
    _seen = null;
    _reported = false;
  }

  void dispose() => _timer?.cancel();
}
