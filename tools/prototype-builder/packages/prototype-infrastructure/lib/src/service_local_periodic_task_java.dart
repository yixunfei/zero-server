import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceLocalPeriodicTaskRuntimeJava(
    List<LocalPeriodicTaskModulePlan> tasks) {
  final quartz = tasks.any((task) => task.quartz);
  return _runtime.replaceFirst(
        '@SPECS@',
        tasks
            .map((task) =>
                'new Spec(${jsonEncode(task.spec.id)}, ${jsonEncode(task.spec.ownerRef)}${quartz ? ', ${task.quartz}' : ''})')
            .join(',\n        '))
      .replaceAll('@SPEC_QUARTZ@', quartz ? ', boolean quartz' : '')
      .replaceAll('@PREPARED_QUARTZ@', quartz ? ', org.quartz.CronScheduleBuilder cron' : '')
      .replaceAll('@SELECTED_OWNERS@', quartz
          ? 'var selectedOwners = selected.stream().map(ServiceSpec::id).collect(java.util.stream.Collectors.toUnmodifiableSet());\n        '
          : '')
      .replaceAll('@PREPARE_QUARTZ@', quartz ? _prepareQuartz : '')
      .replaceAll('@NULL_QUARTZ@', quartz ? ', null' : '')
      .replaceAll('@FIELD_QUARTZ@', quartz ? 'private volatile ServiceQuartzTask quartz;\n        ' : '')
      .replaceAll('@COUNT_QUARTZ@', quartz ? 'if (quartz != null) return quartz.failureCount();\n            ' : '')
      .replaceAll('@START_QUARTZ@', quartz ? _startQuartz : '')
      .replaceAll('@CLOSE_QUARTZ@', quartz ? _closeQuartz : '')
      .replaceAll('@FINISH_QUARTZ@', quartz ? _finishQuartz : '')
      .replaceAll('@FAIL_QUARTZ@', quartz ? ' && quartz == null' : '');
}

const _prepareQuartz = r'''if (spec.quartz()) {
                if (selectedOwners.contains(spec.owner())) {
                    String prefix = spec.id() + ".runtime.maintenance.quartz.";
                    var cron = ServiceQuartzTask.schedule(settings.number(prefix + "hour"),
                            settings.number(prefix + "minute"), settings.number(prefix + "second"));
                    result.add(new Prepared(spec.id(), spec.owner(), null, settings.number(prefix + "drainMillis"), cron));
                }
                continue;
            }
            ''';

const _startQuartz = r'''if (config.cron() != null) {
                    var created = new ServiceQuartzTask(config.id(), config.cron(), execution.remoteIoExecutor(), ready, action);
                    release = new CloseSequence(CloseSequence.once(execution));
                    quartz = created;
                    created.start();
                    return;
                }
                ''';

const _closeQuartz = r'''var scheduled = quartz;
            if (scheduled != null) {
                scheduled.quiesce().whenComplete((ignored, failure) ->
                        Thread.ofVirtual().name("quartz-" + config.id() + "-cleanup").start(() -> finishQuartz(failure)));
                return;
            }
            ''';

const _finishQuartz = r'''private void finishQuartz(final Throwable failure) {
            if (failure == null) {
                finishClose();
                return;
            }
            try { release.close(); }
            catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
            closed.completeExceptionally(failure);
        }

        ''';

const servicePeriodicTaskJava = r'''package group.zn.zero.prototype;

import java.util.concurrent.CompletionStage;
import java.util.function.Supplier;

/** Borrowed maintenance module. Startup and shutdown belong to the service application. @author zn */
public interface ServicePeriodicTask {
    /** Binds the owner action once during service factory execution. */
    void bind(Supplier<? extends CompletionStage<?>> action);

    /** Number of failed action stages or invocations in this module. */
    long failureCount();
}
''';

const _runtime = r'''package group.zn.zero.prototype;

import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.PeriodicAsyncTask;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.time.Duration;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.Supplier;

/** Creates resources only for selected local tasks with a user binding. @author zn */
final class ServiceLocalPeriodicTaskRuntime implements AutoCloseable {
    private static final List<Spec> SPECS = List.of(
        @SPECS@);

    private record Spec(String id, String owner@SPEC_QUARTZ@) { }
    record Prepared(String id, String owner, Duration interval, int drainMillis@PREPARED_QUARTZ@) { }

    private final Map<String, Map<String, ServicePeriodicTask>> byOwner = new LinkedHashMap<>();
    private final AtomicBoolean ready = new AtomicBoolean();
    private final List<Owner> owners;
    private final CloseSequence stopping;
    private final CloseSequence closing;

    static List<Prepared> prepare(final List<ServiceSpec> selected, final ServiceSettings settings) {
        var local = selected.stream().filter(spec -> !spec.remote()).map(ServiceSpec::id)
                .collect(java.util.stream.Collectors.toUnmodifiableSet());
        @SELECTED_OWNERS@var result = new ArrayList<Prepared>();
        for (var spec : SPECS) {
            @PREPARE_QUARTZ@if (!local.contains(spec.owner())) continue;
            String prefix = spec.id() + ".runtime.maintenance.periodic.";
            result.add(new Prepared(spec.id(), spec.owner(), Duration.ofMillis(settings.number(prefix + "intervalMillis")),
                    settings.number(prefix + "drainMillis")@NULL_QUARTZ@));
        }
        return List.copyOf(result);
    }

    ServiceLocalPeriodicTaskRuntime(final List<Prepared> prepared) {
        var owned = new ArrayList<Owner>();
        for (var config : prepared) {
            var owner = new Owner(config);
            owned.add(owner);
            byOwner.computeIfAbsent(config.owner(), ignored -> new LinkedHashMap<>()).put(config.id(), owner);
        }
        owners = List.copyOf(owned);
        var stopActions = new ArrayList<CloseSequence.Action>();
        var closeActions = new ArrayList<CloseSequence.Action>();
        closeActions.add(CloseSequence.once(this::stop));
        for (var owner : owners.reversed()) {
            stopActions.add(CloseSequence.once(owner::quiesce));
            closeActions.add(CloseSequence.once(owner::awaitClose));
        }
        stopping = new CloseSequence(stopActions.toArray(CloseSequence.Action[]::new));
        closing = new CloseSequence(closeActions.toArray(CloseSequence.Action[]::new));
    }

    Map<String, ServicePeriodicTask> forService(final String id) {
        return Map.copyOf(byOwner.getOrDefault(id, Map.of()));
    }

    void start() {
        for (var owner : owners) owner.start(ready);
        ready.set(true);
    }

    void stop() {
        ready.set(false);
        stopping.close();
    }

    @Override public void close() { closing.close(); }

    private static final class Owner implements ServicePeriodicTask {
        private final Prepared config;
        private final CompletableFuture<Void> closed = new CompletableFuture<>();
        private boolean sealed;
        private Supplier<? extends CompletionStage<?>> binding;
        private volatile PeriodicAsyncTask task;
        @FIELD_QUARTZ@private CloseSequence release;
        private long closeDeadline;
        private long finishedAt;

        Owner(final Prepared config) { this.config = config; }

        @Override public synchronized void bind(final Supplier<? extends CompletionStage<?>> action) {
            if (sealed || binding != null) throw new IllegalStateException("periodic task binding already sealed for " + config.id());
            binding = Objects.requireNonNull(action, "periodic task action");
        }

        @Override public long failureCount() {
            @COUNT_QUARTZ@var current = task;
            return current == null ? 0 : current.failureCount();
        }

        synchronized void start(final AtomicBoolean ready) {
            sealed = true;
            var action = binding;
            if (action == null) return;
            var execution = ZeroRuntimeExecutors.remoteIo("periodic-" + config.id(), Duration.ofMillis(config.drainMillis()));
            try {
                @START_QUARTZ@var created = new PeriodicAsyncTask(execution, config.id(), config.interval(),
                        () -> ready.get() ? action.get() : CompletableFuture.completedFuture(null));
                release = new CloseSequence(CloseSequence.once(created::stop), CloseSequence.once(execution));
                task = created;
                created.start();
            } catch (RuntimeException | Error failure) {
                if (task == null@FAIL_QUARTZ@) {
                    try { execution.close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
                }
                throw failure;
            }
        }

        void quiesce() {
            synchronized (this) { sealed = true; }
            closeDeadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(config.drainMillis());
            @CLOSE_QUARTZ@var current = task;
            if (current == null) { completeClose(); return; }
            current.quiesce().thenRun(() -> Thread.ofVirtual().name("periodic-" + config.id() + "-cleanup").start(this::finishClose));
        }

        @FINISH_QUARTZ@private void finishClose() {
            try { release.close(); completeClose(); }
            catch (RuntimeException | Error failure) { closed.completeExceptionally(failure); }
        }

        private void completeClose() {
            finishedAt = System.nanoTime();
            closed.complete(null);
        }

        void awaitClose() {
            try {
                closed.get(Math.max(0, closeDeadline - System.nanoTime()), TimeUnit.NANOSECONDS);
                if (finishedAt - closeDeadline > 0) throw new TimeoutException();
            }
            catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException("periodic task drain interrupted for " + config.id());
            } catch (TimeoutException failure) {
                throw new IllegalStateException("periodic task drain budget elapsed for " + config.id());
            } catch (ExecutionException failure) {
                throw new IllegalStateException("periodic task resource shutdown failed for " + config.id(), failure.getCause());
            }
        }
    }
}
''';
