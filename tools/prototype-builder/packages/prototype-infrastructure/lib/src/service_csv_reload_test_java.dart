import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'config_csv_templates.dart' show configSampleCsv;

String serviceCsvReloadTestJava(ConfigCsvSchema schema) =>
    _test.replaceFirst('@FILES@', schema.tables.map((table) =>
        'new Fixture(${jsonEncode(table.file)}, '
        '${jsonEncode(table.fields.map((field) => field.name).join(',') + '\n')}, '
        '${jsonEncode(configSampleCsv(table))})').join(',\n        '));

const _test = r'''package group.zn.zero.prototype;

import group.zn.zero.hotupdate.config.ConfigCsvReadPolicy;
import group.zn.zero.prototype.config.GameConfig;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Checks atomic package publication and actual work during shutdown. @author zn */
class ServiceCsvReloadTest {
    private static final List<Fixture> FILES = List.of(
        @FILES@);
    private static final ConfigCsvReadPolicy POLICY = new ConfigCsvReadPolicy(65536, 100, 32, 4096, true);
    private record Fixture(String file, String header, String sample) { }
    @TempDir Path root;

    @Test void rejectsBadPackageAndPublishesOneCompleteVersion() throws Exception {
        var initial = load(false);
        try (var slot = new ServiceCsvReloadRuntime.Slot("atomic",
                new ServiceCsvConfigRuntime.Source("owner", root, POLICY, 2000, initial))) {
            assertEquals(ServiceCsvReload.Status.UNAVAILABLE, result(slot.refresh(1)).status());
            slot.enable();
            var first = slot.current();
            assertEquals(ServiceCsvReload.Status.UNCHANGED, result(slot.refresh(1)).status());
            Files.writeString(root.resolve(FILES.getLast().file()), "wrong,header\n");
            assertEquals(ServiceCsvReload.Status.INVALID_PACKAGE, result(slot.refresh(1)).status());
            assertSame(first, slot.current());
            load(true);
            var updated = result(slot.refresh(1));
            assertEquals(ServiceCsvReload.Status.UPDATED, updated.status());
            assertEquals(2, updated.view().revision());
            assertTrue(updated.view().config().tables().stream().allMatch(table -> table.rowCount() == 1));
            assertTrue(first.config().tables().stream().allMatch(table -> table.rowCount() == 0));
            assertEquals(ServiceCsvReload.Status.STALE, result(slot.refresh(1)).status());
        }
    }

    @Test void observationCancellationDoesNotFreeActualWorkOrAllowPublishAfterClose() throws Exception {
        var initial = load(false);
        var candidate = load(true);
        var started = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var slot = new ServiceCsvReloadRuntime.Slot("drain", initial, 3000, () -> {
            started.countDown();
            try {
                if (!release.await(4, TimeUnit.SECONDS)) throw new IllegalStateException("fixture timeout");
            } catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException("fixture interrupted", failure);
            }
            return candidate;
        });
        try (slot) {
            slot.enable();
            var refresh = slot.refresh(1);
            assertTrue(started.await(2, TimeUnit.SECONDS));
            assertTrue(refresh.toCompletableFuture().cancel(false));
            assertEquals(ServiceCsvReload.Status.BUSY, result(slot.refresh(1)).status());
            slot.seal();
            var closing = CompletableFuture.runAsync(slot::close);
            assertEquals(ServiceCsvReload.Status.CLOSED, result(slot.refresh(1)).status());
            assertFalse(closing.isDone());
            release.countDown();
            assertEquals(ServiceCsvReload.Status.CLOSED, result(refresh).status());
            closing.get(4, TimeUnit.SECONDS);
            assertSame(initial, slot.current().config());
        } finally {
            release.countDown();
        }
    }

    private GameConfig load(final boolean rows) throws Exception {
        for (var file : FILES) Files.writeString(root.resolve(file.file()), rows ? file.sample() : file.header());
        return GameConfig.load(root, POLICY);
    }

    private static ServiceCsvReload.Result result(final java.util.concurrent.CompletionStage<ServiceCsvReload.Result> stage)
            throws Exception {
        return stage.toCompletableFuture().get(4, TimeUnit.SECONDS);
    }
}
''';
