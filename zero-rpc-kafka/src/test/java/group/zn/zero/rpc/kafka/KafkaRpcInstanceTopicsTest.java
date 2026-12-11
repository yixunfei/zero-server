package group.zn.zero.rpc.kafka;

import group.zn.zero.core.error.ZeroException;
import java.lang.reflect.Proxy;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import org.apache.kafka.clients.admin.Admin;
import org.apache.kafka.clients.admin.CreateTopicsResult;
import org.apache.kafka.clients.admin.DeleteTopicsResult;
import org.apache.kafka.clients.admin.DescribeTopicsResult;
import org.apache.kafka.clients.admin.TopicDescription;
import org.apache.kafka.common.KafkaFuture;
import org.apache.kafka.common.errors.TopicExistsException;
import org.apache.kafka.common.internals.KafkaFutureImpl;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 控制Admin验证独占主题的真实所有权边界；网络路径另由双进程验收。 @author zn */
class KafkaRpcInstanceTopicsTest {
    @Test void emptySharedListCreatesAndClosesOnlyConfirmedOwnedTopicsOnce() {
        var factories = new AtomicInteger(); var deletes = new AtomicInteger(); var closes = new AtomicInteger();
        var owner = KafkaRpcInstanceTopics.open(Map.of(), List.of(), List.of("reply", "owner"), 500, 100, 16384,
                properties -> { factories.incrementAndGet(); return proxy((method, args) -> switch (method) {
                    case "createTopics" -> new Created(Map.of("reply", KafkaFuture.completedFuture(null), "owner", KafkaFuture.completedFuture(null)));
                    case "deleteTopics" -> { assertEquals(java.util.Set.of("reply", "owner"), java.util.Set.copyOf((List<?>) args[0])); deletes.incrementAndGet(); yield new Deleted(); }
                    case "close" -> { closes.incrementAndGet(); yield null; }
                    default -> throw new AssertionError(method);
                }); });
        assertEquals(1, factories.get()); assertEquals(1, closes.get());
        owner.close(); owner.close();
        assertEquals(2, factories.get()); assertEquals(2, closes.get()); assertEquals(1, deletes.get());
    }

    @Test void partialCreationRollbackNeverDeletesCollisionOrSharedTopic() {
        var collision = new KafkaFutureImpl<CreateTopicsResult.TopicMetadataAndConfig>();
        collision.completeExceptionally(new TopicExistsException("private provider detail"));
        var deletes = new AtomicInteger();
        var failure = assertThrows(ZeroException.class, () -> KafkaRpcInstanceTopics.open(Map.of(), List.of("shared"),
                List.of("reply", "existing"), 500, 100, 16384, properties -> proxy((method, args) -> switch (method) {
                    case "describeTopics" -> new Described();
                    case "createTopics" -> new Created(Map.of("reply", KafkaFuture.completedFuture(null), "existing", collision));
                    case "deleteTopics" -> { assertEquals(List.of("reply"), args[0]); deletes.incrementAndGet(); yield new Deleted(); }
                    case "close" -> null;
                    default -> throw new AssertionError(method);
                })));
        assertTrue(failure.getMessage().contains("creation may be unknown"));
        assertEquals(1, deletes.get()); assertEquals(null, failure.getCause());
    }

    @Test void statelessReplyOwnershipPreservesSharedTopicInventoryAndValidNames() {
        var shared = java.util.stream.IntStream.range(0, 129).mapToObj(index -> "request_service." + index).toList();
        var reply = "reply_service.abc";
        var deletes = new AtomicInteger();
        try (var owner = KafkaRpcInstanceTopics.open(Map.of(), shared, List.of(reply), 500, 100, 16384,
                properties -> proxy((method, args) -> switch (method) {
                    case "describeTopics" -> { assertEquals(shared, args[0]); yield new Described(shared); }
                    case "createTopics" -> new Created(Map.of(reply, KafkaFuture.completedFuture(null)));
                    case "deleteTopics" -> { assertEquals(List.of(reply), args[0]); deletes.incrementAndGet(); yield new Deleted(); }
                    case "close" -> null;
                    default -> throw new AssertionError(method);
                }))) {
            assertEquals(0, deletes.get());
        }
        assertEquals(1, deletes.get());
    }

    @Test void failedCloseIsVisibleAndRepeatedCloseDoesNotAcquireAgain() {
        var factories = new AtomicInteger();
        var owner = KafkaRpcInstanceTopics.open(Map.of(), List.of(), List.of("reply"), 500, 100, 16384,
                properties -> { factories.incrementAndGet(); return proxy((method, args) -> switch (method) {
                    case "createTopics" -> new Created(Map.of("reply", KafkaFuture.completedFuture(null)));
                    case "deleteTopics" -> throw new IllegalStateException("secret");
                    case "close" -> null;
                    default -> throw new AssertionError(method);
                }); });
        assertThrows(ZeroException.class, owner::close); assertThrows(ZeroException.class, owner::close);
        assertEquals(2, factories.get());
    }

    @Test void invalidSelectionAndExpiredAcquisitionCannotReachNextResource() {
        for (List<String> owned : List.of(List.<String>of(), List.of(".."), List.of("shared"), List.of("reply", "reply"))) {
            assertThrows(IllegalArgumentException.class, () -> KafkaRpcInstanceTopics.open(Map.of(), List.of("shared"), owned,
                    500, 100, 16384, properties -> { throw new AssertionError("preflight must precede factory"); }));
        }
        assertThrows(ZeroException.class, () -> KafkaRpcInstanceTopics.open(Map.of(), List.of(), List.of("reply"), 500, 100, 16384,
                properties -> { throw new IllegalStateException("private connection properties"); }));
        var never = new KafkaFutureImpl<CreateTopicsResult.TopicMetadataAndConfig>();
        try {
            assertThrows(ZeroException.class, () -> KafkaRpcInstanceTopics.open(Map.of(), List.of(), List.of("reply"), 500, 100, 16384,
                    properties -> proxy((method, args) -> switch (method) {
                        case "createTopics" -> { Thread.currentThread().interrupt(); yield new Created(Map.of("reply", never)); }
                        case "close" -> null;
                        default -> throw new AssertionError("no confirmed resources to delete");
                    })));
            assertTrue(Thread.currentThread().isInterrupted());
        } finally { Thread.interrupted(); }
    }

    private static Admin proxy(final Invocation call) {
        return (Admin) Proxy.newProxyInstance(Admin.class.getClassLoader(), new Class<?>[]{Admin.class},
                (ignored, method, args) -> call.invoke(method.getName(), args));
    }
    private interface Invocation { Object invoke(String name, Object[] arguments); }
    private static final class Created extends CreateTopicsResult {
        Created(final Map<String, KafkaFuture<TopicMetadataAndConfig>> results) { super(results); }
    }
    private static final class Deleted extends DeleteTopicsResult { Deleted() { super(null, Map.of()); } }
    private static final class Described extends DescribeTopicsResult {
        Described() { this(List.of("shared")); }
        Described(final List<String> topics) {
            super(null, topics.stream().collect(java.util.stream.Collectors.toMap(name -> name,
                    name -> KafkaFuture.completedFuture(new TopicDescription(name, false, List.of())))));
        }
    }
}
