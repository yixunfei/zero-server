import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceStartupConfigAssemblyTestJava(List<StartupConfigModulePlan> modules) =>
    _test.replaceFirst('@OWNERS@', modules.map((module) =>
        'Map.entry(${jsonEncode(module.spec.id)}, ${jsonEncode(module.spec.ownerRef)})')
        .join(',\n        '));

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.config.ConfigOrigin;
import group.zn.zero.core.config.ZeroConfig;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Reads actual UTF-8 fixture files and checks the service ownership and frozen snapshot. @author zn */
class ServiceStartupConfigAssemblyTest {
    private static final Map<String, String> OWNERS = Map.ofEntries(
        @OWNERS@);
    @TempDir Path directory;

    @Test void selectedOwnersBorrowIndependentImmutableSnapshots() throws Exception {
        var values = fixtures();
        var borrowed = new LinkedHashMap<String, ZeroConfig>();
        try (var app = ServiceApplication.forLocal(ServiceSettings.checked(values), id -> resources -> {
            assertThrows(IllegalArgumentException.class, () -> resources.configuration("unselected-config"));
            OWNERS.forEach((module, owner) -> {
                if (id.equals(owner)) borrowed.put(module, resources.configuration(module));
                else assertThrows(IllegalArgumentException.class, () -> resources.configuration(module));
            });
            return (subject, request) -> new JsonObject();
        })) {
            for (var entry : borrowed.entrySet()) {
                var module = entry.getKey();
                var snapshot = entry.getValue();
                assertEquals(module + "-雪", snapshot.require("label"));
                assertEquals(ConfigOrigin.FILE, snapshot.origin("label"));
                assertThrows(UnsupportedOperationException.class, () -> snapshot.asMap().put("label", "changed"));
                Files.writeString(Path.of(values.get(module + ".config.propertiesFile")), "label=changed\n");
                assertEquals(module + "-雪", snapshot.require("label"));
            }
            assertEquals(OWNERS.keySet(), borrowed.keySet());
        }
    }

    @Test void startupOverridesReadUnicodeMaterialPathsBeforeFactories() throws Exception {
        Path materials = Files.createDirectory(directory.resolve("部署 材料"));
        var text = new StringBuilder();
        for (var module : OWNERS.keySet()) {
            Path file = materials.resolve(module + " 配置.properties");
            Files.writeString(file, "label=" + module + "-雪\n");
            text.append(module).append(".config.propertiesFile=")
                    .append(file.toString().replace('\\', '/')).append('\n');
        }
        Path overrides = directory.resolve("启动 覆盖.properties");
        for (String prefix : List.of("", "\uFEFF")) {
            Files.writeString(overrides, prefix + text);
            var consumed = new AtomicInteger();
            try (var app = ServiceApplication.forLocal(ServiceSettings.load(overrides), owner -> resources -> {
                OWNERS.forEach((module, selected) -> {
                    if (owner.equals(selected)) {
                        assertEquals(module + "-雪", resources.configuration(module).require("label"));
                        consumed.incrementAndGet();
                    }
                });
                return (subject, request) -> new JsonObject();
            })) {
                assertEquals(OWNERS.size(), consumed.get());
            }
        }
        Files.write(overrides, new byte[] {(byte) 0xc3, (byte) 0x28});
        assertEquals("startup override configuration must be UTF-8",
                assertThrows(IllegalArgumentException.class, () -> ServiceSettings.load(overrides)).getMessage());
    }

    @Test void malformedOversizedDuplicateAndMissingInputsFailBeforeFactories() throws Exception {
        var defaults = ServiceSettings.load(null);
        assertTrue(ServiceStartupConfigRuntime.prepare(List.of(), defaults).isEmpty());
        var values = fixtures();
        var module = OWNERS.keySet().iterator().next();
        var key = module + ".config.propertiesFile";
        var prefix = module + ".runtime.configuration.properties.";
        var file = Path.of(values.get(key));
        values.put(key, "relative.properties");
        reject(values, module);
        values.put(key, file.toString());
        Files.write(file, new byte[] {(byte) 0xc3, (byte) 0x28});
        reject(values, module);
        Files.writeString(file, "label=first\nlabel=duplicate\n");
        reject(values, module);
        Files.writeString(file, "label=first\nextra=second\n");
        values.put(prefix + "maxEntries", "1");
        reject(values, module);
        values.put(prefix + "maxEntries", "8");
        values.put(prefix + "maxFileBytes", "4");
        reject(values, module);
        values.put(key, directory.resolve("absent.properties").toString());
        reject(values, module);
    }

    private LinkedHashMap<String, String> fixtures() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        for (var module : OWNERS.keySet()) {
            Path file = Files.createTempFile(directory, "startup-", ".properties");
            Files.writeString(file, "label=" + module + "-雪\n");
            values.put(module + ".config.propertiesFile", file.toString());
        }
        return values;
    }

    private static void reject(final Map<String, String> values, final String module) {
        var called = new AtomicInteger();
        var failure = assertThrows(IllegalArgumentException.class, () -> ServiceApplication.forLocal(
                ServiceSettings.checked(values), id -> resources -> {
                    called.incrementAndGet(); return (subject, request) -> new JsonObject();
                }));
        assertEquals("invalid startup configuration for " + module, failure.getMessage());
        assertEquals(0, called.get());
    }
}
''';
