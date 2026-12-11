import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceStartupConfigRuntimeJava(List<StartupConfigModulePlan> configs,
        {bool online = false}) =>
    _runtime.replaceFirst('@OWNER_FILTER@', online ? '' : '.filter(spec -> !spec.remote())')
        .replaceFirst('@SPECS@', configs.map((config) =>
        'new Spec(${jsonEncode(config.spec.id)}, ${jsonEncode(config.spec.ownerRef)})')
        .join(',\n        '));

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.core.config.ConfigOrigin;
import group.zn.zero.core.config.SourcedZeroConfig;
import group.zn.zero.core.config.ZeroConfig;
import group.zn.zero.core.config.ZeroConfigLoader;
import java.io.IOException;
import java.io.StringReader;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** Reads immutable selected startup snapshots before any service factory. @author zn */
final class ServiceStartupConfigRuntime {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);

    private record Spec(String id, String owner) { }

    private ServiceStartupConfigRuntime() { }

    static Map<String, Map<String, ZeroConfig>> prepare(final List<ServiceSpec> selected, final ServiceSettings settings) {
        var local = selected.stream()@OWNER_FILTER@.map(ServiceSpec::id)
                .collect(java.util.stream.Collectors.toUnmodifiableSet());
        var snapshots = new LinkedHashMap<String, Map<String, ZeroConfig>>();
        for (var spec : SPECS) {
            if (!local.contains(spec.owner())) continue;
            String prefix = spec.id() + ".runtime.configuration.properties.";
            var snapshot = load(spec.id(), settings.text(spec.id() + ".config.propertiesFile"),
                    settings.number(prefix + "maxFileBytes"), settings.number(prefix + "maxEntries"));
            snapshots.computeIfAbsent(spec.owner(), ignored -> new LinkedHashMap<>()).put(spec.id(), snapshot);
        }
        snapshots.replaceAll((owner, values) -> Map.copyOf(values));
        return Map.copyOf(snapshots);
    }

    private static ZeroConfig load(final String id, final String material, final int maxBytes, final int maxEntries) {
        try {
            var path = Path.of(material);
            if (!path.isAbsolute() || !Files.isRegularFile(path)) throw new IllegalArgumentException();
            String content;
            try (var input = Files.newInputStream(path)) {
                byte[] bytes = ServiceSettings.readExternalInput(input, maxBytes, "startup configuration exceeds byte budget");
                content = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
            }
            var properties = new ServiceSettings.UniqueProperties();
            try (var reader = new StringReader(content)) { properties.load(reader); }
            if (properties.size() > maxEntries) throw new IllegalArgumentException();
            var values = ZeroConfigLoader.fromProperties(properties).asMap();
            var origins = new LinkedHashMap<String, ConfigOrigin>();
            values.keySet().forEach(key -> origins.put(key, ConfigOrigin.FILE));
            return new SourcedZeroConfig(values, origins);
        } catch (IOException | IllegalArgumentException failure) {
            throw new IllegalArgumentException("invalid startup configuration for " + id);
        }
    }
}
''';
