import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

String serviceDirectCallPolicyJava(Iterable<ServiceCallLink> calls) {
  final entries = [
    for (final call in calls)
      if (call.governance case final policy?)
        'Map.entry(${jsonEncode(call.id)}, new Limits(${policy.maxInFlight ?? 0}, '
            '${policy.rate?.perSecond ?? 0}, ${policy.rate?.burst ?? 0}, '
            '${policy.circuit?.failureThreshold ?? 0}, ${policy.circuit?.openMillis ?? 0}))',
  ];
  return _policy.replaceAll('@LIMITS@', entries.join(',\n            '));
}

const _policy = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ErrorCategory;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.function.LongSupplier;
import java.util.function.Supplier;

/** Actual sender-side admission, owned by one process and directed link. @author zn */
final class ServiceDirectCallPolicy {
    private static final long CREDIT = TimeUnit.SECONDS.toNanos(1);
    private static final Map<String, Limits> DEFINITIONS = Map.ofEntries(
            @LIMITS@);

    record Limits(int maxInFlight, int perSecond, int burst, int failureThreshold, int openMillis) { }
    private record Attempt(long generation, boolean probe) { }

    enum Fault implements ErrorCode {
        IN_FLIGHT("IN-FLIGHT", "relationship actual work limit reached"),
        RATE_LIMITED("RATE-LIMITED", "relationship rate limit reached"),
        CIRCUIT_OPEN("CIRCUIT-OPEN", "relationship circuit is open");

        private final String code;
        private final String message;
        Fault(final String code, final String message) {
            this.code = "ZERO-SERVICE-CALL-" + code;
            this.message = message;
        }
        @Override public ErrorCategory category() { return ErrorCategory.SERVER_CALL; }
        @Override public String code() { return code; }
        @Override public String message() { return message; }
    }

    private final Limits limits;
    private final LongSupplier clock;
    private final long capacity;
    private long credits;
    private long refilledAt;
    private int inFlight;
    private int failures;
    private long generation;
    private long nextProbe;
    private boolean open;
    private boolean probing;

    static Map<String, ServiceDirectCallPolicy> forLinks(final Set<String> outbound) {
        var selected = new LinkedHashMap<String, ServiceDirectCallPolicy>();
        for (var id : outbound) {
            var limits = DEFINITIONS.get(id);
            if (limits != null) selected.put(id, new ServiceDirectCallPolicy(limits, System::nanoTime));
        }
        return Map.copyOf(selected);
    }

    ServiceDirectCallPolicy(final Limits limits, final LongSupplier clock) {
        this.limits = limits;
        this.clock = clock;
        capacity = limits.burst() * CREDIT;
        credits = capacity;
        refilledAt = clock.getAsLong();
    }

    <T> CompletionStage<T> submit(final Supplier<CompletionStage<T>> actual) {
        final Attempt attempt;
        try { attempt = reserve(); }
        catch (ZeroException rejected) { return CompletableFuture.failedStage(rejected); }
        var observed = new CompletableFuture<T>();
        try {
            Objects.requireNonNull(actual.get(), "actual call").whenComplete((value, failure) -> {
                finish(attempt, failure);
                if (failure == null) observed.complete(value);
                else observed.completeExceptionally(failure);
            });
        } catch (RuntimeException | Error failure) {
            finish(attempt, failure);
            observed.completeExceptionally(failure);
        }
        return observed.minimalCompletionStage();
    }

    private synchronized Attempt reserve() {
        long now = clock.getAsLong();
        if (open && (nextProbe - now > 0 || probing)) throw ZeroException.of(Fault.CIRCUIT_OPEN);
        if (limits.maxInFlight() > 0 && inFlight >= limits.maxInFlight()) throw ZeroException.of(Fault.IN_FLIGHT);
        if (limits.perSecond() > 0) takeCredit(now);
        inFlight++;
        if (open) probing = true;
        return new Attempt(generation, open);
    }

    private void takeCredit(final long now) {
        long elapsed = Math.min(now - refilledAt, capacity);
        credits = Math.min(capacity, credits + elapsed * limits.perSecond());
        refilledAt = now;
        if (credits < CREDIT) throw ZeroException.of(Fault.RATE_LIMITED);
        credits -= CREDIT;
    }

    private synchronized void finish(final Attempt attempt, final Throwable failure) {
        inFlight--;
        if (attempt.generation() != generation || limits.failureThreshold() == 0) return;
        if (attempt.probe()) {
            probing = false;
            if (failure == null) {
                failures = 0;
                open = false;
                generation++;
            } else if (transportFailure(failure)) open();
            return;
        }
        if (failure == null) failures = 0;
        else if (transportFailure(failure) && ++failures >= limits.failureThreshold()) open();
    }

    private void open() {
        generation++;
        open = true;
        nextProbe = clock.getAsLong() + TimeUnit.MILLISECONDS.toNanos(limits.openMillis());
    }

    private static boolean transportFailure(final Throwable failure) {
        Throwable current = failure;
        while (current instanceof CompletionException && current.getCause() != null) current = current.getCause();
        return current instanceof ZeroException error
                && (error.errorCode() == RpcErrorCode.TRANSPORT_UNAVAILABLE
                    || error.errorCode() == RpcErrorCode.TRANSIENT_TRANSPORT_FAILURE);
    }
}
''';
