import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'config_csv_templates.dart' show configSampleCsv;

String serviceCsvConfigAssemblyTestJava(
        ConfigCsvSchema schema, List<CsvConfigModulePlan> modules, {bool reload = false}) =>
    _test
        .replaceFirst('@PREPARED@', reload ? '.snapshots()' : '')
        .replaceFirst(
            '@OWNERS@',
            modules
                .map((module) =>
                    'Map.entry(${jsonEncode(module.spec.id)}, ${jsonEncode(module.spec.ownerRef)})')
                .join(',\n        '))
        .replaceFirst('@TABLES@', _tableFixtures(schema));

String serviceCsvReloadStartupTestJava(
        ConfigCsvSchema schema, List<CsvConfigModulePlan> modules) =>
    _reloadStartupTest
        .replaceFirst(
            '@MODULES@',
            modules
                .map((module) =>
                    'new Module(${jsonEncode(module.spec.id)}, ${jsonEncode(module.spec.ownerRef)})')
                .join(',\n        '))
        .replaceFirst('@TABLES@', _tableFixtures(schema));

String _tableFixtures(ConfigCsvSchema schema) => schema.tables
    .map((table) =>
        'new TableFixture(${jsonEncode(table.file)}, '
        '${jsonEncode(table.fields.map((field) => field.name).join(','))}, '
        '${jsonEncode(configSampleCsv(table))})')
    .join(',\n        ');

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.prototype.config.GameConfig;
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

/** Validates actual typed startup data and rejects a failed package before business. @author zn */
class ServiceCsvConfigAssemblyTest {
    private static final Map<String, String> OWNERS = Map.ofEntries(
        @OWNERS@);
    private static final List<TableFixture> TABLES = List.of(
        @TABLES@);
    private record TableFixture(String file, String header, String sample) { }
    @TempDir Path root;

    @Test void independentModulesBorrowOnlyTheirTypedSnapshots() throws Exception {
        var selected = OWNERS.keySet().stream().sorted().findFirst().orElseThrow();
        var values = fixtures(selected);
        var snapshots = new LinkedHashMap<String, GameConfig>();
        try (var app = ServiceApplication.forLocal(ServiceSettings.checked(values), role -> resources -> {
            assertThrows(IllegalArgumentException.class, () -> resources.csvConfiguration(null));
            OWNERS.forEach((module, owner) -> {
                if (role.equals(owner)) snapshots.put(module, resources.csvConfiguration(module));
                else assertThrows(IllegalArgumentException.class, () -> resources.csvConfiguration(module));
            });
            return (subject, request) -> new JsonObject();
        })) {
            assertEquals(OWNERS.keySet(), snapshots.keySet());
            for (var entry : snapshots.entrySet()) {
                int expectedRows = selected.equals(entry.getKey()) ? 1 : 0;
                var tables = entry.getValue().tables();
                assertEquals(TABLES.size(), tables.size());
                for (var table : tables) {
                    assertEquals(expectedRows, table.rowCount());
                    assertThrows(UnsupportedOperationException.class, () -> table.values().clear());
                }
            }
            Path selectedRoot = Path.of(values.get(selected + ".config.csvDirectory"));
            var first = TABLES.getFirst();
            Files.writeString(selectedRoot.resolve(first.file()), first.header() + "\n");
            assertEquals(1, snapshots.get(selected).tables().getFirst().rowCount());
        }
    }

    @Test void rejectsRelativeMissingAndOverBudgetMaterialBeforeFactories() throws Exception {
        assertTrue(ServiceCsvConfigRuntime.prepare(List.of(), ServiceSettings.load(null))@PREPARED@.isEmpty());
        var module = OWNERS.keySet().stream().sorted().findFirst().orElseThrow();
        var values = fixtures(module);
        var key = module + ".config.csvDirectory";
        var prefix = module + ".runtime.configuration.csv.";
        String original = values.get(key);
        values.put(key, "relative-directory");
        reject(values, module);
        values.put(key, root.resolve("missing").toString());
        reject(values, module);
        values.put(key, original);
        values.put(prefix + "maxFileBytes", "1");
        reject(values, module);
    }

    private LinkedHashMap<String, String> fixtures(final String selected) throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        for (var module : OWNERS.keySet()) {
            Path directory = Files.createTempDirectory(root, "csv-startup-");
            for (var table : TABLES) {
                Files.writeString(directory.resolve(table.file()),
                        selected.equals(module) ? table.sample() : table.header() + "\n");
            }
            values.put(module + ".config.csvDirectory", directory.toString());
            values.put(module + ".runtime.configuration.csv.maxFileBytes", "4194304");
            values.put(module + ".runtime.configuration.csv.maxRows", "10000");
            values.put(module + ".runtime.configuration.csv.maxCellBytes", "4096");
        }
        return values;
    }

    private static void reject(final Map<String, String> values, final String module) {
        var factories = new AtomicInteger();
        var failure = assertThrows(IllegalArgumentException.class, () -> ServiceApplication.forLocal(
                ServiceSettings.checked(values), role -> resources -> {
                    factories.incrementAndGet();
                    return (subject, request) -> new JsonObject();
                }));
        assertEquals("invalid CSV startup configuration for " + module, failure.getMessage());
        assertEquals(0, factories.get());
    }
}
''';

const _reloadStartupTest = r'''package group.zn.zero.prototype;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Properties;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import java.util.stream.Collectors;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Checks file-backed CSV reload preparation for online service owners. @author zn */
class ServiceCsvReloadStartupTest {
    private static final List<Module> MODULES = List.of(
        @MODULES@);
    private static final List<TableFixture> TABLES = List.of(
        @TABLES@);
    private record Module(String id, String owner) {
        String directoryKey() { return id + ".config.csvDirectory"; }
    }
    private record TableFixture(String file, String header, String sample) { }
    @TempDir Path root;

    @Test void preparesOnlySelectedOwnerWithIndependentSnapshots() throws Exception {
        assertTrue(ServiceCsvConfigRuntime.prepare(List.of(), ServiceSettings.load(null)).sources().isEmpty());
        for (String owner : MODULES.stream().map(Module::owner).distinct().toList()) {
            var selected = MODULES.stream().filter(module -> module.owner().equals(owner)).toList();
            var example = selected.getFirst();
            var overrides = new Properties();
            overrides.putAll(fixtures(selected, example));
            Path file = root.resolve("CSV startup.properties");
            try (var writer = Files.newBufferedWriter(file)) {
                writer.write("\uFEFF");
                overrides.store(writer, null);
            }
            var prepared = prepare(owner, ServiceSettings.load(file));
            var moduleIds = selected.stream().map(Module::id).collect(Collectors.toSet());
            assertEquals(Set.of(owner), prepared.snapshots().keySet());
            assertEquals(moduleIds, prepared.snapshots().get(owner).keySet());
            assertEquals(moduleIds, prepared.sources().keySet());
            var runtime = new ServiceCsvReloadRuntime();
            ServiceCsvReload handle;
            try (runtime) {
                runtime.attach(prepared.sources());
                assertEquals(moduleIds, runtime.forService(owner).keySet());
                for (var module : selected) {
                    var source = prepared.sources().get(module.id());
                    assertEquals(owner, source.owner());
                    assertSame(prepared.snapshots().get(owner).get(module.id()), source.initial());
                    int rows = example.equals(module) ? 1 : 0;
                    assertTrue(source.initial().tables().stream().allMatch(table -> table.rowCount() == rows));
                }
                handle = runtime.forService(owner).get(example.id());
                assertEquals(ServiceCsvReload.Status.UNAVAILABLE, status(handle));
                runtime.start();
                assertEquals(ServiceCsvReload.Status.UNCHANGED, status(handle));
            }
            runtime.start();
            assertEquals(ServiceCsvReload.Status.CLOSED, status(handle));
        }
    }

    @Test void rejectsInvalidSelectedPackageAndCanPrepareAgain() throws Exception {
        var example = MODULES.getFirst();
        var selected = MODULES.stream().filter(module -> module.owner().equals(example.owner())).toList();
        var settings = fixtures(selected, example);
        var directory = Path.of(settings.get(example.directoryKey()));
        settings.put(example.directoryKey(), "relative-csv");
        rejects(example, settings);
        settings.put(example.directoryKey(), root.resolve("missing").toString());
        rejects(example, settings);
        settings.put(example.directoryKey(), directory.toString());
        var table = TABLES.getLast();
        Files.writeString(directory.resolve(table.file()), "wrong,header\n");
        rejects(example, settings);
        Files.writeString(directory.resolve(table.file()), table.sample());
        String budgetKey = example.id() + ".runtime.configuration.csv.maxFileBytes";
        String budget = settings.put(budgetKey, "1");
        rejects(example, settings);
        settings.put(budgetKey, budget);
        assertTrue(prepare(example.owner(), withDefaults(settings)).sources().containsKey(example.id()));
    }

    @Test void rejectsMalformedOrOversizedStartupOverrides() throws Exception {
        var file = root.resolve("CSV startup.properties");
        Files.write(file, new byte[]{(byte) 0xc3, 0x28});
        assertEquals("startup override configuration must be UTF-8",
                assertThrows(IllegalArgumentException.class, () -> ServiceSettings.load(file)).getMessage());
        Files.writeString(file, "#".repeat(65537));
        assertEquals("configuration too large",
                assertThrows(IllegalArgumentException.class, () -> ServiceSettings.load(file)).getMessage());
        try (var input = new ByteArrayInputStream(new byte[65537])) {
            assertEquals("configuration too large", assertThrows(IllegalArgumentException.class,
                    () -> ServiceSettings.readExternalInput(input, 65536, "configuration too large")).getMessage());
        }
    }

    @Test void rejectsAmbiguousOrOverBudgetOnlineCredentials() throws Exception {
        Path file = root.resolve("subjects.txt");
        String first = "first\t" + "a".repeat(64);
        String second = "second\t" + "b".repeat(64);
        Files.writeString(file, first + "\n" + second);
        assertEquals(Set.of("first", "second"), ServiceCredentials.load(file.toString(), 2).subjects());
        assertEquals("invalid external credentials",
                assertThrows(IllegalArgumentException.class, () -> ServiceCredentials.load(file.toString(), 1)).getMessage());
        for (String contents : List.of("first", "bad/subject\t" + "a".repeat(64), "first\tbad",
                first + "\nfirst\t" + "b".repeat(64), first + "\nsecond\t" + "a".repeat(64))) {
            Files.writeString(file, contents);
            assertEquals("invalid external credentials",
                    assertThrows(IllegalArgumentException.class, () -> ServiceCredentials.load(file.toString(), 2)).getMessage());
        }
        Files.writeString(file, "");
        assertEquals("empty credentials",
                assertThrows(IllegalArgumentException.class, () -> ServiceCredentials.load(file.toString(), 2)).getMessage());
        Files.writeString(file, "#".repeat(401));
        assertEquals("credential budget exceeded",
                assertThrows(IllegalArgumentException.class, () -> ServiceCredentials.load(file.toString(), 2)).getMessage());
    }

    private LinkedHashMap<String, String> fixtures(final List<Module> selected, final Module example) throws Exception {
        var settings = new LinkedHashMap<String, String>();
        for (var module : selected) {
            Path directory = Files.createTempDirectory(root, "启动 CSV ");
            for (var table : TABLES) {
                Files.writeString(directory.resolve(table.file()), example.equals(module) ? table.sample() : table.header() + "\n");
            }
            settings.put(module.directoryKey(), directory.toString());
            String prefix = module.id() + ".runtime.configuration.csv.";
            settings.put(prefix + "maxFileBytes", "4194304");
            settings.put(prefix + "maxRows", "10000");
            settings.put(prefix + "maxCellBytes", "4096");
        }
        return settings;
    }

    private static ServiceCsvConfigRuntime.Prepared prepare(final String owner, final ServiceSettings settings) {
        return ServiceCsvConfigRuntime.prepare(List.of(new ServiceSpec(owner, true, false, false)), settings);
    }

    private static ServiceCsvReload.Status status(final ServiceCsvReload handle) throws Exception {
        return handle.refresh(1).toCompletableFuture().get(4, TimeUnit.SECONDS).status();
    }

    private static ServiceSettings withDefaults(final LinkedHashMap<String, String> settings) throws IOException {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        values.putAll(settings);
        return ServiceSettings.checked(values);
    }

    private static void rejects(final Module module, final LinkedHashMap<String, String> settings) throws IOException {
        var configured = withDefaults(settings);
        var failure = assertThrows(IllegalArgumentException.class, () -> prepare(module.owner(), configured));
        assertEquals("invalid CSV startup configuration for " + module.id(), failure.getMessage());
    }
}
''';
