import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_message_java.dart';

String serviceMessageAssemblyTestJava(List<ServiceMessagePlan> routes) {
  final route = routes.where((route) => route.targetModuleRef != null).firstOrNull ??
      routes.firstWhere((route) => !route.subscription);
  final additional = {
    for (final message in routes) ...[message.source.id, message.target.id],
  }..removeAll([route.source.id, route.target.id]);
  final sample = route.contract.payload
      .map((field) => switch (field.type) {
            OperationFieldType.text => jsonEncode('measurement'),
            OperationFieldType.integer => '-17L',
            OperationFieldType.boolean => 'true',
          })
      .join(', ');
  return _test
      .replaceFirst('@REGISTER_RECEIVER@', route.targetModuleRef == null
          ? _roleReceiver
          : _moduleReceiver.replaceFirst('@PORT@', jsonEncode(route.link.targetPortRef)))
      .replaceAll(
          '@ADDITIONAL_SERVICES@',
          additional.isEmpty
              ? ''
              : _registerAdditional.replaceAll(
                  '@SERVICES@', additional.map(jsonEncode).join(', ')))
      .replaceAll('@CLASS@', serviceMessageClass(route.contract))
      .replaceAll('@PAYLOAD@', sample)
      .replaceAll('@SOURCE@', jsonEncode(route.source.id))
      .replaceAll('@TARGET@', jsonEncode(route.target.id))
      .replaceAll('@LINK@', jsonEncode(route.id))
      .replaceAll('@DEADLINE@', route.deadlineMillis.toString())
      .replaceAll('@BUDGET@', route.target.remote ? 'network' : 'localCall');
}

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.ArrayDeque;
import java.util.LinkedHashMap;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Generated message codec and acceptance boundary. @author zn */
class ServiceMessageAssemblyTest {
    private static final String SOURCE = @SOURCE@;
    private static final String TARGET = @TARGET@;
    private static final String LINK = @LINK@;
    private static final @CLASS@.Payload PAYLOAD = new @CLASS@.Payload(@PAYLOAD@);

    @Test void onlyTheSelectedVersionDecodesAndRawCallsCannotSend() throws Exception {
        var captured = new AtomicReference<JsonObject>();
        var context = new ServiceCallContext(() -> TimeUnit.SECONDS.toNanos(5), (link, request) -> {
            assertEquals(ServiceMessageDispatch.SEND_PREFIX + LINK, link);
            captured.set(request);
            return CompletableFuture.completedFuture(new JsonObject());
        });
        assertNull(complete(@CLASS@.send(context, LINK, PAYLOAD)));
        var request = captured.get();
        assertEquals(PAYLOAD, @CLASS@.decode(request));
        assertThrows(IllegalArgumentException.class, () -> ServiceMessageDispatch.requireRequestResponse(request));
        assertThrows(IllegalArgumentException.class,
                () -> context.call(ServiceMessageDispatch.SEND_PREFIX + LINK, request));
        var wrongVersion = request.deepCopy();
        wrongVersion.addProperty("operation", @CLASS@.MESSAGE + ":different");
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decode(wrongVersion));
        var extraField = request.deepCopy();
        extraField.getAsJsonObject("payload").addProperty("$unselected", true);
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decode(extraField));
        var wrongType = request.deepCopy();
        wrongType.addProperty("payload", "invalid");
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decode(wrongType));
        var outside = new ServiceCallContext(() -> 1L, null);
        assertThrows(IllegalStateException.class, () -> @CLASS@.send(outside, LINK, PAYLOAD));
    }

    private static <T> T complete(final CompletionStage<T> stage) throws Exception {
        return stage.toCompletableFuture().get(5, TimeUnit.SECONDS);
    }

    @Test void executorAcceptanceIsSeparateFromActualWorkAndDrain() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        boolean self = SOURCE.equals(TARGET);
        values.put(TARGET + ".runtime.@BUDGET@.maxInflight", self ? "2" : "1");
        var clock = new AtomicLong(1);
        var runtime = new ServiceCallRuntime(ServiceSettings.checked(values), clock::get);
        var pending = new CompletableFuture<Void>();
        var seen = new AtomicReference<@CLASS@.Payload>();
        var sending = ServiceBusiness.asynchronous((subject, body, context) ->
                @CLASS@.send(context, LINK, PAYLOAD).thenApply(ignored -> new JsonObject()));
        var fallback = ServiceBusiness.asynchronous((subject, body, context) ->
                CompletableFuture.completedFuture(new JsonObject()));
        var receiver = @CLASS@.bind((subject, payload, context) -> {
            assertEquals("local", subject);
            assertTrue(context.remainingNanos() > 0);
            seen.set(payload);
            return pending;
        }, self ? sending : fallback);
        @REGISTER_RECEIVER@
        var queued = new ArrayDeque<Runnable>();
        runtime.executor(SOURCE, Runnable::run);
        runtime.executor(TARGET, task -> { throw new RejectedExecutionException("probe"); });
@ADDITIONAL_SERVICES@        runtime.publish();
        var outside = new ServiceCallContext(() -> TimeUnit.SECONDS.toNanos(5), null);
        assertInstanceOf(RejectedExecutionException.class, assertThrows(ExecutionException.class,
                () -> complete(sender.executeAsync("local", new JsonObject(), outside))).getCause());
        runtime.executor(TARGET, queued::add);
        complete(sender.executeAsync("local", new JsonObject(), outside));
        assertNull(seen.get());
        assertEquals(1, queued.size());
        queued.remove().run();
        assertEquals(PAYLOAD, seen.get());
        assertFalse(pending.isDone());
        assertInstanceOf(IllegalStateException.class, assertThrows(ExecutionException.class,
                () -> complete(sender.executeAsync("local", new JsonObject(), outside))).getCause());
        pending.complete(null);
        seen.set(null);
        complete(sender.executeAsync("local", new JsonObject(), outside));
        clock.addAndGet(TimeUnit.MILLISECONDS.toNanos(@DEADLINE@));
        queued.remove().run();
        assertNull(seen.get());
        complete(sender.executeAsync("local", new JsonObject(), outside));
        var deadlines = runtime.seal();
        assertThrows(IllegalStateException.class, () -> runtime.await(TARGET, System.nanoTime()));
        queued.remove().run();
        runtime.await(TARGET, deadlines.get(TARGET));
        assertInstanceOf(IllegalStateException.class, assertThrows(ExecutionException.class,
                () -> complete(sender.executeAsync("local", new JsonObject(), outside))).getCause());
    }

}
''';

const _roleReceiver = r'''var sender = runtime.register(SOURCE, self ? receiver : sending, Set.of("local"));
        if (!self) runtime.register(TARGET, receiver, Set.of("local"));''';

const _moduleReceiver = r'''var sender = runtime.register(SOURCE, sending, Set.of("local"));
        if (!self) runtime.register(TARGET, (subject, request) -> {
            throw new AssertionError("module message reached role fallback");
        }, Set.of("local"));
        var ports = new ServiceRequestPorts(TARGET);
        ports.bind(@PORT@, @CLASS@.MESSAGE, receiver);
        runtime.requestPorts(TARGET, ports.seal());''';

const _registerAdditional =
    r'''        for (String id : java.util.List.of(@SERVICES@)) {
            runtime.register(id, fallback, Set.of("local"));
            runtime.executor(id, Runnable::run);
        }
''';
