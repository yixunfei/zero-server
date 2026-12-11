import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceMongoRepositoryRuntimeJava(List<MongoRepositoryModulePlan> repositories) =>
    _runtime.replaceFirst('@SPECS@', repositories.map((repository) {
      final values = [repository.spec.id, repository.spec.ownerRef,
        repository.target.endpoint, repository.target.database];
      return 'new Spec(${values.map(jsonEncode).join(', ')})';
    }).join(',\n        '));

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.data.mongo.MongoDataAdapter;
import group.zn.zero.data.mongo.MongoDriverSettings;
import group.zn.zero.data.repository.RepositoryFactory;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.regex.Pattern;

/** MongoDB resources belong to their selected service; callers borrow the Repository factory. @author zn */
final class ServiceMongoRepositoryRuntime implements AutoCloseable {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);
    private static final Pattern MATERIAL = Pattern.compile(
            "username=([a-z_][a-z0-9_]{0,62})\\r?\\npassword=([a-zA-Z0-9_-]{12,256})(?:\\r?\\n)?");

    private record Spec(String id, String owner, String endpoint, String database) { }
    record Prepared(String id, String owner, MongoDriverSettings driver, int connections, Duration timeout) { }
    private record Owned(RepositoryFactory factory, CloseSequence closing) { }

    private final Map<String, Map<String, RepositoryFactory>> byOwner = new LinkedHashMap<>();
    private final CloseSequence closing;

    static List<Prepared> prepare(final List<ServiceSpec> selected, final ServiceSettings settings) {
        var ids = selected.stream().map(ServiceSpec::id).collect(java.util.stream.Collectors.toUnmodifiableSet());
        var result = new ArrayList<Prepared>();
        for (var spec : SPECS) {
            if (!ids.contains(spec.owner())) continue;
            var driver = driver(settings.text(spec.id() + ".mongo.credentialsFile"), spec);
            String prefix = spec.id() + ".runtime.repository.mongo.";
            result.add(new Prepared(spec.id(), spec.owner(), driver, settings.number(prefix + "maxConnections"),
                    Duration.ofMillis(settings.number(prefix + "operationTimeoutMillis"))));
        }
        return List.copyOf(result);
    }

    ServiceMongoRepositoryRuntime(final List<Prepared> prepared) {
        var owned = new ArrayList<Owned>();
        try {
            for (var config : prepared) {
                var repository = open(config);
                owned.add(repository);
                byOwner.computeIfAbsent(config.owner(), ignored -> new LinkedHashMap<>())
                        .put(config.id(), repository.factory());
            }
        } catch (RuntimeException | Error failure) {
            try { closeAll(owned).close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
        closing = closeAll(owned);
    }

    Map<String, RepositoryFactory> forService(final String id) {
        return Map.copyOf(byOwner.getOrDefault(id, Map.of()));
    }

    private static Owned open(final Prepared config) {
        var adapter = new MongoDataAdapter();
        int capacity = config.connections();
        var execution = new ThreadPoolExecutor(capacity, capacity, 30, TimeUnit.SECONDS,
                new ArrayBlockingQueue<>(capacity), Thread.ofVirtual().name("mongo-" + config.id() + "-", 0).factory());
        execution.allowCoreThreadTimeOut(true);
        try {
            var client = adapter.createBoundedClient(config.driver(), config.timeout(), capacity);
            try {
                String database = config.driver().databaseName();
                client.getDatabase(database).listCollectionNames().first();
                var factory = adapter.repositoryFactory(client, database, execution);
                return new Owned(factory::create, new CloseSequence(CloseSequence.once(factory),
                        CloseSequence.once(execution), CloseSequence.once(client)));
            } catch (RuntimeException | Error failure) {
                try { client.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
                throw failure;
            }
        } catch (RuntimeException failure) {
            execution.close();
            throw new IllegalStateException("MongoDB repository startup failed for " + config.id());
        } catch (Error failure) {
            try { execution.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private static MongoDriverSettings driver(final String file, final Spec target) {
        try {
            var path = Path.of(file);
            if (!path.isAbsolute() || !Files.isRegularFile(path)) throw new IllegalArgumentException();
            String text;
            try (var input = Files.newInputStream(path)) {
                byte[] bytes = input.readNBytes(1025);
                if (bytes.length > 1024) throw new IllegalArgumentException();
                text = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString();
            }
            var match = MATERIAL.matcher(text);
            if (!match.matches()) throw new IllegalArgumentException();
            String uri = "mongodb://" + match.group(1) + ":" + match.group(2) + "@" + target.endpoint()
                    + "/" + target.database() + "?directConnection=true&w=1";
            return new MongoDriverSettings(uri, target.database());
        } catch (java.io.IOException | IllegalArgumentException failure) {
            throw new IllegalArgumentException("invalid MongoDB repository deployment material for " + target.id());
        }
    }

    private static CloseSequence closeAll(final List<Owned> owned) {
        return new CloseSequence(owned.reversed().stream().map(item -> CloseSequence.once(item.closing()))
                .toArray(CloseSequence.Action[]::new));
    }

    @Override public void close() { closing.close(); }
}
''';
