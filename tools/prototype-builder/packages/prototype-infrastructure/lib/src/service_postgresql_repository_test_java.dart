String serviceMongoRepositoryAssemblyTestJava(String support) =>
    servicePostgresqlRepositoryAssemblyTestJava
        .replaceAll('ServiceTestPostgresqlRepository', support)
        .replaceAll('ServicePostgresqlRepository', 'ServiceMongoRepository')
        .replaceAll('PostgreSQL repository', 'MongoDB repository')
        .replaceAll('Real isolated PostgreSQL tables must be pre-provisioned for the test identities.',
            'Use an isolated MongoDB database with explicitly provisioned test identities.')
        .replaceAll('postgresql-quality-entry', 'mongo-quality-entry');

const servicePostgresqlRepositoryAssemblyTestJava = r'''package group.zn.zero.prototype;

import group.zn.zero.data.mapping.ZeroDataField;
import group.zn.zero.data.mapping.ZeroDataId;
import group.zn.zero.data.mapping.ZeroDataObject;
import group.zn.zero.data.mapping.ZeroDataVersion;
import group.zn.zero.data.model.VersionedEntity;
import group.zn.zero.data.repository.RepositoryDefinition;
import group.zn.zero.data.repository.RepositoryFactory;
import group.zn.zero.protocol.buffer.ZeroReader;
import group.zn.zero.protocol.buffer.ZeroWriter;
import group.zn.zero.protocol.codec.ZeroPayloadCodec;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Real isolated PostgreSQL tables must be pre-provisioned for the test identities. @author zn */
class ServicePostgresqlRepositoryAssemblyTest {
    private static final RepositoryDefinition<String, Entry> DEFINITION = RepositoryDefinition.of(
            "probe", String.class, Entry.class, new EntryCodec(), 1);

    @Test void missingMaterialsFailBeforeOpeningPools() throws Exception {
        var defaults = ServiceSettings.load(null);
        assertTrue(ServicePostgresqlRepositoryRuntime.prepare(List.of(), defaults).isEmpty());
        var failure = assertThrows(IllegalArgumentException.class,
                () -> ServicePostgresqlRepositoryRuntime.prepare(ServiceApplication.SERVICES, defaults));
        assertTrue(failure.getMessage().startsWith("invalid PostgreSQL repository deployment material"));
    }

    @Test void realRepositoriesKeepDataSeparateAndRejectUseAfterOwnerCloses() throws Exception {
        var selected = ServiceApplication.SERVICES;
        var settings = ServiceTestPostgresqlRepository.settings(ServiceSettings.load(null), selected);
        var prepared = ServicePostgresqlRepositoryRuntime.prepare(selected, settings);
        assertFalse(prepared.isEmpty());
        var factories = new ArrayList<RepositoryFactory>();
        String id = UUID.randomUUID().toString();
        try (var runtime = new ServicePostgresqlRepositoryRuntime(prepared)) {
            assertTrue(runtime.forService("absent").isEmpty());
            var writes = new LinkedHashMap<String, String>();
            try {
                for (var config : prepared) {
                    var factory = runtime.forService(config.owner()).get(config.id());
                    factories.add(factory);
                    var repository = factory.create(DEFINITION);
                    assertTrue(await(repository.findById(id)).isEmpty());
                    writes.put(config.id(), config.owner());
                    await(repository.save(new Entry(id, 0L, config.id())));
                }
                for (var write : writes.entrySet()) {
                    var stored = await(runtime.forService(write.getValue()).get(write.getKey())
                            .create(DEFINITION).findById(id)).orElseThrow();
                    assertEquals(write.getKey(), stored.value());
                    assertEquals(1L, stored.version());
                }
            } finally {
                for (var write : writes.entrySet()) await(runtime.forService(write.getValue()).get(write.getKey())
                        .create(DEFINITION).deleteById(id));
            }
        }
        for (var factory : factories) assertThrows(RuntimeException.class, () -> factory.create(DEFINITION));
    }

    private static <T> T await(final CompletionStage<T> stage) throws Exception {
        return stage.toCompletableFuture().get(15, TimeUnit.SECONDS);
    }

    @ZeroDataObject(namespace = "quality", collection = "repository_probe", schemaVersion = 1)
    private record Entry(@ZeroDataId String id, @ZeroDataVersion long version,
            @ZeroDataField(order = 1, name = "value") String value) implements VersionedEntity<String> {
        @Override public Entry withVersion(final long next) { return new Entry(id, next, value); }
    }

    private static final class EntryCodec implements ZeroPayloadCodec<Entry> {
        @Override public String name() { return "postgresql-quality-entry"; }
        @Override public Class<Entry> messageType() { return Entry.class; }
        @Override public void write(final ZeroWriter writer, final Entry value) {
            writer.writeString(value.id()); writer.writeLong(value.version()); writer.writeString(value.value());
        }
        @Override public Entry read(final ZeroReader reader) {
            return new Entry(reader.readString(), reader.readLong(), reader.readString());
        }
    }
}
''';
