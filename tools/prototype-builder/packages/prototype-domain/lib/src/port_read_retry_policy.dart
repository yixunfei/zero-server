/// Retry budget owned by the sender of one stateless typed read relationship.
class PortReadRetryPolicy {
  final int maxAttempts;
  final int attemptTimeoutMillis;
  final int initialBackoffMillis;
  final int maxBackoffMillis;
  final int jitterPercent;

  const PortReadRetryPolicy._(
    this.maxAttempts,
    this.attemptTimeoutMillis,
    this.initialBackoffMillis,
    this.maxBackoffMillis,
    this.jitterPercent,
  );

  factory PortReadRetryPolicy.fromJson(Object? value) {
    if (value case {
      'maxAttempts': final int attempts,
      'attemptTimeoutMillis': final int timeout,
      'initialBackoffMillis': final int initial,
      'maxBackoffMillis': final int maximum,
      'jitterPercent': final int jitter,
    } when value.length == 5 &&
        attempts >= 2 && attempts <= 8 &&
        timeout >= 1 && timeout <= 300000 &&
        initial >= 1 && maximum >= initial && maximum <= 60000 &&
        jitter >= 0 && jitter <= 100) {
      return PortReadRetryPolicy._(attempts, timeout, initial, maximum, jitter);
    }
    throw const FormatException(
        '只读重试需要 2–8 次总尝试、有效单次期限、初始和最大退避及 0–100% 抖动。');
  }

  void validateDeadline(int deadlineMillis) {
    if (attemptTimeoutMillis > deadlineMillis ||
        initialBackoffMillis >= deadlineMillis) {
      throw const FormatException('单次期限不得超过关系期限，初始退避须短于关系期限。');
    }
  }

  Map<String, int> toJson() => {
        'maxAttempts': maxAttempts,
        'attemptTimeoutMillis': attemptTimeoutMillis,
        'initialBackoffMillis': initialBackoffMillis,
        'maxBackoffMillis': maxBackoffMillis,
        'jitterPercent': jitterPercent,
      };
}
