package group.zn.zero.ownership.prototype;

import group.zn.zero.core.error.SystemErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.OwnershipLease;
import group.zn.zero.ownership.OwnershipResource;
import group.zn.zero.ownership.ProcessIncarnation;
import group.zn.zero.ownership.StateVersion;
import group.zn.zero.ownership.rpc.OwnedStateCommand;
import group.zn.zero.ownership.rpc.OwnerRpcCodec;
import group.zn.zero.ownership.rpc.OwnerRpcEnvelope;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.kafka.KafkaRpcAdapter;
import group.zn.zero.rpc.kafka.KafkaRpcConsumerExecution;
import group.zn.zero.rpc.observer.RpcTransportObserver;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import group.zn.zero.security.SecurityContext;
import group.zn.zero.security.SecurityMetadataAssertion;
import group.zn.zero.security.SecurityMetadataSnapshot;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;

/** 外部验收专用：保留显式旧快照/错误身份，通过真实 Kafka 投递。生产工程不包含。 @author zn */
public final class OwnerTransportProbe {
    private OwnerTransportProbe() { }

    /**
     * 先输出受控 reply topic，再等 stdin 继续；便于制造真实 ACL 丢回执和租约失效。
     * @param args discovery probe requestId version value。
     * @throws Exception 准备或清理失败；测试进程应失败。
     */
    public static void main(final String[] args) throws Exception {
        if (args.length != 5) throw new IllegalArgumentException("mode probe request version value");
        var config = OwnerPrototypeSettings.load(Path.of(System.getenv("ZERO_OWNER_CONFIG_FILE")), args[0]);
        var database = new OwnerPrototypeDatabase(config);
        var security = new OwnerPrototypeSecurity(config);
        String boot = UUID.randomUUID().toString().replace("-", "");
        var settings = OwnerPrototypeKafka.settings(config, boot);
        OwnerPrototypeKafka.prepare(config, List.of(settings.replyTopic()));
        try (var executors = ZeroRuntimeExecutors.remoteIo("owner-probe", Duration.ofSeconds(10));
                var adapter = new KafkaRpcAdapter(settings, RpcTransportObserver.noop(),
                    KafkaRpcConsumerExecution.partitionOrdered(executors.remoteIoExecutor()), executors.scheduledExecutor("rpc"))) {
            var request = request(config, database, security, settings.replyTopic(), args);
            System.out.println("PROBE_READY reply=" + settings.replyTopic());
            var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
            if (!"send".equals(input.readLine())) throw new IllegalArgumentException("expected send");
            // 刷新调用 deadline，但保持已捕获 owner token，用于确定性接收前切主。
            var sending = new RpcRequest(request.correlationId(), request.replyTopic(), request.serviceName(),
                    request.methodName(), request.traceId(), Instant.now().plusSeconds(10), request.mode(),
                    request.topic(), request.group(), request.partitionKey(), request.securityMetadata(), request.payload());
            try {
                var response = adapter.request(sending).toCompletableFuture().get(30, TimeUnit.SECONDS);
                System.out.println("PROBE_RESULT " + response.errorCode().code());
                if (response.errorCode().code().equals(SystemErrorCode.OK.code())) {
                    var result = OwnerRpcCodec.decodeResult(response.payload());
                    System.out.println("PROBE_COMMITTED version=" + result.newVersion().value() + " replayed=" + result.replayed());
                }
            } catch (ExecutionException failure) {
                Throwable cause = failure.getCause();
                if (cause instanceof ZeroException zero) System.out.println("PROBE_FAILED " + zero.code());
                else throw failure;
            }
        }
    }

    private static RpcRequest request(final OwnerPrototypeSettings config, final OwnerPrototypeDatabase database,
            final OwnerPrototypeSecurity security, final String reply, final String[] args) {
        var resource = config.resource();
        var route = database.routes.resolve(resource).orElseThrow();
        var lease = new OwnershipLease(resource, route.owner(), route.epoch(), route.expiresAt());
        String topic = route.endpoint();
        if (args[1].equals("wrong-owner")) {
            topic = database.routes.resolve(new OwnershipResource(resource.resourceType(), "two", resource.generation()))
                    .orElseThrow().endpoint();
        } else if (args[1].equals("old-incarnation")) {
            lease = new OwnershipLease(resource, new ProcessIncarnation(route.owner().processId(), "old-incarnation"),
                    lease.epoch(), lease.expiresAt());
        } else if (args[1].equals("old-epoch")) {
            lease = new OwnershipLease(resource, route.owner(), lease.epoch() - 1, lease.expiresAt());
        } else if (args[1].equals("wrong-generation")) {
            resource = new OwnershipResource(resource.resourceType(), resource.resourceId(), resource.generation() + 1);
            lease = new OwnershipLease(resource, route.owner(), lease.epoch(), lease.expiresAt());
        }
        var command = new OwnedStateCommand(resource, args[2], new StateVersion(Long.parseLong(args[3])), args[4]);
        String trace = UUID.randomUUID().toString();
        return new RpcRequest(trace, reply, "zero.owned-state", "commit", trace, Instant.now().plusSeconds(10),
                RpcMode.REQUEST_RESPONSE, topic, "unused-by-producer", resource.resourceId(),
                identity(security, args[1], trace), OwnerRpcCodec.encode(new OwnerRpcEnvelope(lease, command)));
    }

    private static SecurityMetadataSnapshot identity(final OwnerPrototypeSecurity security, final String mode, final String trace) {
        if (mode.equals("unsigned")) return null;
        var context = security.context(trace);
        if (mode.equals("wrong-permission") || mode.equals("wrong-subject")) {
            context = new SecurityContext(mode.equals("wrong-subject") ? "untrusted" : context.subject(),
                    context.authenticatedAt(), context.expiresAt(), "kafka", "local", "local", trace, trace,
                    mode.equals("wrong-permission") ? Set.of() : Set.of("prototype.owner#commit"), Map.of());
        }
        var assertion = mode.equals("wrong-signature") ? SecurityMetadataAssertion.digest(new byte[32]) : security.assertion();
        return SecurityMetadataAssertion.signed(context, "ownership-rpc", assertion);
    }
}
