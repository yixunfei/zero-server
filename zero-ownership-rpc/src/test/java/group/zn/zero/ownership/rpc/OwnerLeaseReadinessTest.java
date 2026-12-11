package group.zn.zero.ownership.rpc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.OwnershipRoute;
import group.zn.zero.ownership.OwnershipRouter;
import java.time.Duration;
import java.time.Instant;
import java.util.Optional;
import java.util.concurrent.atomic.AtomicBoolean;
import org.junit.jupiter.api.Test;

/** 就绪发布与租约恢复分离；模拟provider失败，不将这些契约测试称为跨进程验收。 @author zn */
class OwnerLeaseReadinessTest {
    /** 准备和续约不可使未装配的业务变成可路由目标。 */
    @Test void prepareAndRenewRemainInvisibleUntilPublished() {
        var f = unused();
        try (var session = session(f, f.routes, () -> { })) {
            assertTrue(session.prepare(false).isEmpty());
            assertTrue(f.owners.current(f.resource, Instant.now()).isPresent());
            assertTrue(f.routes.resolve(f.resource).isEmpty());
            assertThrows(IllegalStateException.class, session::currentLease);
            session.renew();
            assertTrue(f.routes.resolve(f.resource).isEmpty());
            assertThrows(IllegalStateException.class, () -> session.prepare(false));
            session.publish();
            assertEquals(session.currentLease().owner(), f.routes.resolve(f.resource).orElseThrow().owner());
            assertThrows(IllegalStateException.class, session::publish);
            session.renew();
            assertEquals(session.currentLease().expiresAt(), f.routes.resolve(f.resource).orElseThrow().expiresAt());
        }
        assertTrue(f.routes.resolve(f.resource).isEmpty());
        assertTrue(f.owners.current(f.resource, Instant.now()).isEmpty());
    }

    /** 业务装配失败关闭准备期租约，不能遗留有效owner阻塞下一次显式启动。 */
    @Test void closingPreparedSessionReleasesWithoutPublishing() {
        var f = unused();
        var stopped = new AtomicBoolean();
        var session = session(f, f.routes, () -> stopped.set(true));
        assertThrows(IllegalStateException.class, session::publish);
        session.prepare(false); session.close();
        assertTrue(stopped.get());
        assertTrue(f.routes.resolve(f.resource).isEmpty());
        assertTrue(f.owners.current(f.resource, Instant.now()).isEmpty());
        assertThrows(IllegalStateException.class, session::publish);
        assertThrows(IllegalStateException.class, session::renew);
        try (var next = session(f, f.routes, () -> { })) { next.start(false); }
    }

    /** 准备后失租必须拒绝发布；本地“已恢复”不能作为仍有效的证明。 */
    @Test void ownershipLostBeforePublishStopsAdmission() {
        var f = unused();
        var stopped = new AtomicBoolean();
        try (var session = session(f, f.routes, () -> stopped.set(true))) {
            session.prepare(false);
            f.owners.release(f.owners.current(f.resource, Instant.now()).orElseThrow());
            assertThrows(OwnershipException.class, session::publish);
            assertTrue(stopped.get());
            assertTrue(f.routes.resolve(f.resource).isEmpty());
            assertThrows(IllegalStateException.class, session::currentLease);
            assertThrows(IllegalStateException.class, () -> session.prepare(true));
        }
    }

    /** 发布已落地但响应故障仍精确清理，不能继续服务或悄悄重发发布。 */
    @Test void unknownPublicationRollsBackExactRouteAndLease() {
        var f = unused();
        var stopped = new AtomicBoolean();
        var failure = new IllegalStateException("publication response lost");
        OwnershipRouter router = new OwnershipRouter() {
            @Override public Optional<OwnershipRoute> resolve(final OwnershipResource resource) { return f.routes.resolve(resource); }
            @Override public OwnershipRoute publish(final OwnershipLease lease, final String endpoint) {
                f.routes.publish(lease, endpoint); throw failure;
            }
            @Override public boolean withdraw(final OwnershipLease lease) { return f.routes.withdraw(lease); }
        };
        try (var session = session(f, router, () -> stopped.set(true))) {
            session.prepare(false); assertFalse(stopped.get());
            assertEquals(failure, assertThrows(IllegalStateException.class, session::publish));
            assertTrue(stopped.get());
            assertTrue(f.routes.resolve(f.resource).isEmpty());
            assertTrue(f.owners.current(f.resource, Instant.now()).isEmpty());
            assertThrows(IllegalStateException.class, session::publish);
        }
    }

    private static OwnerRpcFixture unused() {
        var fixture = new OwnerRpcFixture();
        fixture.owners.release(fixture.lease); fixture.routes.withdraw(fixture.lease);
        return fixture;
    }

    private static OwnerLeaseSession<String> session(final OwnerRpcFixture fixture,
            final OwnershipRouter routes, final Runnable stopped) {
        return new OwnerLeaseSession<>(fixture.owners, routes, fixture.states, fixture.resource,
                fixture.process, "topic-ready", Duration.ofMinutes(1), stopped);
    }
}
