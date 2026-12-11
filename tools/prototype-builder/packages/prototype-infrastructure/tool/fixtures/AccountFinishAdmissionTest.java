package group.zn.zero.prototype;

import static org.junit.jupiter.api.Assertions.*;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import com.mongodb.client.MongoClient;
import group.zn.zero.auth.TokenIdentity;
import group.zn.zero.data.envelope.EnvelopeRepositoryFactory;
import group.zn.zero.data.repository.Repository;
import group.zn.zero.game.persistence.*;
import group.zn.zero.player.PlayerProfileRepository;
import io.netty.channel.Channel;
import io.netty.channel.embedded.EmbeddedChannel;
import java.lang.reflect.Constructor;
import java.lang.reflect.InvocationTargetException;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.stream.Stream;
import org.junit.jupiter.api.DynamicTest;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.TestFactory;

/** 运行真实生成RoomService，测试内反射借用端口而不新增生产SPI/外部client。 @author zn */
final class AccountFinishAdmissionTest {
    @Test void wrongClaimNeverWritesOrChangesRoom() throws Exception {
        try (var f = new Fixture()) {
            String match = UUID.randomUUID().toString();
            var request = f.finish("bad-claim", match); request.put("playerId", "forged");
            f.error(request, f.alice, "IDENTITY_MISMATCH");
            f.notWritten(match); f.active();
        }
    }
    @Test void anotherTokenOnBoundChannelNeverWritesOrChangesRoom() throws Exception {
        try (var f = new Fixture()) {
            String match = UUID.randomUUID().toString();
            var request = f.finish("wrong-channel", match); request.put("sessionToken", "bob");
            f.error(request, f.alice, "IDENTITY_MISMATCH");
            f.notWritten(match); f.active();
        }
    }
    @Test void crossTypeKeyNeverReplaysOrWritesSettlement() throws Exception {
        try (var f = new Fixture()) {
            String match = UUID.randomUUID().toString();
            f.error(f.finish("start", match), f.alice, "COMMAND_ID_REUSED");
            f.notWritten(match); f.active();
        }
    }
    @Test void fullReceiptBudgetRejectsBeforeSettlement() throws Exception {
        try (var f = new Fixture()) {
            f.fill(100000); String match = UUID.randomUUID().toString();
            f.error(f.finish("full", match), f.alice, "IDEMPOTENCY_CAPACITY");
            f.notWritten(match); f.active();
        }
    }
    @Test void pendingSettlementReservesLastReceiptSlot() throws Exception {
        try (var f = new Fixture()) {
            f.fill(99999); f.gate = new CompletableFuture<>();
            String match = UUID.randomUUID().toString();
            var pending = f.service.dispatch(f.finish("pending", match), f.alice).toCompletableFuture();
            f.entered.get(3, TimeUnit.SECONDS);
            f.error(f.command("room.ready", "other", "steal-slot", "alice"), f.alice, "IDEMPOTENCY_CAPACITY");
            assertFalse(pending.isDone());
            f.gate.complete(null);
            assertTrue(pending.get(3, TimeUnit.SECONDS).path("ok").asBoolean());
            assertEquals(1, f.writes.get());
            assertTrue(f.backing.findById(match).toCompletableFuture().join().isPresent());
            assertEquals(100000, f.commands().size());
        }
    }
    @Test void failedSettlementReleasesPendingBudgetAndRoomLock() throws Exception {
        try (var f = new Fixture()) {
            f.fill(99999); f.failSave = true; String match = UUID.randomUUID().toString();
            var response = f.call(f.finish("failure", match), f.alice);
            assertFalse(response.path("ok").asBoolean());
            assertFalse(f.backing.findById(match).toCompletableFuture().join().isPresent());
            f.active();
            f.ok(f.command("room.ready", "other", "released-slot", "alice"), f.alice);
            assertEquals(100000, f.commands().size());
        }
    }
    @Test void sameTypeReplayDoesNotWriteAgain() throws Exception {
        try (var f = new Fixture()) {
            String match = UUID.randomUUID().toString();
            var request = f.finish("finish", match);
            f.ok(request, f.alice);
            assertTrue(f.call(request, f.alice).path("replayed").asBoolean());
            assertEquals(1, f.writes.get());
        }
    }
    @Test void newerSamePrincipalTokenBindingSurvivesCommitCallback() throws Exception {
        try (var f = new Fixture()) {
            f.gate = new CompletableFuture<>();
            var pending = f.service.dispatch(f.finish("binding", UUID.randomUUID().toString()), f.alice).toCompletableFuture();
            f.entered.get(3, TimeUnit.SECONDS);
            f.ok(f.command("session.status", "active", "refresh", "alice-new"), f.alice);
            f.gate.complete(null); assertTrue(pending.get(3, TimeUnit.SECONDS).path("ok").asBoolean());
            var field = RoomService.class.getDeclaredField("bindings"); field.setAccessible(true);
            Object binding = ((Map<?, ?>) field.get(f.service)).get(f.alice);
            var token = binding.getClass().getDeclaredMethod("token"); token.setAccessible(true);
            assertEquals("alice-new", token.invoke(binding));
        }
    }
    @Test void synchronousCommitFailureReleasesTheRoomForExplicitOriginalIntent() throws Exception {
        try (var f = new Fixture()) {
            String match = UUID.randomUUID().toString(); f.throwFind = true;
            assertFalse(f.call(f.finish("sync-failure", match), f.alice).path("ok").asBoolean());
            f.throwFind = false; f.notWritten(match); f.active();
            f.ok(f.finish("sync-failure", match), f.alice); assertEquals(1, f.writes.get());
        }
    }
    @Test void confirmedSettlementWaitsForSaturatedOwner() throws Exception { saturatedOwner(false); }
    @Test void failedSettlementReleasesReservationAfterSaturatedOwner() throws Exception { saturatedOwner(true); }

    @Test void closingBeforeConfirmationReturnsUnknownAndReleasesOwnerState() throws Exception {
        try (var f = new Fixture()) {
            f.gate = new CompletableFuture<>(); String match = UUID.randomUUID().toString();
            var pending = f.service.dispatch(f.finish("closing", match), f.alice).toCompletableFuture();
            f.entered.get(3, TimeUnit.SECONDS); f.service.close(); f.gate.complete(null);
            assertEquals("GAME_WRITE_UNKNOWN", pending.get(3, TimeUnit.SECONDS).path("code").asText());
            assertTrue(f.backing.findById(match).toCompletableFuture().join().isPresent());
            for (String name : new String[] {"settling", "pendingCommands"}) {
                var state = RoomService.class.getDeclaredField(name); state.setAccessible(true);
                assertTrue(((java.util.Set<?>) state.get(f.service)).isEmpty());
            }
        }
    }
    @Test void saturatedCloseDrainsAcceptedCommandsAndConfirmedFinishBeforeClearingState() throws Exception {
        try (var f = new Fixture()) {
            f.gate = new CompletableFuture<>(); String match = UUID.randomUUID().toString();
            var pending = f.service.dispatch(f.finish("close-drain", match), f.alice).toCompletableFuture();
            f.entered.get(3, TimeUnit.SECONDS);
            var field = RoomService.class.getDeclaredField("owner"); field.setAccessible(true);
            var actor = (RoomOwner) field.get(f.service);
            var entered = new CompletableFuture<Void>(); var release = new CompletableFuture<Void>();
            var blocked = actor.submitValue(() -> { entered.complete(null); release.get(3, TimeUnit.SECONDS); return null; });
            entered.get(3, TimeUnit.SECONDS);
            var queued = new ArrayList<CompletionStage<?>>();
            for (int i = f.owner.getQueue().remainingCapacity(); i > 0; i--) queued.add(actor.submitValue(() -> null));
            f.gate.complete(null);
            var closing = new CompletableFuture<Void>();
            Thread closer = new Thread(() -> {
                try { f.service.close(); closing.complete(null); }
                catch (Throwable failure) { closing.completeExceptionally(failure); }
            }, "controlled-service-close");
            closer.start();
            try {
                assertThrows(java.util.concurrent.TimeoutException.class, () -> closing.get(100, TimeUnit.MILLISECONDS));
            } finally { release.complete(null); }
            blocked.toCompletableFuture().get(3, TimeUnit.SECONDS);
            for (var task : queued) task.toCompletableFuture().get(3, TimeUnit.SECONDS);
            closing.get(3, TimeUnit.SECONDS); closer.join(3000); assertFalse(closer.isAlive());
            assertTrue(pending.get(3, TimeUnit.SECONDS).path("ok").asBoolean());
            assertTrue(f.backing.findById(match).toCompletableFuture().join().isPresent());
            assertTrue(f.rooms().isEmpty()); assertTrue(f.commands().isEmpty());
            for (String name : new String[] {"settling", "pendingCommands", "bindings"}) {
                var state = RoomService.class.getDeclaredField(name); state.setAccessible(true); Object value = state.get(f.service);
                assertTrue(value instanceof Map ? ((Map<?, ?>) value).isEmpty() : ((java.util.Set<?>) value).isEmpty());
            }
            assertEquals("SERVER_CLOSED", f.call(f.finish("late", UUID.randomUUID().toString()), f.alice).path("code").asText());
            assertEquals(1, f.writes.get());
        }
    }

    private void saturatedOwner(boolean fail) throws Exception {
        try (var f = new Fixture()) {
            f.gate = new CompletableFuture<>(); f.failSave = fail;
            String match = UUID.randomUUID().toString();
            var pending = f.service.dispatch(f.finish("saturated", match), f.alice).toCompletableFuture();
            f.entered.get(3, TimeUnit.SECONDS);
            var field = RoomService.class.getDeclaredField("owner"); field.setAccessible(true);
            var actor = (RoomOwner) field.get(f.service);
            var started = new CompletableFuture<Void>(); var release = new CompletableFuture<Void>();
            var blocked = actor.submitValue(() -> { started.complete(null); release.get(3, TimeUnit.SECONDS); return null; });
            var queued = new ArrayList<CompletionStage<Object>>();
            try {
                started.get(3, TimeUnit.SECONDS);
                int free = f.owner.getQueue().remainingCapacity();
                for (int i = 0; i < free; i++) queued.add(actor.submitValue(() -> null));
                assertEquals(0, f.owner.getQueue().remainingCapacity());
                f.gate.complete(null);
                assertFalse(pending.isDone(), "accepted settlement callback cannot be discarded on queue saturation");
            } finally {
                release.complete(null); blocked.toCompletableFuture().get(3, TimeUnit.SECONDS);
                for (var work : queued) work.toCompletableFuture().get(3, TimeUnit.SECONDS);
            }
            var response = pending.get(3, TimeUnit.SECONDS);
            assertEquals(!fail, response.path("ok").asBoolean(), response.toString());
            assertNotEquals("OVERLOADED", response.path("code").asText());
            assertEquals(!fail, f.backing.findById(match).toCompletableFuture().join().isPresent());
            for (String name : new String[] {"settling", "pendingCommands"}) {
                var state = RoomService.class.getDeclaredField(name); state.setAccessible(true);
                assertTrue(((java.util.Set<?>) state.get(f.service)).isEmpty());
            }
            if (fail) f.active();
            else assertEquals(Room.State.FINISHED, f.rooms().get("active").stateValue());
        }
    }

    @TestFactory Stream<DynamicTest> selectedCompositionDisconnects() {
        boolean selected;
        try { Room.class.getMethod("settlementRejection", String.class, long.class); selected = true; }
        catch (NoSuchMethodException absent) { selected = false; }
        if (!selected) return Stream.empty();
        return Stream.of(DynamicTest.dynamicTest("pending disconnect cannot reject confirmed settlement", () -> pendingDisconnect(false)),
                DynamicTest.dynamicTest("failed settlement applies deferred disconnect and permits reconnect", () -> pendingDisconnect(true)),
                DynamicTest.dynamicTest("user checkpoint receipt cannot steal pending finish budget", this::pendingBudgetIncludesUserCommand),
                DynamicTest.dynamicTest("user checkpoint cannot replace room during pending finish", this::pendingRoomCannotBeReplaced));
    }
    private void pendingRoomCannotBeReplaced() throws Exception {
        try (var f = new Fixture()) {
            f.gate = new CompletableFuture<>(); String match = UUID.randomUUID().toString();
            var pending = f.service.dispatch(f.finish("user-room-lock", match), f.alice).toCompletableFuture();
            f.entered.get(3, TimeUnit.SECONDS);
            Room original = f.rooms().get("active");
            Room candidate = (Room) Room.class.getMethod("candidate", long.class, long.class).invoke(original, 0L, System.currentTimeMillis());
            String player = original.participants().iterator().next();
            assertTrue(candidate.apply("room.finish", player, f.alice, "user-finish", UUID.randomUUID().toString()).path("ok").asBoolean());
            var store = new PersistentRooms(f.factory.create(GameRepositories.ROOMS));
            var method = RoomService.class.getDeclaredMethod("commitCandidate", Room.class, Room.class, PersistentRooms.class);
            method.setAccessible(true);
            var user = (CompletionStage<?>) method.invoke(f.service, original, candidate, store);
            assertThrows(java.util.concurrent.CompletionException.class, () -> user.toCompletableFuture().join());
            assertTrue(store.find("active").toCompletableFuture().join().isEmpty());
            assertSame(original, f.rooms().get("active")); f.active();
            f.gate.complete(null); assertTrue(pending.get(3, TimeUnit.SECONDS).path("ok").asBoolean());
        }
    }
    private void pendingBudgetIncludesUserCommand() throws Exception {
        try (var f = new Fixture()) {
            f.fill(99999); f.gate = new CompletableFuture<>(); String match = UUID.randomUUID().toString();
            var pending = f.service.dispatch(f.finish("user-budget", match), f.alice).toCompletableFuture();
            f.entered.get(3, TimeUnit.SECONDS);
            String player = f.rooms().get("other").participants().iterator().next();
            var candidate = new Room("user-room", player); var response = candidate.create(f.alice, "user-create");
            var store = new PersistentRooms(f.factory.create(GameRepositories.ROOMS));
            var method = RoomService.class.getDeclaredMethod("commitCommand", Room.class, Room.class, PersistentRooms.class,
                    String.class, String.class, String.class, ObjectNode.class); method.setAccessible(true);
            var user = (CompletionStage<?>) method.invoke(f.service, null, candidate, store, player, "user-create", "room.create", response);
            assertThrows(java.util.concurrent.CompletionException.class, () -> user.toCompletableFuture().join());
            assertTrue(store.find("user-room").toCompletableFuture().join().isEmpty());
            assertFalse(f.rooms().containsKey("user-room"));
            f.gate.complete(null); assertTrue(pending.get(3, TimeUnit.SECONDS).path("ok").asBoolean());
            assertEquals(100000, f.commands().size());
        }
    }
    private void pendingDisconnect(boolean fail) throws Exception {
        try (var f = new Fixture()) {
            f.gate = new CompletableFuture<>(); f.failSave = fail;
            String match = UUID.randomUUID().toString();
            var pending = f.service.dispatch(f.finish("disconnect", match), f.alice).toCompletableFuture();
            f.entered.get(3, TimeUnit.SECONDS);
            f.bob.close().syncUninterruptibly(); f.bob.runPendingTasks(); f.barrier();
            f.gate.complete(null);
            var result = pending.get(3, TimeUnit.SECONDS);
            if (fail) {
                assertFalse(result.path("ok").asBoolean());
                assertFalse(f.backing.findById(match).toCompletableFuture().join().isPresent());
                var replacement = f.channel();
                var snapshot = f.call(f.command("room.snapshot", "active", "reconnect", "bob"), replacement);
                assertTrue(snapshot.path("ok").asBoolean());
                assertTrue(snapshot.path("resumed").asBoolean());
                f.active();
            } else {
                assertTrue(result.path("ok").asBoolean(), result.toString());
                assertEquals("FINISHED", result.path("state").asText());
                assertTrue(f.backing.findById(match).toCompletableFuture().join().isPresent());
            }
        }
    }

    /** 只测试注入；Repository是真实内存信封实现，只有save确认窗口受控。 */
    private static final class Fixture implements AutoCloseable {
        private static final String ALICE = "00000000-0000-4000-8000-000000000001";
        private static final String BOB = "00000000-0000-4000-8000-000000000002";
        private final ThreadPoolExecutor owner = RuntimeResources.pool("finish-owner", 1);
        private final ThreadPoolExecutor authentication = RuntimeResources.pool("finish-auth", 2);
        private final EnvelopeRepositoryFactory factory = EnvelopeRepositoryFactory.inMemory(Runnable::run);
        private final Repository<String, MatchSettlement> backing = factory.create(GameRepositories.SETTLEMENTS);
        private final AtomicInteger writes = new AtomicInteger();
        private final CompletableFuture<Void> entered = new CompletableFuture<>();
        private final ArrayList<EmbeddedChannel> channels = new ArrayList<>();
        private final EmbeddedChannel alice = channel();
        private final EmbeddedChannel bob = channel();
        private volatile CompletableFuture<Void> gate;
        private volatile boolean failSave;
        private volatile boolean throwFind;
        private final RoomService service;

        @SuppressWarnings("unchecked")
        Fixture() throws Exception {
            var ids = new PersistentPlayerIds(factory.create(GameRepositories.IDENTITIES), factory.create(GameRepositories.RESERVATIONS));
            var profiles = new PersistentProfiles(ids, factory.create(PlayerProfileRepository.DEFINITION));
            Repository<String, MatchSettlement> controlled = (Repository<String, MatchSettlement>) Proxy.newProxyInstance(
                    Repository.class.getClassLoader(), new Class<?>[] {Repository.class}, (proxy, method, args) -> {
                        if (throwFind && method.getName().equals("findById"))
                            throw new java.util.concurrent.RejectedExecutionException("controlled-synchronous-failure");
                        if (method.getName().equals("save")) {
                            writes.incrementAndGet(); entered.complete(null);
                            CompletionStage<Void> ready = gate == null ? CompletableFuture.completedFuture(null) : gate;
                            return ready.thenCompose(ignored -> failSave ? CompletableFuture.failedFuture(
                                    new IllegalStateException("controlled-save-failure")) : backing.save((MatchSettlement) args[0]));
                        }
                        try { return method.invoke(backing, args); }
                        catch (InvocationTargetException failure) { throw failure.getCause(); }
                    });
            var settlements = new PersistentSettlements(controlled);
            var rooms = new PersistentRooms(factory.create(GameRepositories.ROOMS));
            Constructor<?> constructor = MongoGamePersistence.class.getDeclaredConstructors()[0];
            constructor.setAccessible(true); var values = new Object[constructor.getParameterCount()];
            Class<?>[] types = constructor.getParameterTypes();
            for (int i = 0; i < types.length; i++) {
                if (types[i] == MongoClient.class) values[i] = Proxy.newProxyInstance(MongoClient.class.getClassLoader(),
                        new Class<?>[] {MongoClient.class}, (proxy, method, args) -> null);
                else if (types[i] == EnvelopeRepositoryFactory.class) values[i] = factory;
                else if (types[i] == PersistentProfiles.class) values[i] = profiles;
                else if (types[i] == PersistentSettlements.class) values[i] = settlements;
                else if (types[i] == PersistentRooms.class) values[i] = rooms;
            }
            var persistence = (MongoGamePersistence) constructor.newInstance(values);
            service = new RoomService(owner, authentication, token -> new TokenIdentity(
                    token.equals("bob") ? BOB : ALICE, Long.MAX_VALUE), persistence);
            ok(command("room.create", "active", "create", "alice"), alice);
            ok(command("room.join", "active", "join", "bob"), bob);
            ok(command("room.ready", "active", "ready-a", "alice"), alice);
            ok(command("room.ready", "active", "ready-b", "bob"), bob);
            ok(command("room.start", "active", "start", "alice"), alice);
            ok(command("room.create", "other", "create-other", "alice"), alice);
        }
        private EmbeddedChannel channel() { var value = new EmbeddedChannel(); channels.add(value); return value; }
        private ObjectNode command(String type, String room, String id, String token) {
            ObjectNode value = new com.fasterxml.jackson.databind.ObjectMapper().createObjectNode();
            value.put("type", type); value.put("roomId", room); value.put("commandId", id); value.put("sessionToken", token);
            return value;
        }
        private ObjectNode finish(String id, String match) { var value = command("room.finish", "active", id, "alice"); value.put("matchId", match); return value; }
        private ObjectNode call(JsonNode command, Channel channel) throws Exception { return service.dispatch(command, channel).toCompletableFuture().get(3, TimeUnit.SECONDS); }
        private void ok(JsonNode command, Channel channel) throws Exception { var result = call(command, channel); assertTrue(result.path("ok").asBoolean(), result.toString()); }
        private void error(JsonNode command, Channel channel, String code) throws Exception { assertEquals(code, call(command, channel).path("code").asText()); }
        private void active() throws Exception {
            var room = rooms().get("active"); assertEquals(Room.State.ACTIVE, room.stateValue());
        }
        private void notWritten(String id) { assertEquals(0, writes.get()); assertTrue(backing.findById(id).toCompletableFuture().join().isEmpty()); }
        @SuppressWarnings("unchecked") private Map<Object, Object> commands() throws Exception {
            var field = RoomService.class.getDeclaredField("commands"); field.setAccessible(true); return (Map<Object, Object>) field.get(service);
        }
        @SuppressWarnings("unchecked") private Map<String, Room> rooms() throws Exception {
            var field = RoomService.class.getDeclaredField("rooms"); field.setAccessible(true); return (Map<String, Room>) field.get(service);
        }
        private void barrier() throws Exception {
            var task = owner.submit(() -> { }); task.get(3, TimeUnit.SECONDS);
        }
        private void fill(int size) throws Exception {
            var keys = Class.forName("group.zn.zero.prototype.RoomService$CommandKey").getDeclaredConstructors()[0]; keys.setAccessible(true);
            var values = Class.forName("group.zn.zero.prototype.RoomService$CommandRecord").getDeclaredConstructors()[0]; values.setAccessible(true);
            var map = commands();
            var task = owner.submit(() -> {
                try {
                    for (int i = map.size(); i < size; i++) map.put(keys.newInstance("filler", "player", "command-" + i),
                            values.newInstance("room.snapshot", Protocol.ok("room.snapshot", "command-" + i)));
                } catch (ReflectiveOperationException failure) { throw new IllegalStateException(failure); }
            });
            task.get(3, TimeUnit.SECONDS); assertEquals(size, map.size());
        }
        @Override public void close() {
            if (gate != null && !gate.isDone()) gate.completeExceptionally(new IllegalStateException("test-closing"));
            service.close(); RuntimeResources.close(authentication); RuntimeResources.close(owner); factory.close();
            channels.forEach(EmbeddedChannel::finishAndReleaseAll);
        }
    }
}
