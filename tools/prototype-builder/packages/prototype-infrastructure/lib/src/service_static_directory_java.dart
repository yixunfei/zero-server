import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

String serviceStaticDirectoryJava(Iterable<ServiceCallLink> calls,
    List<StatelessReplicaAssembly> replicas) {
  final bySource = <String, List<ServiceCallLink>>{};
  for (final call in calls) {
    bySource.putIfAbsent(call.source, () => []).add(call);
  }
  final entries = [
    for (final source in bySource.entries)
      'Map.entry(${jsonEncode(source.key)}, new Declaration('
          '${jsonEncode(source.value.first.staticDirectoryKey!)}, Map.ofEntries('
          '${source.value.map((call) => 'Map.entry(${jsonEncode(call.id)}, ${jsonEncode(call.target)})').join(', ')})))',
  ].join(',\n            ');
  final groups = [
    for (final replica in replicas)
      'Map.entry(${jsonEncode(replica.service)}, new Group('
          '${jsonEncode(replica.memberKey)}, '
          'List.of(${replica.group.members.map(jsonEncode).join(', ')})))',
  ].join(',\n            ');
  return _directory
      .replaceAll('@DECLARATIONS@', entries)
      .replaceAll('@LIST_IMPORT@', replicas.isEmpty ? '' : 'import java.util.List;\n')
      .replaceAll('@GROUPS@', replicas.isEmpty ? '' : _groups.replaceAll('@VALUES@', groups))
      .replaceAll('@ENDPOINT@', replicas.isEmpty ? 'Integer' : 'List<Endpoint>')
      .replaceAll('@MAP_DIRECTORY@', replicas.isEmpty ? _singleDirectory : _groupDirectory)
      .replaceAll('@MEMBER@', replicas.isEmpty ? '' : _member)
      .replaceAll('@NULL_CHECK@', replicas.isEmpty ? '' : 'endpoint == null || ');
}

const _directory = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashSet;
import java.util.LinkedHashMap;
@LIST_IMPORT@import java.util.Map;

/** 调用进程的静态端点快照。地址声明本身不包含可用性或状态归属。 @author zn */
final class ServiceStaticDirectory {
    private record Declaration(String fileKey, Map<String, String> links) { }
    private static final Map<String, Declaration> DECLARATIONS = Map.ofEntries(
            @DECLARATIONS@);@GROUPS@

    private ServiceStaticDirectory() { }

    static Map<String, @ENDPOINT@> load(final String service, final ServiceSettings settings) throws IOException {
        var declaration = DECLARATIONS.get(service);
        if (declaration == null) return Map.of();
        try {
            var path = Path.of(settings.text(declaration.fileKey()));
            if (!path.isAbsolute() || !Files.isRegularFile(path)) throw new IllegalArgumentException();
            String text;
            try (var input = Files.newInputStream(path)) {
                byte[] bytes = ServiceSettings.readExternalInput(input, 65536, "static directory exceeds byte budget");
                text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
            }
            var properties = new ServiceSettings.UniqueProperties();
            try (var reader = new StringReader(text)) { properties.load(reader); }
@MAP_DIRECTORY@
        } catch (IOException | IllegalArgumentException failure) {
            throw new IOException("invalid static directory for " + service);
        }
    }@MEMBER@

    private static int port(final String endpoint) {
        if (@NULL_CHECK@!endpoint.matches("127\\.0\\.0\\.1:[1-9][0-9]{0,4}")) throw new IllegalArgumentException();
        int value = Integer.parseInt(endpoint.substring("127.0.0.1:".length()));
        if (value > 65535) throw new IllegalArgumentException();
        return value;
    }

}
''';

const _singleDirectory = r'''            if (!properties.keySet().equals(new HashSet<>(declaration.links().values()))) {
                throw new IllegalArgumentException();
            }
            var ports = new LinkedHashMap<String, Integer>();
            declaration.links().forEach((link, target) -> ports.put(link, port(properties.getProperty(target))));
            return Map.copyOf(ports);''';

const _groups = r'''
    record Endpoint(int port, String member) { }
    private record Group(String memberKey, List<String> members) { }
    private static final Map<String, Group> GROUPS = Map.ofEntries(
            @VALUES@);''';

const _groupDirectory = r'''            var expected = new HashSet<String>();
            var endpoints = new LinkedHashMap<String, List<Endpoint>>();
            declaration.links().forEach((link, target) -> {
                var group = GROUPS.get(target);
                if (group == null) {
                    expected.add(target);
                    endpoints.put(link, List.of(new Endpoint(port(properties.getProperty(target)), "")));
                } else {
                    var members = group.members().stream().map(member -> {
                        String key = target + "@" + member;
                        expected.add(key);
                        return new Endpoint(port(properties.getProperty(key)), member);
                    }).toList();
                    if (members.stream().map(Endpoint::port).distinct().count() != members.size()) {
                        throw new IllegalArgumentException();
                    }
                    endpoints.put(link, members);
                }
            });
            if (!properties.keySet().equals(expected)) throw new IllegalArgumentException();
            return Map.copyOf(endpoints);''';

const _member = r'''

    static String member(final String service, final ServiceSettings settings) throws IOException {
        var group = GROUPS.get(service);
        if (group == null) return "";
        String member = settings.text(group.memberKey());
        if (!group.members().contains(member)) throw new IOException("invalid replica member for " + service);
        return member;
    }''';
