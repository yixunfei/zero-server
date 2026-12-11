import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceLocalActorRuntimeJava(List<LocalActorModulePlan> actors,
        {bool online = false}) =>
    _runtime.replaceFirst('@OWNER_FILTER@', online ? '' : '.filter(spec -> !spec.remote())')
        .replaceFirst('@SPECS@', actors.map((actor) =>
        'new Spec(${jsonEncode(actor.spec.id)}, ${jsonEncode(actor.spec.ownerRef)})')
        .join(',\n        '));

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.actor.ActorMessage;
import group.zn.zero.actor.error.ActorErrorCode;
import group.zn.zero.actor.handler.ActorHandler;
import group.zn.zero.actor.scheduler.ActorScheduler;
import group.zn.zero.actor.scheduler.ActorSchedulerConfig;
import group.zn.zero.actor.scheduler.ActorSubscription;
import group.zn.zero.actor.scheduler.ExecutorActorScheduler;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ScheduledThreadPoolExecutor;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;

/** Owns selected local execution domains and lends their schedulers to their services. @author zn */
final class ServiceLocalActorRuntime implements AutoCloseable {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);

    private record Spec(String id, String owner) { }
    record Prepared(String id, String owner, int threads, ActorSchedulerConfig budgets, int drainMillis) { }

    private final Map<String, Map<String, ActorScheduler>> byOwner = new LinkedHashMap<>();
    private final CloseSequence closing;

    static List<Prepared> prepare(final List<ServiceSpec> selected, final ServiceSettings settings) {
        var owners = selected.stream()@OWNER_FILTER@.map(ServiceSpec::id)
                .collect(java.util.stream.Collectors.toUnmodifiableSet());
        var result = new ArrayList<Prepared>();
        for (var spec : SPECS) {
            if (!owners.contains(spec.owner())) continue;
            String prefix = spec.id() + ".runtime.execution.actor.";
            int lane = settings.number(prefix + "maxPendingPerLane");
            int total = settings.number(prefix + "maxPendingTotal");
            if (lane > total) throw new IllegalArgumentException("local actor lane budget exceeds total for " + spec.id());
            var budgets = new ActorSchedulerConfig(lane, total, settings.number(prefix + "maxMessagesPerDrain"),
                    Duration.ofMillis(settings.number(prefix + "executionTimeoutMillis")));
            result.add(new Prepared(spec.id(), spec.owner(), settings.number(prefix + "threads"),
                    budgets, settings.number(prefix + "drainMillis")));
        }
        return List.copyOf(result);
    }

    ServiceLocalActorRuntime(final List<Prepared> prepared) {
        var owned = new ArrayList<Owner>();
        try {
            for (var config : prepared) {
                var actor = new Owner(config);
                owned.add(actor);
                byOwner.computeIfAbsent(config.owner(), ignored -> new LinkedHashMap<>()).put(config.id(), actor.borrowed);
            }
        } catch (RuntimeException | Error failure) {
            try { closeAll(owned).close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
        closing = closeAll(owned);
    }

    Map<String, ActorScheduler> forService(final String id) {
        return Map.copyOf(byOwner.getOrDefault(id, Map.of()));
    }

    private static CloseSequence closeAll(final List<Owner> owned) {
        var actions = new ArrayList<CloseSequence.Action>();
        for (var owner : owned.reversed()) actions.add(CloseSequence.once(owner::startDrain));
        for (var owner : owned.reversed()) actions.add(CloseSequence.once(owner));
        return new CloseSequence(actions.toArray(CloseSequence.Action[]::new));
    }

    @Override public void close() { closing.close(); }

    private static final class Owner implements AutoCloseable {
        private final Prepared config;
        private final ExecutorActorScheduler scheduler;
        private final CloseSequence release;
        private final CompletableFuture<Void> drained = new CompletableFuture<>();
        private final Object registration = new Object();
        private volatile boolean stopping;

        private final ActorScheduler borrowed = new ActorScheduler() {
            @Override public ActorSubscription register(final Class<?> type, final ActorHandler handler) {
                synchronized (registration) {
                    if (stopping) throw ZeroException.of(ActorErrorCode.SCHEDULER_CLOSED);
                    return scheduler.register(type, handler);
                }
            }
            @Override public CompletionStage<Void> dispatch(final ActorMessage message) {
                if (stopping) return CompletableFuture.failedStage(ZeroException.of(ActorErrorCode.SCHEDULER_CLOSED));
                return scheduler.dispatch(message);
            }
        };

        Owner(final Prepared config) {
            this.config = config;
            String prefix = "local-actor-" + config.id();
            var workers = new ThreadPoolExecutor(config.threads(), config.threads(), 0, TimeUnit.MILLISECONDS,
                    new ArrayBlockingQueue<>(config.budgets().maxPendingTotal()),
                    Thread.ofPlatform().daemon().name(prefix + "-worker-", 0).factory());
            try {
                var timer = new ScheduledThreadPoolExecutor(1, Thread.ofPlatform().daemon().name(prefix + "-timer-", 0).factory());
                timer.setRemoveOnCancelPolicy(true);
                timer.setExecuteExistingDelayedTasksAfterShutdownPolicy(false);
                release = new CloseSequence(CloseSequence.once(timer::shutdown), CloseSequence.once(workers::shutdown));
                try {
                    scheduler = new ExecutorActorScheduler(workers, config.budgets(), timer, config.budgets().executionTimeout());
                } catch (RuntimeException | Error failure) {
                    try { release.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
                    throw failure;
                }
            } catch (RuntimeException | Error failure) {
                workers.shutdown();
                throw failure;
            }
        }

        @Override public void close() {
            startDrain();
            try { drained.get(config.drainMillis(), TimeUnit.MILLISECONDS); }
            catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException("local actor drain interrupted for " + config.id());
            } catch (TimeoutException failure) {
                throw new IllegalStateException("local actor drain budget elapsed for " + config.id());
            } catch (ExecutionException failure) {
                throw new IllegalStateException("local actor resource shutdown failed for " + config.id(), failure.getCause());
            }
        }

        private void startDrain() {
            synchronized (registration) {
                if (stopping) return;
                stopping = true;
            }
            scheduler.closeAndDrain().thenRun(release::close).whenComplete((ignored, failure) -> {
                if (failure == null) drained.complete(null);
                else drained.completeExceptionally(failure);
            });
        }
    }
}
''';
