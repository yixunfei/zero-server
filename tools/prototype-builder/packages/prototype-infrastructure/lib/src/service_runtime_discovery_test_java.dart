/// 保持原质量门禁，只有实际打开选中服务的测试才需要显式外部材料。
String discoveryTestSetup(bool selected,
        [String scope = 'ServiceApplication.SERVICES']) =>
    selected ? '\n        ServiceTestDiscovery.configure(values, $scope);' : '';

String serviceDiscoveryTestSupportJava({
  required bool direct, required bool leased,
}) {
  final keys = [
    'spec.id() + ".discovery.credentialsFile"',
    if (direct) 'spec.id() + ".nacosDirect.credentialsFile"',
    if (leased) 'spec.id() + ".leaseDirectory.credentialsFile"',
  ];
  return _testSupport
      .replaceAll('@DISCOVERY_KEYS@', keys.length == 1
          ? '.map(spec -> ${keys.single})'
          : '.flatMap(spec -> java.util.stream.Stream.of(${keys.join(', ')}))')
      .replaceAll('Nacos assembly tests', leased ? 'Directory assembly tests' : 'Nacos assembly tests');
}

const _testSupport = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;

/** 所选根使用真实发现，缺少部署材料时测试明确失败。 @author zn */
final class ServiceTestDiscovery {
    private ServiceTestDiscovery() { }

    static void configure(final Map<String, String> values, final List<ServiceSpec> selected) throws IOException {
        var keys = selected.stream()@DISCOVERY_KEYS@
                .filter(values::containsKey).toList();
        if (keys.isEmpty()) return;
        String file = System.getProperty("service.test.settingsFile");
        if (file == null || file.isBlank()) throw new IllegalArgumentException(
                "Nacos assembly tests require -Dservice.test.settingsFile=<protected settings file>; see README");
        var external = ServiceSettings.load(Path.of(file));
        for (String key : keys) values.put(key, external.text(key));
    }
}
''';
