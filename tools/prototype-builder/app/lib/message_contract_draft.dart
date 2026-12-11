import 'package:prototype_domain/prototype_domain.dart';

/// 手写消息契约的输入。
///
/// 消息契约拥有语义、交付、顺序、幂等、deadline、重试 owner、死信和 schema。
/// 手写契约没有业务项来源，因此不带 `capabilityRef`，创建时写入 `manual` 标记，
/// 不伪装成目录派生结果。
class MessageContractDraft {
  const MessageContractDraft({
    required this.family,
    required this.name,
    required this.ownerRef,
    required this.producers,
    required this.consumers,
    required this.linkRefs,
    required this.semantic,
    required this.delivery,
    required this.deadlineMs,
    required this.retryOwner,
    required this.schemaRef,
    this.orderingKey,
    this.idempotencyKey,
    this.dlq = false,
  });

  /// 消息 ID 的后半段；完整 ID 是 `message.<family>`。
  final String family;
  final String name;
  final String? ownerRef;
  final List<String> producers;
  final List<String> consumers;
  final List<String> linkRefs;
  final String semantic;
  final String delivery;
  final int? deadlineMs;
  final String? retryOwner;
  final String schemaRef;
  final String? orderingKey;
  final String? idempotencyKey;
  final bool dlq;
}

/// 一次创建/改写的结果：契约本身 + 补齐反向索引后的完整链路列表。
///
/// 链路只负责传输，`messageRefs` 是消息 `linkRefs` 的反向引用；两者必须同时
/// 写入，否则同一条关系会出现两个互相矛盾的来源。
class MessageContractCreation {
  final BlueprintObject contract;
  final List<BlueprintObject> links;

  const MessageContractCreation({required this.contract, required this.links});
}

/// 草稿的校验与派生结果。`issues` 非空时不产生任何对象。
class MessageContractDraftResult {
  final MessageContractCreation? creation;
  final List<String> issues;

  const MessageContractDraftResult._({this.creation, required this.issues});

  bool get isSuccess => creation != null;
}

/// 把表单草稿变成可进入组合诊断的消息契约对象。
///
/// 这里只拒绝 `MESSAGE-02..06` 会阻断的缺字段，不发明额外规则：一个手写契约
/// 要么可以直接进入装配与生成，要么带着明确的修复提示留在表单里。
class MessageContractDraftBuilder {
  const MessageContractDraftBuilder._();

  static final RegExp _familyPattern = RegExp(r'^[a-z][a-z0-9_]*$');

  static MessageContractDraftResult build({
    required MessageContractDraft draft,
    required ArchitectureBlueprint architecture,
    String? replacingId,
  }) {
    final roleIds = {for (final role in architecture.roles) role.id};
    final linkIds = {for (final link in architecture.links) link.id};
    final takenIds = {for (final object in architecture.allObjects) object.id};
    final issues = <String>[];
    final family = draft.family.trim();
    final id = replacingId ?? 'message.$family';
    if (replacingId == null) {
      if (family.isEmpty) {
        issues.add('消息 ID 不能为空；它同时是生成代码和装配图的稳定引用。');
      } else if (!_familyPattern.hasMatch(family)) {
        issues.add('消息 ID 只能使用小写字母、数字和下划线，并以小写字母开头，例如 actor_state。');
      } else if (takenIds.contains(id)) {
        issues.add('$id 已被占用；ID 是稳定引用，不会自动改号，请换一个消息 ID。');
      }
    }
    if (draft.name.trim().isEmpty) issues.add('显示名不能为空。');

    final ownerRef = draft.ownerRef;
    if (ownerRef == null || !roleIds.contains(ownerRef)) {
      issues.add('必须选择一个角色作为语义 owner。');
    }
    final producers = _clean(draft.producers);
    final consumers = _clean(draft.consumers);
    if (producers.isEmpty) issues.add('至少选择一个生产者角色：消息没有生产端就无法进入装配图。');
    if (consumers.isEmpty) issues.add('至少选择一个消费者角色。');
    final unknownEndpoints = {
      ...producers.where((ref) => !roleIds.contains(ref)),
      ...consumers.where((ref) => !roleIds.contains(ref)),
    };
    if (unknownEndpoints.isNotEmpty) {
      issues.add('生产者/消费者必须是角色对象：${unknownEndpoints.join('、')}。');
    }
    final linkRefs = _clean(draft.linkRefs);
    if (linkRefs.isEmpty) {
      issues.add('至少绑定一条承载链路；链路只负责传输，但消息必须有传输路径。');
    }
    final unknownLinks = linkRefs
        .where((ref) => !linkIds.contains(ref))
        .toList();
    if (unknownLinks.isNotEmpty) {
      issues.add('链路绑定必须指向 link 对象：${unknownLinks.join('、')}。');
    }
    if (!messageSemantics.contains(draft.semantic)) {
      issues.add('消息语义必须是 ${messageSemantics.join('/')} 之一。');
    }
    if (!messageDeliveries.contains(draft.delivery)) {
      issues.add('交付保证必须是 ${messageDeliveries.join('/')} 之一。');
    }
    final schemaRef = draft.schemaRef.trim();
    if (schemaRef.isEmpty) {
      issues.add('schemaRef 不能为空；没有 schema 无法生成编解码或契约测试。');
    }
    final deadline = draft.deadlineMs;
    if (deadline == null || deadline < 1) {
      issues.add('deadlineMs 必须是大于 0 的整数。');
    }
    final retryOwner = draft.retryOwner;
    if (!isValidRetryOwner(retryOwner, [...producers, ...consumers])) {
      issues.add(
        '重试 owner 必须来自生产者、消费者或 producer/consumer/none；每条消息只能有一个重试 owner。',
      );
    }
    if (issues.isNotEmpty) {
      return MessageContractDraftResult._(issues: List.unmodifiable(issues));
    }
    final orderingKey = _optional(draft.orderingKey);
    final idempotencyKey = _optional(draft.idempotencyKey);
    final retryOwnerMode = switch (retryOwner) {
      'none' => 'none',
      'producer' => 'producer',
      'consumer' => 'consumer',
      _ => 'role',
    };
    final contract = BlueprintObject(
      id: id,
      kind: 'messageContract',
      name: draft.name.trim(),
      scope: ScopeKind.message,
      scopeRef: ownerRef,
      refs: _unique([ownerRef!, ...producers, ...consumers, ...linkRefs]),
      attributes: {
        'ownerRef': ownerRef,
        'producers': List<String>.unmodifiable(producers),
        'consumers': List<String>.unmodifiable(consumers),
        'semantic': draft.semantic,
        'delivery': draft.delivery,
        'orderingKey': ?orderingKey,
        'idempotencyKey': ?idempotencyKey,
        'deadlineMs': deadline,
        'retryOwner': retryOwner,
        'retryOwnerMode': retryOwnerMode,
        'dlq': draft.dlq,
        'schemaRef': schemaRef,
        'linkRefs': List<String>.unmodifiable(linkRefs),
        'unknownResult': draft.semantic == 'command',
        'manual': true,
      },
    );
    final previous = architecture.messageContracts
        .where((item) => item.id == contract.id)
        .firstOrNull;
    return MessageContractDraftResult._(
      creation: MessageContractCreation(
        contract: contract,
        links: _syncReverseIndex(
          architecture: architecture,
          contract: contract,
          replaced: previous,
        ),
      ),
      issues: const [],
    );
  }

  /// 删除手写契约时同步清理链路反向索引，避免 `MESSAGE-08` 出现悬空引用。
  static List<BlueprintObject> removeFromLinks(
    List<BlueprintObject> links,
    String messageId,
  ) => [
    for (final link in links)
      if (_linkMessageRefs(link).contains(messageId))
        link.copyWith(
          attributes: Map<String, dynamic>.unmodifiable({
            ...link.attributes,
            'messageRefs': List<String>.unmodifiable(
              _linkMessageRefs(link).where((ref) => ref != messageId).toList()
                ..sort(),
            ),
          }),
        )
      else
        link,
  ];

  /// 让被绑定链路的 `messageRefs` 与新契约一致。
  ///
  /// 只改写受影响链路：新建时补上本条消息，改绑时移除旧链路并补新链路；其余
  /// 链路原样返回，不重写用户已有内容。索引按 ID 排序，重复执行结果相同。
  static List<BlueprintObject> _syncReverseIndex({
    required ArchitectureBlueprint architecture,
    required BlueprintObject contract,
    required BlueprintObject? replaced,
  }) {
    final next = {
      for (final ref in _stringList(contract.attributes['linkRefs'])) ref,
    };
    final previous = {
      for (final ref in _stringList(replaced?.attributes['linkRefs'])) ref,
    };
    final affected = {...next, ...previous};
    if (affected.isEmpty) return architecture.links;
    return [
      for (final link in architecture.links)
        if (!affected.contains(link.id))
          link
        else
          link.copyWith(
            attributes: Map<String, dynamic>.unmodifiable({
              ...link.attributes,
              'messageRefs': List<String>.unmodifiable(
                <String>{
                  for (final item in architecture.messageContracts)
                    if (item.id != contract.id &&
                        _stringList(
                          item.attributes['linkRefs'],
                        ).contains(link.id))
                      item.id,
                  if (next.contains(link.id)) contract.id,
                }.toList()..sort(),
              ),
            }),
          ),
    ];
  }

  static List<String> _linkMessageRefs(BlueprintObject link) =>
      _stringList(link.attributes['messageRefs']);

  static List<String> _stringList(Object? raw) => raw is List
      ? raw.whereType<String>().toList(growable: false)
      : const <String>[];

  static List<String> _clean(Iterable<String> values) => _unique(
    values.map((value) => value.trim()).where((value) => value.isNotEmpty),
  );

  static List<String> _unique(Iterable<String> values) =>
      <String>{...values}.toList(growable: false);

  static String? _optional(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
