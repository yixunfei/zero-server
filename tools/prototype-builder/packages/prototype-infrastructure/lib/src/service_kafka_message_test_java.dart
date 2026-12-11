import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_message_java.dart';

String serviceKafkaMessageTestJava(ServiceAssemblyPlan plan) {
  final kafka = plan.messages.where((route) => route.broker != null);
  final route = kafka.where((route) => route.targetModuleRef != null).firstOrNull ??
      kafka.first;
  final sample = {
    for (final field in route.contract.payload)
      field.name: switch (field.type) {
        OperationFieldType.text => 'sample',
        OperationFieldType.integer => 29,
        OperationFieldType.boolean => true,
      },
  };
  return _test
      .replaceFirst('@REGISTER_START@',
          route.targetModuleRef == null ? 'targetCalls.register(TARGET, ' : 'var receiver = ')
      .replaceFirst('@REGISTER_END@', route.targetModuleRef == null
          ? ', Set.of(SUBJECT));'
          : _moduleReceiver.replaceFirst('@PORT@', jsonEncode(route.link.targetPortRef)))
      .replaceAll('@LINK@', jsonEncode(route.id))
      .replaceAll('@SOURCE@', jsonEncode(route.source.id))
      .replaceAll('@TARGET@', jsonEncode(route.target.id))
      .replaceAll('@SOURCE_PROCESS@', jsonEncode(plan.processFor(route.source.id)))
      .replaceAll('@TARGET_PROCESS@', jsonEncode(plan.processFor(route.target.id)))
      .replaceAll('@SOURCE_BUSINESS@', route.subscription ? _publicationSource : _messageSource)
      .replaceAll('@PUBLICATION_GUARDS@', route.subscription ? _publicationGuards : '')
      .replaceAll('@PUBLICATION_MODE_CHECKS@', route.subscription ? _publicationModeChecks : '')
      .replaceAll('@SEND@', route.subscription ? 'publishKafka' : 'send')
      .replaceAll('@SEND_TARGET@', route.subscription ? jsonEncode(route.link.sourcePortRef) : 'LINK')
      .replaceAll('@RECEIVER_BIND@', route.subscription ? 'subscribe(LINK, ' : 'bind(')
      .replaceAll('@CLASS@', serviceMessageClass(route.contract))
      .replaceAll('@PAYLOAD@', sample.values
          .map((value) => value is int ? '${value}L' : jsonEncode(value)).join(', '))
      .replaceAll('@ENVELOPE@', jsonEncode(jsonEncode({
        'operation': 'message:${route.contract.wireMessage}',
        'payload': sample,
      })));
}

const _messageSource = r'''ServiceBusiness.asynchronous((subject, body, context) ->
                    @CLASS@.send(context, body.has("wrongLink") ? "absent" : LINK, PAYLOAD).thenApply(ignored -> new JsonObject()))''';

const _moduleReceiver = r''';
            targetCalls.register(TARGET, (subject, request) -> {
                throw new AssertionError("module message reached role fallback");
            }, Set.of(SUBJECT));
            var ports = new ServiceRequestPorts(TARGET);
            ports.bind(@PORT@, @CLASS@.MESSAGE, receiver);
            targetCalls.requestPorts(TARGET, ports.seal());''';

const _publicationSource = r'''ServiceBusiness.asynchronous((subject, body, context) -> {
                if (body.has("localApi")) return @CLASS@.publish(context, @SEND_TARGET@, PAYLOAD).thenApply(ignored -> new JsonObject());
                if (body.has("directApi")) return @CLASS@.send(context, LINK, PAYLOAD).thenApply(ignored -> new JsonObject());
                return @CLASS@.publishKafka(context, body.has("wrongLink") ? "absent" : @SEND_TARGET@, PAYLOAD)
                        .thenApply(ignored -> new JsonObject());
            })''';

const _publicationGuards = r'''        var trusted = new ServiceCallContext(() -> 1, (link, request) -> CompletableFuture.completedFuture(request));
        assertThrows(IllegalArgumentException.class, () -> trusted.call(ServicePublication.KAFKA_PREFIX + @SEND_TARGET@, envelope));
        var fallback = new AtomicInteger();
        var subscriber = @CLASS@.subscribe(LINK, (subject, payload, context) -> {
            throw new AssertionError("wrong subscription or malformed publication reached the handler");
        }, (subject, request) -> { fallback.incrementAndGet(); return new JsonObject(); });
        var wrongSubscription = envelope.deepCopy(); wrongSubscription.addProperty(ServicePublication.SUBSCRIPTION, "absent");
        badOperation.addProperty(ServicePublication.SUBSCRIPTION, LINK);
        subscriber.executeAsync(SUBJECT, wrongSubscription, trusted).toCompletableFuture().join();
        subscriber.executeAsync(SUBJECT, badOperation, trusted).toCompletableFuture().join();
        assertEquals(2, fallback.get());
        badKeys.addProperty(ServicePublication.SUBSCRIPTION, LINK);
        assertThrows(CompletionException.class, () -> subscriber.executeAsync(SUBJECT, badKeys, trusted).toCompletableFuture().join());
''';

const _publicationModeChecks = r'''                for (String api : java.util.List.of("localApi", "directApi")) {
                    var invalid = new JsonObject(); invalid.addProperty(api, true);
                    var failure = assertThrows(CompletionException.class, () ->
                            sourceEntry.executeAsync(SUBJECT, invalid, parent).toCompletableFuture().join());
                    assertInstanceOf(IllegalArgumentException.class, failure.getCause());
                }
''';

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Isolated Kafka deployment exercise with the generated transport and actual service slots. @author zn */
class ServiceKafkaMessageAssemblyTest {
    private static final String LINK = @LINK@;
    private static final String SOURCE = @SOURCE@;
    private static final String TARGET = @TARGET@;
    private static final String SUBJECT = "kafka-quality-probe";
    private static final @CLASS@.Payload PAYLOAD = new @CLASS@.Payload(@PAYLOAD@);

    @Test void typedPayloadAndPortRejectInvalidUseBeforeTransport() throws Exception {
        var envelope = ServiceJson.parse(@ENVELOPE@);
        assertEquals(PAYLOAD, @CLASS@.decode(envelope));
        var badOperation = envelope.deepCopy(); badOperation.addProperty("operation", "bad");
        var badPayload = envelope.deepCopy(); badPayload.addProperty("payload", "bad");
        var badKeys = envelope.deepCopy(); badKeys.addProperty("extra", true);
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decode(badOperation));
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decode(badPayload));
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decode(badKeys));
        assertThrows(IllegalArgumentException.class, () -> ServiceMessageDispatch.requireRequestResponse(envelope));
        ServiceMessageDispatch.requireRequestResponse(null);
        ServiceMessageDispatch.requireRequestResponse(new JsonObject());
        assertFalse(ServiceMessageDispatch.isHandled(null));
        assertTrue(ServiceMessageDispatch.isHandled(ServiceMessageDispatch.handled()));
        var missing = new ServiceCallContext(() -> 1, null);
        assertThrows(IllegalStateException.class, () -> @CLASS@.@SEND@(missing, @SEND_TARGET@, PAYLOAD));
        assertThrows(NullPointerException.class, () -> @CLASS@.@SEND@(missing, @SEND_TARGET@, null));
        var runtime = new ServiceCallRuntime(ServiceSettings.load(null));
        assertThrows(IllegalArgumentException.class, () -> runtime.receiveKafkaMessage("absent", SUBJECT, envelope, missing));
        assertThrows(IllegalArgumentException.class, () -> runtime.receiveKafkaMessage(LINK, SUBJECT, badKeys, missing));
        assertThrows(IllegalStateException.class, () -> runtime.receiveKafkaMessage(LINK, SUBJECT, envelope, missing));
@PUBLICATION_GUARDS@    }

    @Test void brokerAcknowledgementPrecedesActualWorkAndClosedRuntimeRejects() throws Exception {
        var sourceSpecs = ServiceProcesses.services(@SOURCE_PROCESS@);
        var targetSpecs = ServiceProcesses.services(@TARGET_PROCESS@);
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        ServiceTestRemote.configure(values, sourceSpecs);
        ServiceTestRemote.configure(values, targetSpecs);
        var settings = ServiceSettings.checked(values);
        var sourcePrepared = ServiceKafkaMessageRuntime.prepare(sourceSpecs, settings, ServiceProcesses.startup(sourceSpecs));
        var targetPrepared = ServiceKafkaMessageRuntime.prepare(targetSpecs, settings, ServiceProcesses.startup(targetSpecs));
        var entered = new CompletableFuture<Void>();
        var actual = new CompletableFuture<Void>();
        var seen = new AtomicInteger();
        var sourceCalls = new ServiceCallRuntime(settings);
        var targetCalls = new ServiceCallRuntime(settings);
        try (var execution = ZeroRuntimeExecutors.remoteIo("message-quality");
             var source = new ServiceKafkaMessageRuntime(sourcePrepared, executions(sourcePrepared.keySet(), execution));
             var target = new ServiceKafkaMessageRuntime(targetPrepared, executions(targetPrepared.keySet(), execution))) {
            var sourceEntry = sourceCalls.register(SOURCE, @SOURCE_BUSINESS@,
                    Set.of(SUBJECT));
            @REGISTER_START@@CLASS@.@RECEIVER_BIND@(subject, payload, context) -> {
                assertEquals(SUBJECT, subject);
                assertEquals(PAYLOAD, payload);
                seen.incrementAndGet();
                entered.complete(null);
                return actual;
            }, (subject, request) -> new JsonObject())@REGISTER_END@
            completeSlots(sourceCalls, sourceSpecs, SOURCE, execution);
            completeSlots(targetCalls, targetSpecs, TARGET, execution);
            sourceCalls.kafkaMessages(source);
            targetCalls.kafkaMessages(target);
            target.bind(targetCalls);
            sourceCalls.publish(); targetCalls.publish();
            source.publish(); target.publish();
            var parent = new ServiceCallContext(() -> TimeUnit.SECONDS.toNanos(10), null);
            try {
                var refused = assertThrows(CompletionException.class, () ->
                        sourceEntry.executeAsync("untrusted", new JsonObject(), parent).toCompletableFuture().join());
                assertInstanceOf(IllegalArgumentException.class, refused.getCause());
                var wrong = new JsonObject(); wrong.addProperty("wrongLink", true);
                assertThrows(CompletionException.class, () -> sourceEntry.executeAsync(SUBJECT, wrong, parent).toCompletableFuture().join());
@PUBLICATION_MODE_CHECKS@                sourceEntry.executeAsync(SUBJECT, new JsonObject(), parent).toCompletableFuture().get(10, TimeUnit.SECONDS);
                entered.get(10, TimeUnit.SECONDS);
                assertFalse(actual.isDone());
                assertEquals(1, seen.get());
                var deadlines = targetCalls.seal();
                assertThrows(IllegalStateException.class, () -> targetCalls.await(TARGET, System.nanoTime()));
                actual.complete(null);
                targetCalls.await(TARGET, deadlines.get(TARGET));
                source.stop();
                source.await(SOURCE, System.nanoTime() + TimeUnit.SECONDS.toNanos(2));
                assertThrows(CompletionException.class, () -> sourceEntry.executeAsync(SUBJECT, new JsonObject(), parent).toCompletableFuture().join());
            } finally {
                actual.complete(null);
            }
        }
    }

    private static Map<String, ZeroRuntimeExecutors> executions(final Set<String> ids, final ZeroRuntimeExecutors executor) {
        var result = new LinkedHashMap<String, ZeroRuntimeExecutors>();
        for (String id : ids) result.put(id, executor);
        return result;
    }

    private static void completeSlots(final ServiceCallRuntime calls, final java.util.List<ServiceSpec> specs,
            final String selected, final ZeroRuntimeExecutors execution) {
        for (var spec : specs) {
            if (!spec.id().equals(selected)) calls.register(spec.id(), (subject, request) -> new JsonObject(), Set.of(SUBJECT));
            calls.executor(spec.id(), execution.remoteIoExecutor());
        }
    }
}
''';
