package group.zn.zero.discovery.nacos;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import com.alibaba.nacos.api.naming.NamingService;
import com.alibaba.nacos.api.naming.listener.EventListener;
import com.alibaba.nacos.api.naming.listener.NamingEvent;
import com.alibaba.nacos.api.naming.pojo.Instance;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.core.config.MapZeroConfig;
import group.zn.zero.discovery.DiscoveryErrorCode;
import group.zn.zero.discovery.ServiceInstance;
import group.zn.zero.discovery.ServiceQuery;
import java.lang.reflect.Proxy;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;

/** Actual adapter/controlled SDK lifecycle boundaries; not an external Nacos test. @author zn */
class NacosNotificationBudgetTest {
    @Test void olderCallbackConversionCannotOverwriteNewerDeliveredSnapshot() throws Exception {
        var fixture = new Fixture(1, 1000);
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var delivered = new CopyOnWriteArrayList<String>();
        var old = new Instance() {
            private static final long serialVersionUID = 1L;
            @Override public String getInstanceId() { entered.countDown(); await(release); return "old"; }
        };
        old.setIp("127.0.0.1"); old.setPort(1); old.setClusterName("DEFAULT"); old.setHealthy(true);
        old.setEnabled(true); old.setWeight(1); old.setMetadata(Map.of());
        CompletableFuture<Void> conversion = null;
        fixture.adapter.start();
        try {
            fixture.adapter.subscribe(ServiceQuery.of("one"), event -> delivered.add(event.instances().getFirst().instanceId()));
            conversion = async(() -> fixture.callbacks.get("one").onEvent(new NamingEvent("one", "DEFAULT_GROUP", "DEFAULT", List.of(old))));
            await(entered);
            fixture.emit("one", "new");
            assertEquals(List.of("new"), delivered);
            release.countDown(); conversion.get(5, TimeUnit.SECONDS);
            assertEquals(List.of("new"), delivered);
            assertEquals(1, fixture.adapter.coalescedNotifications());
        } finally {
            release.countDown(); if (conversion != null) conversion.get(5, TimeUnit.SECONDS);
            fixture.adapter.stop();
        }
    }

    @Test void slowListenerRetainsLatestSnapshotPerSubscription() throws Exception {
        var fixture = new Fixture(2, 1000);
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var first = new CopyOnWriteArrayList<String>();
        var second = new CopyOnWriteArrayList<String>();
        CompletableFuture<Void> delivery = null;
        fixture.adapter.start();
        try {
            fixture.adapter.subscribe(ServiceQuery.of("first"), event -> {
                first.add(event.instances().getFirst().instanceId());
                entered.countDown(); await(release);
            });
            fixture.adapter.subscribe(ServiceQuery.of("second"), event -> second.add(event.instances().getFirst().instanceId()));
            delivery = async(() -> fixture.emit("first", "initial"));
            await(entered);
            for (int i = 0; i < 4096; i++) fixture.emit("first", "v" + i);
            fixture.emit("second", "other");
            assertEquals(2, fixture.adapter.pendingNotifications());
            assertEquals(2, fixture.adapter.reservedNotifications());
            assertEquals(4095, fixture.adapter.coalescedNotifications());
            release.countDown(); delivery.get(5, TimeUnit.SECONDS);
            assertEquals(List.of("initial", "v4095"), first);
            assertEquals(List.of("other"), second);
            assertEquals(0, fixture.adapter.pendingNotifications());
        } finally {
            release.countDown(); if (delivery != null) delivery.get(5, TimeUnit.SECONDS);
            fixture.adapter.stop();
        }
        assertEquals(0, fixture.adapter.reservedNotifications());
    }

    @Test void capacityRefusesSdkWritesAndRecoversAfterUnsubscribe() {
        var fixture = new Fixture(1, 1000);
        fixture.adapter.start();
        try {
            var subscription = fixture.adapter.subscribe(ServiceQuery.of("one"), event -> { });
            assertEquals(DiscoveryErrorCode.DISCOVERY_OVERLOADED,
                    assertThrows(ZeroException.class, () -> fixture.adapter.register(instance())).errorCode());
            assertEquals(0, fixture.registrations.get());
            assertThrows(ZeroException.class, () -> fixture.adapter.subscribe(ServiceQuery.of("two"), event -> { }));
            assertEquals(1, fixture.subscriptions.get());
            subscription.close();
            fixture.adapter.addListener(event -> assertEquals(DiscoveryErrorCode.DISCOVERY_OVERLOADED,
                    assertThrows(ZeroException.class, () -> fixture.adapter.register(instance())).errorCode()));
            assertThrows(ZeroException.class, () -> fixture.adapter.addListener(event -> { }));
            fixture.adapter.register(instance());
            assertEquals(1, fixture.registrations.get());
            assertEquals(0, fixture.adapter.reservedNotifications());
        } finally { fixture.adapter.stop(); }
    }

    @Test void cancellationRetainsSlotUntilRealCallbackEnds() throws Exception {
        var fixture = new Fixture(1, 1000);
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var calls = new AtomicInteger();
        CompletableFuture<Void> delivery = null;
        fixture.adapter.start();
        try {
            var subscription = fixture.adapter.subscribe(ServiceQuery.of("one"), event -> {
                calls.incrementAndGet(); entered.countDown(); await(release);
            });
            delivery = async(() -> fixture.emit("one", "first"));
            await(entered); fixture.emit("one", "pending"); subscription.close();
            assertEquals(1, fixture.adapter.reservedNotifications());
            assertEquals(0, fixture.adapter.pendingNotifications());
            assertThrows(ZeroException.class, () -> fixture.adapter.subscribe(ServiceQuery.of("two"), event -> { }));
            release.countDown(); delivery.get(5, TimeUnit.SECONDS);
            assertEquals(1, calls.get());
            assertEquals(0, fixture.adapter.reservedNotifications());
            fixture.adapter.subscribe(ServiceQuery.of("two"), event -> { }).close();
        } finally {
            release.countDown(); if (delivery != null) delivery.get(5, TimeUnit.SECONDS);
            fixture.adapter.stop();
        }
    }

    @Test void stopTimeoutRetainsSdkAndForbidsReplacementUntilCallbackEnds() throws Exception {
        var fixture = new Fixture(1, 30);
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        CompletableFuture<Void> delivery = null;
        ZeroException stopFailure = null;
        fixture.adapter.start();
        try {
            fixture.adapter.subscribe(ServiceQuery.of("one"), event -> { entered.countDown(); await(release); });
            delivery = async(() -> fixture.emit("one", "first"));
            await(entered);
            stopFailure = assertThrows(ZeroException.class, fixture.adapter::stop);
            assertEquals(0, fixture.shutdowns.get());
            assertEquals(1, fixture.adapter.reservedNotifications());
            assertThrows(ZeroException.class, fixture.adapter::start);
            release.countDown(); delivery.get(5, TimeUnit.SECONDS);
            assertSame(stopFailure, assertThrows(ZeroException.class, fixture.adapter::stop));
            assertEquals(1, fixture.shutdowns.get());
            assertEquals(0, fixture.adapter.reservedNotifications());
        } finally {
            release.countDown(); if (delivery != null) delivery.get(5, TimeUnit.SECONDS);
            if (stopFailure == null) fixture.adapter.stop();
            else assertSame(stopFailure, assertThrows(ZeroException.class, fixture.adapter::stop));
        }
    }

    @Test void reentrantStopFailsPromptlyWithoutClosingBorrowedSdk() {
        var fixture = new Fixture(1, 30);
        fixture.adapter.start();
        fixture.adapter.subscribe(ServiceQuery.of("one"), event -> assertThrows(ZeroException.class, fixture.adapter::stop));
        fixture.emit("one", "first");
        assertEquals(0, fixture.shutdowns.get());
        assertThrows(ZeroException.class, fixture.adapter::stop);
        assertEquals(1, fixture.shutdowns.get());
    }

    @Test void capacityIsValidatedBeforeClientAndNotForwardedToSdk() {
        for (String value : List.of("0", "-1", "65537", "", "1.5", " 2", "secret")) {
            assertThrows(ZeroException.class, () -> settings(value, 100));
        }
        var settings = settings("7", 100);
        assertEquals(7, settings.notificationCapacity());
        assertFalse(settings.toProperties().containsKey(NacosDiscoveryConfigKeys.NOTIFICATION_CAPACITY));
        assertEquals(1024, NacosDiscoverySettings.of("127.0.0.1:8848").notificationCapacity());
    }

    @Test void failedSubscribeCleanupRetainsCapacityUntilSdkShutdown() {
        var fixture = new Fixture(1, 1000);
        fixture.failSubscriptionCleanup = true;
        fixture.adapter.start();
        try {
            var failure = assertThrows(IllegalStateException.class,
                    () -> fixture.adapter.subscribe(ServiceQuery.of("one"), event -> { }));
            assertEquals(1, failure.getSuppressed().length);
            assertEquals(1, fixture.adapter.reservedNotifications());
            assertEquals(DiscoveryErrorCode.DISCOVERY_OVERLOADED,
                    assertThrows(ZeroException.class, () -> fixture.adapter.subscribe(ServiceQuery.of("two"), event -> { })).errorCode());
            assertEquals(1, fixture.subscriptions.get());
        } finally { fixture.adapter.stop(); }
        assertEquals(0, fixture.adapter.reservedNotifications());
        assertEquals(1, fixture.shutdowns.get());
    }

    @Test void configurationPrecedenceDoesNotHideInvalidOverrides() {
        var source = new java.util.HashMap<String, String>();
        source.put(NacosDiscoveryConfigKeys.SERVER_ADDR, "127.0.0.1:8848");
        java.util.function.Function<String, String> property = key -> key.equals(NacosDiscoveryConfigKeys.NOTIFICATION_CAPACITY) ? "5" : null;
        java.util.function.Function<String, String> environment = key -> key.equals(NacosDiscoveryConfigKeys.ENV_NOTIFICATION_CAPACITY) ? "6" : null;
        source.put(NacosDiscoveryConfigKeys.NOTIFICATION_CAPACITY, "4");
        assertEquals(4, NacosDiscoverySettings.fromConfig(new MapZeroConfig(source), property, environment).notificationCapacity());
        source.remove(NacosDiscoveryConfigKeys.NOTIFICATION_CAPACITY);
        assertEquals(5, NacosDiscoverySettings.fromConfig(new MapZeroConfig(source), property, environment).notificationCapacity());
        assertEquals(6, NacosDiscoverySettings.fromConfig(new MapZeroConfig(source), key -> null, environment).notificationCapacity());
        source.put(NacosDiscoveryConfigKeys.NOTIFICATION_CAPACITY, "0");
        assertThrows(ZeroException.class, () -> NacosDiscoverySettings.fromConfig(new MapZeroConfig(source), property, environment));
    }

    private static NacosDiscoverySettings settings(String capacity, int timeout) {
        return new NacosDiscoverySettings("127.0.0.1:8848", "public", "", "", "", "", "DEFAULT_GROUP", "DEFAULT",
                timeout, false, NacosHealthUpdateMode.REREGISTER, Map.of(NacosDiscoveryConfigKeys.NOTIFICATION_CAPACITY, capacity));
    }

    private static ServiceInstance instance() { return new ServiceInstance("one", "p", "127.0.0.1", 1, true, Map.of()); }

    private static void await(CountDownLatch latch) {
        try { assertTrue(latch.await(5, TimeUnit.SECONDS)); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new AssertionError(failure); }
    }

    private static CompletableFuture<Void> async(Runnable task) {
        var result = new CompletableFuture<Void>();
        Thread.ofPlatform().daemon().start(() -> {
            try { task.run(); result.complete(null); }
            catch (Throwable failure) { result.completeExceptionally(failure); }
        });
        return result;
    }

    private static final class Fixture {
        private final Map<String, EventListener> callbacks = new ConcurrentHashMap<>();
        private final AtomicInteger registrations = new AtomicInteger();
        private final AtomicInteger subscriptions = new AtomicInteger();
        private final AtomicInteger shutdowns = new AtomicInteger();
        private final NacosDiscoveryAdapter adapter;
        private boolean failSubscriptionCleanup;

        Fixture(int capacity, int timeout) {
            var client = (NamingService) Proxy.newProxyInstance(NamingService.class.getClassLoader(),
                    new Class<?>[]{NamingService.class}, (proxy, method, arguments) -> switch (method.getName()) {
                        case "getServerStatus" -> "UP";
                        case "subscribe" -> {
                            callbacks.put((String) arguments[0], (EventListener) arguments[3]); subscriptions.incrementAndGet();
                            if (failSubscriptionCleanup) throw new IllegalStateException("subscribe failed");
                            yield null;
                        }
                        case "unsubscribe" -> {
                            if (failSubscriptionCleanup) throw new IllegalStateException("unsubscribe failed");
                            yield null;
                        }
                        case "getAllInstances", "selectInstances" -> List.of();
                        case "registerInstance" -> { registrations.incrementAndGet(); yield null; }
                        case "shutDown" -> { shutdowns.incrementAndGet(); yield null; }
                        default -> null;
                    });
            adapter = new NacosDiscoveryAdapter(settings(Integer.toString(capacity), timeout), ignored -> client);
        }

        void emit(String service, String id) {
            var instance = new Instance();
            instance.setInstanceId(id); instance.setIp("127.0.0.1"); instance.setPort(1);
            instance.setClusterName("DEFAULT"); instance.setHealthy(true); instance.setEnabled(true);
            instance.setWeight(1); instance.setMetadata(Map.of());
            callbacks.get(service).onEvent(new NamingEvent(service, "DEFAULT_GROUP", "DEFAULT", List.of(instance)));
        }
    }
}
