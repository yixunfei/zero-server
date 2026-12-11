import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';

String serviceLocalLogAssemblyTestJava(List<LocalLogModulePlan> modules,
        {bool kafkaExport = false}) => _test
    .replaceFirst('@CAPACITY@', LocalLogModule.capacityPath)
    .replaceFirst('@EMPTY_EXPORT@', kafkaExport ? ', new ServiceKafkaLogExportRuntime()' : '')
    .replaceFirst(
        '@OWNERS@',
        modules
            .map((module) =>
                'Map.entry(${jsonEncode(module.spec.id)}, ${jsonEncode(module.spec.ownerRef)})')
            .join(',\n        '));

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.log.LogLevel;
import group.zn.zero.log.LogOperation;
import group.zn.zero.log.LogResult;
import group.zn.zero.log.LogSource;
import group.zn.zero.log.LogType;
import group.zn.zero.log.ZeroLogRecord;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Verifies the selected owner, bounded history and enforced log safety pipeline. @author zn */
class ServiceLocalLogAssemblyTest {
    private static final Map<String, String> OWNERS = Map.ofEntries(
        @OWNERS@);

    @Test void safeLocalHistoryIsScopedAndBounded() throws Exception {
        var defaults = ServiceSettings.load(null);
        assertTrue(ServiceLocalLogRuntime.prepare(List.of(), defaults@EMPTY_EXPORT@).isEmpty());
        var values = new LinkedHashMap<>(defaults.snapshot());
        OWNERS.keySet().forEach(module -> values.put(module + ".@CAPACITY@", "1"));
        var histories = new LinkedHashMap<String, ServiceLocalLog>();
        var scopes = new LinkedHashMap<String, ServiceResources>();
        try (var app = ServiceApplication.forLocal(ServiceSettings.checked(values), role -> resources -> {
            scopes.put(role, resources);
            assertThrows(IllegalArgumentException.class, () -> resources.logs(null));
            OWNERS.forEach((module, owner) -> {
                if (role.equals(owner)) histories.put(module, resources.logs(module));
                else assertThrows(IllegalArgumentException.class, () -> resources.logs(module));
            });
            return (subject, request) -> new JsonObject();
        })) {
            assertEquals(OWNERS.keySet(), histories.keySet());
            histories.forEach((module, history) -> {
                assertTrue(history.records().isEmpty());
                String owner = OWNERS.get(module);
                assertThrows(ZeroException.class, () -> history.append(record("wrong-owner", module, "invalid", Map.of())));
                assertThrows(ZeroException.class, () -> history.append(record(owner, module, "invalid", Map.of("password", "synthetic-secret"))));
                assertTrue(history.records().isEmpty());
                history.append(record(owner, module, "older", Map.of()));
                history.append(record(owner, module, module, Map.of("operator", "synthetic-operator")));
                assertEquals(1L, history.droppedRecords());
                assertEquals(1, history.records().size());
                assertEquals(module, history.records().getFirst().message());
                assertEquals("[REDACTED]", history.records().getFirst().fields().get("operator"));
            });
        }
        OWNERS.forEach((module, owner) ->
                assertThrows(IllegalStateException.class, () -> scopes.get(owner).logs(module)));
    }

    private static ZeroLogRecord record(final String owner, final String module, final String message, final Map<String, String> fields) {
        return ZeroLogRecord.create(Instant.EPOCH, LogLevel.INFO, LogType.RUNTIME,
                new LogSource(owner, "synthetic-instance", module), new LogOperation("probe", LogResult.SUCCESS, null),
                "trace-probe", message, fields);
    }
}
''';
