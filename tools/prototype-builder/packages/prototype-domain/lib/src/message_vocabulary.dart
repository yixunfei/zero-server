/// 消息契约词汇表：语义、交付保证与重试 owner 字面量。
///
/// 校验器、生成器和手写编辑器共用这一份定义，避免“编辑器允许、校验拒绝”
/// 这类分叉；新增取值只改这里，不各自维护私有常量。
library;

/// 消息语义。`command` 有未知结果，`event`/`broadcast` 是单向通知，
/// `query` 是读，`request-response` 是一次往返，`snapshot`/`stream` 是状态通道。
const Set<String> messageSemantics = {
  'command',
  'event',
  'query',
  'request-response',
  'broadcast',
  'snapshot',
  'stream',
};

/// 交付保证。`exactly-once` 只在明确边界内可声明，不等于跨系统事务。
const Set<String> messageDeliveries = {
  'at-least-once',
  'at-most-once',
  'exactly-once',
  'best-effort',
};

/// 重试 owner 的显式字面量；除此之外只允许生产者或消费者角色 ID。
const Set<String> retryOwnerLiterals = {'producer', 'consumer', 'none'};

/// 重试 owner 是否合法：端点角色 ID 或显式字面量，且不能为空。
bool isValidRetryOwner(String? retryOwner, Iterable<String> endpoints) {
  if (retryOwner == null || retryOwner.isEmpty) return false;
  return retryOwnerLiterals.contains(retryOwner) ||
      endpoints.contains(retryOwner);
}

/// 重试 owner 模式与 owner 引用是否一致。
///
/// `none` 必须配 `none`；`producer`/`consumer` 可写字面量或对应端点的角色；
/// `role` 必须指向一个真实生产者/消费者。模式与引用不一致时，“唯一重试
/// owner”和“无人重试”会同时成立，验收无法推出确定行为。
bool retryOwnerModeMatches({
  required String mode,
  required String? owner,
  required Iterable<String> producers,
  required Iterable<String> consumers,
}) {
  if (owner == null || owner.isEmpty) return false;
  return switch (mode) {
    'none' => owner == 'none',
    'producer' => owner == 'producer' || producers.contains(owner),
    'consumer' => owner == 'consumer' || consumers.contains(owner),
    'role' => producers.contains(owner) || consumers.contains(owner),
    _ => false,
  };
}
