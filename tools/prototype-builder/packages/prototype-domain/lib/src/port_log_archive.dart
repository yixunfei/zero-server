/// HTTPS endpoints and directory selected for a collector's WebHDFS archive.
final class PortLogArchiveBinding {
  static const field = 'logArchiveBinding';
  static const kind = 'webHdfsLog';
  static final _authority = RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.-]{0,252}:[1-9][0-9]{0,4}$');
  static final _directory = RegExp(r'^(/[A-Za-z0-9][A-Za-z0-9_-]{0,62}){1,8}$');

  final String nameNode;
  final List<String> dataNodes;
  final String directory;
  final int writeTimeoutMillis;

  PortLogArchiveBinding({required this.nameNode, required Iterable<String> dataNodes,
    required this.directory, required this.writeTimeoutMillis})
      : dataNodes = List.unmodifiable(dataNodes) {
    if (!nameNode.startsWith('https://') || !_validAuthority(nameNode.substring(8)) ||
        this.dataNodes.isEmpty || this.dataNodes.length > 16 ||
        !this.dataNodes.every(_validAuthority) ||
        this.dataNodes.map((value) => value.toLowerCase()).toSet().length != this.dataNodes.length) {
      throw const FormatException('Hadoop 归档需要 HTTPS NameNode 及 1–16 个不同的 DataNode 地址，均需指定端口。');
    }
    if (_directory.stringMatch(directory) != directory) {
      throw const FormatException('请选择已预建的 HDFS 专用归档目录。');
    }
    if (writeTimeoutMillis < 100 || writeTimeoutMillis > 30000) {
      throw const FormatException('归档确认期限需要 100–30000 毫秒。');
    }
  }

  static bool _validAuthority(String value) =>
      _authority.stringMatch(value) == value &&
      Uri.tryParse('https://$value')?.host.isNotEmpty == true &&
      int.parse(value.substring(value.lastIndexOf(':') + 1)) <= 65535;

  String get label => 'Hadoop 日志归档';

  factory PortLogArchiveBinding.fromJson(Object? input) {
    if (input case {'kind': kind, 'nameNode': final String nameNode,
        'dataNodes': final List dataNodes, 'directory': final String directory,
        'writeTimeoutMillis': final int timeout}
        when input.length == 5 && dataNodes.every((value) => value is String)) {
      return PortLogArchiveBinding(nameNode: nameNode, dataNodes: dataNodes.cast<String>(),
        directory: directory, writeTimeoutMillis: timeout);
    }
    throw const FormatException('归档需要 NameNode、DataNode 地址清单、归档目录和确认期限。');
  }

  Map<String, Object> toJson() => {
    'kind': kind, 'nameNode': nameNode, 'dataNodes': dataNodes,
    'directory': directory, 'writeTimeoutMillis': writeTimeoutMillis,
  };
}
