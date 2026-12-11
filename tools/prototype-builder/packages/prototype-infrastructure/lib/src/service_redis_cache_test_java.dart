import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceRedisCacheTestSupportJava(List<RedisCacheModulePlan> modules) =>
    serviceExternalModuleTestSupportJava('ServiceTestRedisCache', 'Redis cache', {
      for (final module in modules) module.materialKey: module.spec.ownerRef,
    });

String serviceExternalModuleTestSupportJava(
        String className, String label, Map<String, String> materials, {
          Iterable<ServiceMetricObservationPlan> observations = const [],
        }) =>
    _support
        .replaceAll('ServiceTestRedisCache', className)
        .replaceFirst('Redis cache tests require', '$label tests require')
        .replaceFirst('@OBSERVATION_FIXTURES@', observations.isEmpty ? '' :
            _observationFixtures.replaceFirst('@SPECS@', observations.map((route) =>
                'new Observation(${jsonEncode(route.service)}, ${jsonEncode(route.portKey)}, '
                '${jsonEncode(route.tokenFileKey)})').join(',\n        ')))
        .replaceFirst('@PREPARE_OBSERVATIONS@', observations.isEmpty ? '' :
            '        prepareObservations(ids, values);\n')
        .replaceFirst('@MODULES@', materials.entries.map((entry) =>
            'Map.entry(${jsonEncode(entry.key)}, ${jsonEncode(entry.value)})')
            .join(',\n        '));

String serviceRedisCacheAssemblyTestJava(List<RedisCacheModulePlan> modules) =>
    _test.replaceFirst('@FIRST@', jsonEncode(modules.first.spec.id))
        .replaceFirst('@OWNER@', jsonEncode(modules.first.spec.ownerRef));

const _support = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Function;

/** Supplies protected test materials only for the selected services. @author zn */
final class ServiceTestRedisCache {
    private static final Map<String, String> MATERIALS = Map.ofEntries(
        @MODULES@);

@OBSERVATION_FIXTURES@    private ServiceTestRedisCache() { }

    private static String settingsFile() {
        String file = System.getProperty("service.test.settingsFile");
        if (file == null || file.isBlank()) throw new IllegalArgumentException("Redis cache tests require -Dservice.test.settingsFile");
        return file;
    }

    static ServiceSettings settings(final ServiceSettings input, final List<ServiceSpec> selected) throws IOException {
        var ids = selected.stream().map(ServiceSpec::id).collect(java.util.stream.Collectors.toUnmodifiableSet());
        var values = new LinkedHashMap<>(input.snapshot());
        ServiceSettings external = null;
        for (var entry : MATERIALS.entrySet()) {
            if (!ids.contains(entry.getValue()) || !input.text(entry.getKey()).isBlank()) continue;
            if (external == null) external = ServiceSettings.load(Path.of(settingsFile()));
            values.put(entry.getKey(), external.text(entry.getKey()));
        }
@PREPARE_OBSERVATIONS@        return ServiceSettings.checked(values);
    }

    static ServiceApplication open(final ServiceSettings input) throws IOException {
        return new ServiceApplication(settings(input, ServiceProcesses.defaults()));
    }
    static ServiceApplication open(final ServiceSettings input,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws IOException {
        return new ServiceApplication(settings(input, ServiceProcesses.defaults()), factories);
    }
    static ServiceApplication open(final ServiceSettings input,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> rules) throws IOException {
        return new ServiceApplication(settings(input, ServiceProcesses.defaults()), factories, rules);
    }
    static ServiceApplication forProcess(final String process, final ServiceSettings input) throws IOException {
        return ServiceApplication.forProcess(process, settings(input, ServiceProcesses.services(process)));
    }
    static ServiceApplication forProcess(final String process, final ServiceSettings input,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws IOException {
        return ServiceApplication.forProcess(process, settings(input, ServiceProcesses.services(process)), factories);
    }
    static ServiceApplication forProcess(final String process, final ServiceSettings input,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> rules) throws IOException {
        return ServiceApplication.forProcess(process, settings(input, ServiceProcesses.services(process)), factories, rules);
    }
    static ServiceApplication forLocal(final ServiceSettings input) throws IOException {
        return ServiceApplication.forLocal(settings(input, ServiceProcesses.localServices()));
    }
    static ServiceApplication forLocal(final ServiceSettings input,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories) throws IOException {
        return ServiceApplication.forLocal(settings(input, ServiceProcesses.localServices()), factories);
    }
    static ServiceApplication forLocal(final ServiceSettings input,
            final Function<String, Function<ServiceResources, ServiceBusiness>> factories,
            final Function<String, ServiceRules> rules) throws IOException {
        return ServiceApplication.forLocal(settings(input, ServiceProcesses.localServices()), factories, rules);
    }

    static void main(final String[] args) throws Exception {
        ServiceApplication.main(args.length == 0 ? new String[]{settingsFile()} : args);
    }
}
''';

const _observationFixtures = r'''
    private record Observation(String owner, String portKey, String tokenKey) { }
    private static final List<Observation> OBSERVATIONS = List.of(
        @SPECS@);

    private static void prepareObservations(final java.util.Set<String> selected,
            final Map<String, String> values) throws IOException {
        for (var observation : OBSERVATIONS) {
            if (!selected.contains(observation.owner()) || !values.get(observation.tokenKey()).isBlank()) continue;
            var file = java.nio.file.Files.createTempFile("service-observation-test-", ".token");
            file.toFile().deleteOnExit();
            var random = new byte[32];
            new java.security.SecureRandom().nextBytes(random);
            java.nio.file.Files.writeString(file, java.util.Base64.getUrlEncoder().withoutPadding().encodeToString(random));
            values.put(observation.tokenKey(), file.toString());
            values.put(observation.portKey(), "0");
        }
    }

''';

const _test = r'''package group.zn.zero.prototype;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Cache module verification uses a disposable real Redis and its selected test credentials. @author zn */
class ServiceRedisCacheAssemblyTest {
    private static final String FIRST = @FIRST@;
    private static final String OWNER = @OWNER@;
    @TempDir Path temporary;

    @Test void malformedOrMissingMaterialFailsBeforeClientAcquisition() throws Exception {
        var selected = ServiceApplication.SERVICES.stream().filter(spec -> spec.id().equals(OWNER)).toList();
        var empty = ServiceSettings.load(null);
        assertTrue(ServiceRedisCacheRuntime.prepare(List.of(), empty).isEmpty());
        assertThrows(IllegalArgumentException.class, () -> ServiceRedisCacheRuntime.prepare(selected, empty));
        var values = new LinkedHashMap<>(empty.snapshot());
        var file = temporary.resolve("invalid.properties");
        values.put(FIRST + ".redis.credentialsFile", file.toString());
        var supplied = ServiceSettings.checked(values);
        for (String invalid : List.of("wrong=value", "x".repeat(4097), "uri=redis://example.invalid:6380/0",
                "uri=redis://placeholder:placeholder@127.0.0.2:65534/0", "uri=invalid\nuri=invalid")) {
            Files.writeString(file, invalid);
            var failure = assertThrows(IllegalArgumentException.class, () -> ServiceRedisCacheRuntime.prepare(selected, supplied));
            assertEquals("invalid Redis cache deployment material or selected endpoint", failure.getMessage());
        }
    }

    @Test void selectedInstancesUseRealStoresAndRejectAfterOwnerCloses() throws Exception {
        var selected = ServiceApplication.SERVICES.stream().filter(spec -> spec.id().equals(OWNER)).toList();
        var original = ServiceTestRedisCache.settings(ServiceSettings.load(null), selected);
        var values = new LinkedHashMap<>(original.snapshot());
        values.put(FIRST + ".runtime.cache.redis.ttlMillis", "2000");
        var prepared = ServiceRedisCacheRuntime.prepare(selected, ServiceSettings.checked(values));
        var key = "quality-缓存-" + UUID.randomUUID();
        ServiceRedisCache first;
        try (var runtime = new ServiceRedisCacheRuntime(prepared)) {
            assertTrue(runtime.forService("absent").isEmpty());
            var caches = runtime.forService(OWNER);
            assertEquals(prepared.size(), caches.size());
            first = caches.get(FIRST);
            assertThrows(IllegalArgumentException.class, () -> first.get(""));
            assertThrows(IllegalArgumentException.class, () -> first.get("x".repeat(4097)));
            assertThrows(IllegalArgumentException.class, () -> first.put(key, null));
            assertEquals(Optional.empty(), await(first.get(key)));
            await(first.put(key, "value"));
            assertEquals(Optional.of("value"), await(first.get(key)));
            for (var entry : caches.entrySet()) {
                if (!entry.getKey().equals(FIRST)) assertTrue(await(entry.getValue().get(key)).isEmpty());
            }
            await(first.invalidate(key));
            assertFalse(await(first.get(key)).isPresent());
        }
        assertThrows(CompletionException.class, () -> first.get(key).toCompletableFuture().join());
    }

    private static <T> T await(final CompletionStage<T> stage) throws Exception {
        return stage.toCompletableFuture().get(5, TimeUnit.SECONDS);
    }
}
''';
