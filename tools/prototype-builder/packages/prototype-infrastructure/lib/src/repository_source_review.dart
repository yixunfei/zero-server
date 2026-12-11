import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 本次实际读取来源得到的候选，不持有文件资源，也不写入工程。
/// UI/CLI展示差异并显式应用；设计变化后必须重新准备，生成时仍核验真实源码。
class RepositorySourceReview {
  final String _original;
  final String _candidate;
  final String? previousDigest;
  final String nextDigest;
  final List<String> modules;
  final List<String> removedContracts;
  final List<String> addedContracts;

  /// 契约ID相同而绑定内容改变时保留原/新快照；集合和元素均不可变。
  final List<Map<String, String>> changedBindings;

  RepositorySourceReview(
      {required BlueprintDocument original,
      required BlueprintDocument candidate,
      required Iterable<String> modules})
      : _original = const BlueprintCodec().encode(original),
        _candidate = const BlueprintCodec().encode(candidate),
        previousDigest = original.artifacts.singleOrNull?.digest,
        nextDigest = candidate.artifacts.single.digest,
        modules = List.unmodifiable(modules.toList()..sort()),
        removedContracts = List.unmodifiable(original.bindings
            .where((b) => !candidate.bindings
                .any((next) => next.contractRef == b.contractRef))
            .map((b) => b.contractRef)
            .toList()
          ..sort()),
        addedContracts = List.unmodifiable(candidate.bindings
            .where((b) => !original.bindings
                .any((old) => old.contractRef == b.contractRef))
            .map((b) => b.contractRef)
            .toList()
          ..sort()),
        changedBindings = _changes(original, candidate);

  static List<Map<String, String>> _changes(
      BlueprintDocument original, BlueprintDocument candidate) {
    final before = {
      for (final binding in original.bindings)
        binding.contractRef: jsonEncode(binding.toJson())
    };
    final changed = <Map<String, String>>[];
    for (final binding in candidate.bindings) {
      final previous = before[binding.contractRef];
      final next = jsonEncode(binding.toJson());
      if (previous != null && previous != next) {
        changed.add(Map.unmodifiable({
          'contractRef': binding.contractRef,
          'before': previous,
          'after': next,
        }));
      }
    }
    changed.sort((a, b) => a['contractRef']!.compareTo(b['contractRef']!));
    return List.unmodifiable(changed);
  }

  /// 同一设计和来源候选的精确确认标识；不包含绝对目录或凭据。
  String get confirmationId =>
      sha256.convert(utf8.encode('$_original\n$_candidate')).toString();

  BlueprintDocument apply(BlueprintDocument current) {
    if (const BlueprintCodec().encode(current) != _original) {
      throw const ProjectGenerationException('设计已变化，请重新审查来源差异；旧候选未应用。');
    }
    return const BlueprintCodec().decode(_candidate);
  }

  Map<String, Object?> toJson() => {
        'previousDigest': previousDigest,
        'nextDigest': nextDigest,
        'modules': modules,
        'removedContracts': removedContracts,
        'addedContracts': addedContracts,
        'changedBindings': changedBindings,
        'confirmationId': confirmationId,
        'writesProject': false,
        'runtimeVerified': false,
        'productionReady': false,
      };
}
