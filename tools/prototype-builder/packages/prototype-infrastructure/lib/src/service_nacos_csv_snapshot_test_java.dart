import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceNacosCsvSnapshotTestJava(CsvConfigModulePlan module) => _test
    .replaceFirst('@OWNER@', jsonEncode(module.spec.ownerRef))
    .replaceFirst('@ID@', jsonEncode(module.spec.id));

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.prototype.config.GameConfig;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** Validates the selected Nacos startup and refresh boundaries. @author zn */
class ServiceNacosCsvSnapshotTest {
    private static final String OWNER = @OWNER@;
    private static final String ID = @ID@;

    private static List<ServiceSpec> selected() {
        return ServiceApplication.SERVICES.stream().filter(service -> OWNER.equals(service.id())).toList();
    }

    @Test void rejectsUnreadableMaterialAndInvalidResponses() throws Exception {
        var empty = ServiceSettings.load(null);
        assertThrows(IllegalArgumentException.class, () -> ServiceCsvConfigRuntime.prepare(selected(), empty));
        for (String body : List.of("{}", "{\"code\":{}}", "{\"code\":\"0\"}", "{\"code\":20004}",
                "{\"code\":0}", "{\"code\":0,\"data\":null}",
                "{\"code\":0,\"data\":{\"content\":\"{}\"}}")) {
            assertThrows(IllegalArgumentException.class, () -> ServiceNacosCsvSnapshotSource.snapshot(body));
        }
    }

    @Test void rejectsSchemaOrTableMismatchBeforeStagingAnyData() {
        for (String content : List.of("{\"schemaHash\":\"another\",\"tables\":{}}",
                "{\"schemaHash\":\"" + GameConfig.schemaHash() + "\",\"tables\":[]}",
                "{\"schemaHash\":\"" + GameConfig.schemaHash() + "\",\"tables\":{\"extra.csv\":\"\"}}")) {
            var body = new JsonObject();
            body.addProperty("code", 0);
            var data = new JsonObject();
            data.addProperty("content", content);
            body.add("data", data);
            assertThrows(IllegalArgumentException.class, () -> ServiceNacosCsvSnapshotSource.snapshot(body.toString()));
        }
    }

    @Test void preparesAndReleasesTheSelectedSource() throws Exception {
        var active = selected();
        var settings = ServiceTestSelectedMaterials.settings(ServiceSettings.load(null), active);
        var prepared = ServiceCsvConfigRuntime.prepare(active, settings);
        assertNotNull(prepared.sources().get(ID));
        var runtime = new ServiceCsvReloadRuntime();
        ServiceCsvReload borrow;
        try (runtime) {
            runtime.attach(prepared.sources());
            runtime.start();
            borrow = runtime.forService(OWNER).get(ID);
            assertNotNull(borrow.current());
            assertEquals(1, borrow.current().revision());
            assertEquals(ServiceCsvReload.Status.UNCHANGED, borrow.refresh(1).toCompletableFuture()
                    .get(5, TimeUnit.SECONDS).status());
        }
        assertEquals(ServiceCsvReload.Status.CLOSED, borrow.refresh(1).toCompletableFuture()
                .get(5, TimeUnit.SECONDS).status());
    }
}
''';
