import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

String serviceTcpReadRetriesJava(Iterable<ServiceCallLink> calls) {
  final entries = [
    for (final call in calls)
      if (call.directReadRetry case final policy?)
        'Map.entry(${jsonEncode(call.id)}, new RpcRetryPolicy('
            '${policy.maxAttempts}, ${policy.attemptTimeoutMillis}, '
            '${policy.initialBackoffMillis}, ${policy.maxBackoffMillis}, ${policy.jitterPercent}))',
  ];
  return _retries.replaceAll('@POLICIES@', entries.join(',\n            '));
}

const _retries = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.RpcMode;
import group.zn.zero.rpc.RpcRequest;
import group.zn.zero.rpc.client.RpcRetryExecutor;
import group.zn.zero.rpc.client.RpcRetryPolicy;
import group.zn.zero.rpc.common.RpcResult;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.function.Function;
import java.util.function.LongSupplier;

/** Adapts the shared read retry owner to the typed TCP transport. @author zn */
final class ServiceTcpReadRetries implements AutoCloseable {
    private static final Map<String, RpcRetryPolicy> POLICIES = Map.ofEntries(
            @POLICIES@);
    private final Map<String, RpcRetryExecutor> owners;

    static boolean uses(final String link) { return POLICIES.containsKey(link); }

    ServiceTcpReadRetries(final Set<String> links, final int maximum, final ZeroRuntimeExecutors execution) {
        var configured = new LinkedHashMap<String, RpcRetryExecutor>();
        for (var link : links) {
            var policy = POLICIES.get(link);
            if (policy == null) continue;
            configured.put(link, new RpcRetryExecutor(policy, maximum, execution.remoteIoExecutor(),
                    execution.scheduledExecutor("direct-read-retry")));
        }
        owners = Map.copyOf(configured);
    }

    RpcRetryExecutor owner(final String link) { return owners.get(link); }

    static CompletionStage<JsonObject> execute(final RpcRetryExecutor owner, final ServiceDirectRuntime.Route route,
            final ServiceCallContext parent, final LongSupplier remaining,
            final Function<LongSupplier, CompletionStage<JsonObject>> send) {
        long budget = remaining.getAsLong();
        if (budget <= 0) return CompletableFuture.failedStage(ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT));
        var context = new RpcRequest(route.id(), "direct", route.target(), route.id(), parent.traceId(),
                Instant.now().plusNanos(budget), RpcMode.REQUEST_RESPONSE, new byte[0]);
        return owner.executeReadOnly(context, budget, deadline -> attempt(send, remaining, deadline))
                .thenApply(outcome -> {
                    if (outcome.success()) return outcome.result();
                    throw ZeroException.of(outcome.errorCode());
                });
    }

    private static CompletionStage<RpcResult<JsonObject>> attempt(
            final Function<LongSupplier, CompletionStage<JsonObject>> send,
            final LongSupplier remaining, final Instant deadline) {
        long started = System.nanoTime();
        long budget = Duration.between(Instant.now(), deadline).toNanos();
        LongSupplier attempt = () -> Math.min(remaining.getAsLong(), budget - (System.nanoTime() - started));
        if (attempt.getAsLong() <= 0) {
            return CompletableFuture.completedStage(RpcResult.failure(RpcErrorCode.REQUEST_TIMEOUT, ""));
        }
        try {
            return send.apply(attempt).handle(ServiceTcpReadRetries::outcome);
        } catch (RuntimeException failure) {
            return CompletableFuture.completedStage(outcome(null, failure));
        }
    }

    private static RpcResult<JsonObject> outcome(final JsonObject value, final Throwable failure) {
        if (failure == null) return RpcResult.success(value);
        Throwable current = failure;
        while (current instanceof CompletionException && current.getCause() != null) current = current.getCause();
        return current instanceof ZeroException zero ? RpcResult.failure(zero.errorCode(), "")
                : RpcResult.failure(RpcErrorCode.INVOCATION_FAILED, "");
    }

    @Override public void close() { owners.values().forEach(RpcRetryExecutor::close); }
}
''';
