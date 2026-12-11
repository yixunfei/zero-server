/// 仅生成已声明状态调用的只读provider装配；线程与实际在途由远程调用根拥有。
String serviceStateQueriesJava({required bool scoped}) =>
    _stateQueriesJava.replaceAll(
        '@DOMAIN_RESOURCE@',
        scoped
            ? 'domain.resource()'
            : 'new OwnershipResource("service-state", domain.id(), domain.generation())');

const _stateQueriesJava = r'''package group.zn.zero.prototype;

import com.zaxxer.hikari.HikariDataSource;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;
import group.zn.zero.data.postgresql.PostgresqlPool;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.OwnedStateService;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.postgresql.OwnedStatePayloadCodec;
import group.zn.zero.ownership.postgresql.PostgresqlFencedStateStore;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipDatabase;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipRouter;
import group.zn.zero.ownership.postgresql.PostgresqlOwnershipStore;
import group.zn.zero.ownership.rpc.OwnerRpcRouteResolver;
import group.zn.zero.ownership.rpc.StaticOwnerRpcRoutes;
import group.zn.zero.rpc.discovery.RpcServiceQuery;
import java.io.IOException;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Optional;
import java.util.Set;

/**
 * 调用方只读路由/原收据资源；不取得租约、不初始化schema、不启动后台执行器。
 * 同步查询只能在远程根的有界实际工作范围内使用；外层停止/排空后再关闭本资源。
 * @author zn
 */
final class ServiceStateQueries implements AutoCloseable {
    record Key(String source, String target) { }
    record Prepared(PostgresqlDriverSettings driver, int connections, int timeoutMillis, OwnedStateService.Limits limits) { }
    private final Map<Key, Reader> readers = new LinkedHashMap<>();
    private boolean closed;
    private Throwable closeFailure;

    /** 所选调用方的全部材料在资源前验证；同一目标的多个域共用一个池。 */
    static Map<Key, Prepared> prepare(final List<ServiceSpec> selected, final ServiceSettings settings) throws IOException {
        var result = new LinkedHashMap<Key, Prepared>();
        var ids = selected.stream().map(ServiceSpec::id).collect(java.util.stream.Collectors.toSet());
        for (var link : ServiceCallRuntime.links()) {
            if (!link.remote() || link.stateDomainRef() == null || !ids.contains(link.source())) continue;
            var key = new Key(link.source(), link.target());
            if (result.containsKey(key)) continue;
            domain(link);
            var driver = ServiceStateRuntime.driver(settings.text(link.source() + ".stateQuery." + link.target() + ".credentialsFile"));
            String prefix = link.source() + ".runtime.stateQuery.";
            int connections = settings.number(prefix + "maxConnections"), timeout = settings.number(prefix + "databaseTimeoutMillis");
            PostgresqlPool.validateBounded(driver, connections, Duration.ofMillis(timeout));
            String limits = link.target() + ".runtime.state.";
            result.put(key, new Prepared(driver, connections, timeout, new OwnedStateService.Limits(
                    settings.number(limits + "inputBytes"), settings.number(limits + "stateBytes"), settings.number(limits + "responseBytes"))));
        }
        return Map.copyOf(result);
    }

    /** 惰性只读池；首条真实查询证明通信/权限，不能将构造成功当成provider就绪。 */
    ServiceStateQueries(final Map<Key, Prepared> prepared) {
        try {
            for (var entry : prepared.entrySet()) {
                var config = entry.getValue();
                var pool = PostgresqlPool.createBounded(config.driver(), config.connections(), Duration.ofMillis(config.timeoutMillis()));
                // 在第一次借用连接之前设置；身份仍必须使用仅SELECT的专用账号，不能靠此标记代替授权。
                try {
                    pool.setReadOnly(true);
                    readers.put(entry.getKey(), new Reader(entry.getKey(), config, pool));
                }
                catch (RuntimeException | Error failure) {
                    try { pool.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
                    throw failure;
                }
            }
        } catch (RuntimeException | Error failure) {
            try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    /** 一次权威定位；前后检查原期限，不缓存、不重试、不切换到其他实例。 */
    OwnerRpcRouteResolver.Target resolve(final ServiceCallRuntime.Link link, final ServiceCallContext context) {
        context.requireRemaining();
        var resource = resource(domain(link));
        var result = reader(link).routes.resolve(resource);
        context.requireRemaining(); return result;
    }

    /** 未知结果恢复独立于活owner；只返回匹配原主体/操作/版本/输入的收据或UNOBSERVED。 */
    Optional<CommitResult<String>> lookup(final ServiceCallRuntime.Link link, final OwnedStateService.Intent intent,
            final ServiceCallContext context) {
        context.requireRemaining();
        var domain = domain(link); var reader = reader(link);
        var result = reader.receipts.get(domain.id()).lookup(intent);
        context.requireRemaining(); return result;
    }

    private synchronized Reader reader(final ServiceCallRuntime.Link link) {
        if (closed) throw new IllegalStateException("state queries closed");
        var reader = readers.get(new Key(link.source(), link.target()));
        if (reader == null) throw new IllegalArgumentException("state query source not selected");
        return reader;
    }

    private static ServiceStateRuntime.Domain domain(final ServiceCallRuntime.Link link) {
        if (!link.remote() || link.stateDomainRef() == null) throw new IllegalArgumentException("state query link is not bound");
        return ServiceStateRuntime.DOMAINS.stream().filter(value -> value.id().equals(link.stateDomainRef())
                && value.owner().equals(link.target())).findFirst().orElseThrow(
                        () -> new IllegalArgumentException("state query target differs from domain owner"));
    }
    private static OwnershipResource resource(final ServiceStateRuntime.Domain domain) {
        return @DOMAIN_RESOURCE@;
    }

    /** 调用根先停止并排空真实工作；本方法不以关闭连接伪装远端提交未执行。 */
    @Override public synchronized void close() {
        if (closed) {
            if (closeFailure != null) throw new IllegalStateException("previous state query close failed", closeFailure);
            return;
        }
        closed = true; Throwable failure = null;
        for (var reader : new ArrayList<>(readers.values()).reversed()) {
            try { reader.pool.close(); }
            catch (RuntimeException | Error cause) { if (failure == null) failure = cause; else failure.addSuppressed(cause); }
        }
        closeFailure = failure;
        if (failure instanceof Error error) throw error;
        if (failure instanceof RuntimeException exception) throw exception;
    }

    /** 私有只读句柄；不向业务扩展暴露可取得租约/写入的provider。 */
    private static final class Reader {
        private final HikariDataSource pool;
        private final OwnerRpcRouteResolver routes;
        private final Map<String, OwnedStateService> receipts = new LinkedHashMap<>();
        Reader(final Key key, final Prepared config, final HikariDataSource pool) {
            this.pool = pool;
            var database = PostgresqlOwnershipDatabase.existingSchema(pool, config.driver().tableName());
            var process = ServiceProcesses.ASSIGNMENTS.entrySet().stream().filter(value -> value.getValue().contains(key.target()))
                    .map(Map.Entry::getKey).toList();
            if (process.size() != 1) throw new IllegalArgumentException("state query requires one declared target process");
            routes = StaticOwnerRpcRoutes.forService(new PostgresqlOwnershipRouter(database),
                    RpcServiceQuery.of(key.target(), 1).withTransport("kafka").withGroupName(ServiceRemoteRuntime.NAMESPACE),
                    ServiceRemoteRuntime.NAMESPACE, Set.of(process.getFirst()));
            var store = new PostgresqlFencedStateStore<>(database, new OwnedStatePayloadCodec(config.limits()));
            // lookup不使用process/owners，也不执行Mutation；真实数据库账号禁止任何写入/DDL。
            var owners = new PostgresqlOwnershipStore(database);
            for (var domain : ServiceStateRuntime.DOMAINS) if (domain.owner().equals(key.target())) {
                receipts.put(domain.id(), new OwnedStateService(resource(domain),
                        new ProcessIncarnation("receipt-query", "read-only"), owners, store, config.limits()));
            }
        }
    }
}
''';
