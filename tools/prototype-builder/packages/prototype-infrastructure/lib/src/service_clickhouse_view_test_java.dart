import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceClickHouseViewTestJava(List<ClickHouseViewModulePlan> views) => _test
    .replaceFirst('@OWNER@', jsonEncode(views.first.spec.ownerRef))
    .replaceFirst('@ID@', jsonEncode(views.first.spec.id))
    .replaceFirst('@MATERIAL@', jsonEncode(views.first.materialKey))
    .replaceFirst('@COLUMNS@', views.first.view.columns.map(jsonEncode).join(', '));

const _test = r'''package group.zn.zero.prototype;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** The selected external view uses deployment material and a bounded key lookup. @author zn */
class ServiceClickHouseViewTest {
    private static final String OWNER = @OWNER@;
    private static final String ID = @ID@;
    @TempDir Path temporary;

    private static List<ServiceSpec> selected() {
        return ServiceApplication.SERVICES.stream().filter(service -> OWNER.equals(service.id())).toList();
    }

    @Test void loadsOnlySelectedMaterialsAndRejectsMalformedCredentials() throws Exception {
        var empty = ServiceSettings.load(null);
        assertTrue(ServiceClickHouseView.prepare(List.of(), empty).isEmpty());
        var values = new LinkedHashMap<>(empty.snapshot());
        var file = temporary.resolve("view.properties");
        values.put(@MATERIAL@, file.toString());
        var invalid = ServiceSettings.checked(values);
        assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.prepare(selected(), invalid));
        Files.writeString(file, "username=reader\nusername=duplicate\npassword=isolated-test-only\n");
        assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.prepare(selected(), invalid));
        Files.writeString(file, "username=reader\npassword=short\n");
        assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.prepare(selected(), invalid));
        assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.prepare(selected(), empty));
    }

    @Test void acceptsExactTypedKeysAndRejectsOversizedOrInvalidKeys() {
        assertEquals("18446744073709551615", ServiceClickHouseView.checkedKey("18446744073709551615", "UInt64"));
        for (String key : List.of("", "01", "-1", "18446744073709551616")) {
            assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.checkedKey(key, "UInt64"));
        }
        assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.checkedKey(null, "String"));
        assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.checkedKey("\n", "String"));
        assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.checkedKey("界".repeat(100), "String"));
        assertThrows(IllegalArgumentException.class, () -> ServiceClickHouseView.checkedKey("a".repeat(300), "String"));
        assertEquals("a\\\\b", ServiceClickHouseView.checkedKey("a\\b", "String"));
    }

    @Test void rejectsPartialInvalidOrUnexpectedProjections() {
        var columns = List.of("value");
        var empty = ServiceClickHouseView.readProjection(new byte[0], columns, 1);
        assertTrue(empty.isEmpty());
        assertEquals(19, ServiceClickHouseView.readProjection(
                "{\"value\":19}\n".getBytes(StandardCharsets.UTF_8), columns, 1).getFirst().get("value").getAsInt());
        for (String body : List.of("{\"private\":19}", "{\"value\":1,\"value\":2}", "{\"value\":1}\n{\"value\":2}")) {
            assertThrows(IllegalStateException.class, () -> ServiceClickHouseView.readProjection(
                    body.getBytes(StandardCharsets.UTF_8), columns, 1));
        }
        assertThrows(IllegalStateException.class, () -> ServiceClickHouseView.readProjection(
                new byte[]{(byte) 0xc3, 0x28}, columns, 1));
    }

    @Test void readsBoundedProjectionThroughTheSelectedDeploymentMaterial() throws Exception {
        var settings = ServiceTestSelectedMaterials.settings(ServiceSettings.load(null), selected());
        var prepared = ServiceClickHouseView.prepare(selected(), settings);
        var runtime = new ServiceClickHouseView.Runtime(prepared);
        ServiceClickHouseView view;
        try (runtime) {
            assertTrue(runtime.forService("unselected").isEmpty());
            view = runtime.forService(OWNER).get(ID);
            assertNotNull(view);
            var key = System.getProperty("service.test.clickhouseViewKey", "0");
            var rows = view.query(key).toCompletableFuture().get(15, TimeUnit.SECONDS);
            for (var row : rows) assertEquals(Set.of(@COLUMNS@), row.keySet());
        }
        assertThrows(IllegalStateException.class, () -> view.query("0"));
        runtime.close();
    }
}
''';
