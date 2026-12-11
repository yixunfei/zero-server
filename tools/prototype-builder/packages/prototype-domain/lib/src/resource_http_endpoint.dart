final _origin = RegExp(
  r'^(https?)://([A-Za-z0-9][A-Za-z0-9.-]{0,252}):([0-9]{1,5})$',
);

bool isResourceHttpEndpoint(String value) {
  final match = _origin.firstMatch(value);
  if (match == null || match.end != value.length) return false;
  final port = int.parse(match.group(3)!);
  return port >= 1 && port <= 65535 &&
      (match.group(1) == 'https' || match.group(2) == '127.0.0.1');
}
