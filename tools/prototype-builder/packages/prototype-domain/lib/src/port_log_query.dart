/// Authorization and budgets for an authenticated collector read relation.
final class PortLogQueryBinding {
  static const field = 'logQueryBinding';
  static const kind = 'clickHouseLogQuery';
  static final _subject = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$');

  final List<String> subjects;
  final int maxPageSize;
  final int deadlineMillis;
  final int maxInFlight;

  PortLogQueryBinding({required Iterable<String> subjects,
    required this.maxPageSize, required this.deadlineMillis, required this.maxInFlight})
      : subjects = List.unmodifiable(subjects) {
    if (this.subjects.isEmpty || this.subjects.length > 32 ||
        this.subjects.toSet().length != this.subjects.length ||
        this.subjects.any((value) => _subject.stringMatch(value) != value)) {
      throw const FormatException('日志查询需要 1–32 个不同的有效认证主体。');
    }
    if (maxPageSize < 1 || maxPageSize > 64 || deadlineMillis < 100 ||
        deadlineMillis > 10000 || maxInFlight < 1 || maxInFlight > 16) {
      throw const FormatException('日志查询每页 1–64 条，期限 100–10000 毫秒，同时执行 1–16 次。');
    }
  }

  String get label => 'ClickHouse 日志读取';

  factory PortLogQueryBinding.fromJson(Object? input) {
    if (input case {'kind': kind, 'subjects': final List subjects,
        'maxPageSize': final int maxPageSize, 'deadlineMillis': final int deadlineMillis,
        'maxInFlight': final int maxInFlight}
        when input.length == 5 && subjects.every((value) => value is String)) {
      return PortLogQueryBinding(subjects: subjects.cast<String>(), maxPageSize: maxPageSize,
          deadlineMillis: deadlineMillis, maxInFlight: maxInFlight);
    }
    throw const FormatException('日志查询需要认证主体、最大页长、查询期限和并发上限。');
  }

  Map<String, Object> toJson() => {
    'kind': kind, 'subjects': subjects, 'maxPageSize': maxPageSize,
    'deadlineMillis': deadlineMillis, 'maxInFlight': maxInFlight,
  };
}
