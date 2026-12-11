/// Optional limits owned by one sending process and request relationship.
class PortRequestGovernance {
  final int? maxInFlight;
  final ({int perSecond, int burst})? rate;
  final ({int failureThreshold, int openMillis})? circuit;

  const PortRequestGovernance._(this.maxInFlight, this.rate, this.circuit);

  factory PortRequestGovernance.fromJson(Object? value) {
    if (value is! Map ||
        value.isEmpty ||
        !value.keys.every({'maxInFlight', 'rate', 'circuit'}.contains)) {
      throw const FormatException('调用治理需要至少一个有效的关系策略。');
    }
    final maxInFlight = value.containsKey('maxInFlight')
        ? _integer(value['maxInFlight'], 1, 64, '关系在途上限')
        : null;
    final rate = value.containsKey('rate') ? _rate(value['rate']) : null;
    final circuit =
        value.containsKey('circuit') ? _circuit(value['circuit']) : null;
    return PortRequestGovernance._(maxInFlight, rate, circuit);
  }

  static ({int perSecond, int burst}) _rate(Object? value) {
    if (value is! Map || value.length != 2) {
      throw const FormatException('限流需要每秒速率和突发容量。');
    }
    return (
      perSecond: _integer(value['perSecond'], 1, 1000, '每秒速率'),
      burst: _integer(value['burst'], 1, 1000, '突发容量'),
    );
  }

  static ({int failureThreshold, int openMillis}) _circuit(Object? value) {
    if (value is! Map || value.length != 2) {
      throw const FormatException('熔断需要故障阈值和开放时间。');
    }
    return (
      failureThreshold: _integer(value['failureThreshold'], 1, 16, '故障阈值'),
      openMillis: _integer(value['openMillis'], 100, 60000, '熔断开放时间'),
    );
  }

  static int _integer(Object? value, int minimum, int maximum, String label) {
    if (value is int && value >= minimum && value <= maximum) return value;
    throw FormatException('$label需要 $minimum–$maximum 的整数。');
  }

  Map<String, Object> toJson() => {
        if (maxInFlight case final count?) 'maxInFlight': count,
        if (rate case final rate?)
          'rate': {'perSecond': rate.perSecond, 'burst': rate.burst},
        if (circuit case final circuit?)
          'circuit': {
            'failureThreshold': circuit.failureThreshold,
            'openMillis': circuit.openMillis,
          },
      };
}
