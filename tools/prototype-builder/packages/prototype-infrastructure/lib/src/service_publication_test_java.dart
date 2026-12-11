import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_message_java.dart';

String servicePublicationAssemblyTestJava(List<ServiceMessagePlan> routes) {
  final publications = routes.where((route) => route.subscription);
  final first =
      publications.where((route) => route.targetModuleRef != null).firstOrNull ??
      publications.first;
  final services = {
    for (final route in routes) ...[route.source.id, route.target.id],
  };
  final subscriptions = publications
      .where((route) => route.link.sourcePortRef == first.link.sourcePortRef);
  final modulePorts = subscriptions.any((route) => route.targetModuleRef != null);
  final entries = [
    for (final route in subscriptions)
      'new Subscription(${jsonEncode(route.id)}, ${jsonEncode(route.target.id)}'
          '${modulePorts ? ', ${jsonEncode(route.targetModuleRef == null ? null : route.link.targetPortRef)}' : ''})',
  ];
  final sample = first.contract.payload
      .map((field) => switch (field.type) {
            OperationFieldType.text => jsonEncode('sample'),
            OperationFieldType.integer => '-17L',
            OperationFieldType.boolean => 'true',
          })
      .join(', ');
  return _test
      .replaceAll('@SUBSCRIPTION_PORT@', modulePorts ? ', String port' : '')
      .replaceAll('@PORTS@', modulePorts ? _ports : '')
      .replaceAll('@HANDLER_START@', modulePorts ? 'var handler = ' : 'business = ')
      .replaceAll('@HANDLER_END@', modulePorts ? _bindModuleHandler : '')
      .replaceAll('@REGISTER_PORTS@', modulePorts ? _registerPorts : '')
      .replaceAll('@CLASS@', serviceMessageClass(first.contract))
      .replaceAll('@PAYLOAD@', sample)
      .replaceAll('@SOURCE@', jsonEncode(first.source.id))
      .replaceAll('@PORT@', jsonEncode(first.link.sourcePortRef))
      .replaceAll('@SERVICES@', services.map(jsonEncode).join(', '))
      .replaceAll('@SUBSCRIPTIONS@', entries.join(',\n        '))
      .replaceAll('@BUDGET@', first.target.remote ? 'network' : 'localCall');
}

const _ports = '            var ports = new ServiceRequestPorts(id);\n';
const _bindModuleHandler = r'''                if (subscription.port() == null) business = handler;
                else ports.bind(subscription.port(), @CLASS@.MESSAGE, handler);
''';
const _registerPorts = '            runtime.requestPorts(id, ports.seal());\n';

const _test = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertInstanceOf;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** A publication reports admission per subscription and retains actual target work. @author zn */
class ServicePublicationAssemblyTest {
    private record Subscription(String id, String target@SUBSCRIPTION_PORT@) { }
    private static final String SOURCE = @SOURCE@;
    private static final String PORT = @PORT@;
    private static final List<String> SERVICES = List.of(@SERVICES@);
    private static final List<Subscription> SUBSCRIPTIONS = List.of(
        @SUBSCRIPTIONS@);
    private static final @CLASS@.Payload PAYLOAD = new @CLASS@.Payload(@PAYLOAD@);

    @Test void fanOutKeepsIndependentAdmissionAndActualWork() throws Exception {
        var first = SUBSCRIPTIONS.getFirst();
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        values.put(SOURCE + ".runtime.@BUDGET@.maxInflight", "2");
        values.put(first.target() + ".runtime.@BUDGET@.maxInflight", SOURCE.equals(first.target()) ? "2" : "1");
        var runtime = new ServiceCallRuntime(ServiceSettings.checked(values), () -> 1L);
        var pending = new CompletableFuture<Void>();
        var queued = new ArrayDeque<Runnable>();
        var handled = new ArrayList<String>();
        ServiceBusiness sender = null;
        for (String id : SERVICES) {
            ServiceBusiness business = SOURCE.equals(id) ? source(first)
                    : (subject, request) -> new JsonObject();
@PORTS@            for (var subscription : SUBSCRIPTIONS) {
                if (!subscription.target().equals(id)) continue;
                @HANDLER_START@@CLASS@.subscribe(subscription.id(), (subject, message, context) -> {
                    assertEquals("local", subject);
                    assertEquals(PAYLOAD, message);
                    handled.add(subscription.id());
                    return subscription.equals(first) ? pending : CompletableFuture.completedFuture(null);
                }, business);
@HANDLER_END@            }
            var entry = runtime.register(id, business, Set.of("local"));
@REGISTER_PORTS@            if (SOURCE.equals(id)) sender = entry;
            runtime.executor(id, first.target().equals(id) ? queued::add : Runnable::run);
        }
        assertNotNull(sender);
        var source = sender;
        runtime.publish();
        var context = new ServiceCallContext(() -> TimeUnit.SECONDS.toNanos(5), null);
        var wrong = new JsonObject();
        wrong.addProperty("port", "unselected:port");
        assertInstanceOf(IllegalArgumentException.class, assertThrows(ExecutionException.class,
                () -> complete(source.executeAsync("local", wrong, context))).getCause());
        var direct = new JsonObject();
        direct.addProperty("oneWay", true);
        assertInstanceOf(IllegalArgumentException.class, assertThrows(ExecutionException.class,
                () -> complete(source.executeAsync("local", direct, context))).getCause());
        var malformed = new JsonObject();
        malformed.addProperty("wrongVersion", true);
        assertInstanceOf(IllegalArgumentException.class, assertThrows(ExecutionException.class,
                () -> complete(source.executeAsync("local", malformed, context))).getCause());
        assertTrue(queued.isEmpty());
        runtime.executor(first.target(), task -> { throw new RejectedExecutionException("probe"); });
        var executorRejected = complete(source.executeAsync("local", new JsonObject(), context));
        assertFalse(executorRejected.get(first.id()).getAsBoolean());
        runtime.executor(first.target(), queued::add);
        var initial = complete(source.executeAsync("local", new JsonObject(), context));
        assertEquals(SUBSCRIPTIONS.size(), initial.size());
        assertTrue(initial.get(first.id()).getAsBoolean());
        assertFalse(handled.contains(first.id()));
        queued.remove().run();
        assertTrue(handled.contains(first.id()));
        assertFalse(pending.isDone());
        var partial = complete(source.executeAsync("local", new JsonObject(), context));
        assertFalse(partial.get(first.id()).getAsBoolean());
        for (var other : SUBSCRIPTIONS) {
            assertEquals(!other.target().equals(first.target()), partial.get(other.id()).getAsBoolean());
        }
        var deadlines = runtime.seal();
        assertThrows(IllegalStateException.class, () -> runtime.await(first.target(), System.nanoTime()));
        pending.complete(null);
        runtime.await(first.target(), deadlines.get(first.target()));
        assertInstanceOf(IllegalStateException.class, assertThrows(ExecutionException.class,
                () -> complete(source.executeAsync("local", new JsonObject(), context))).getCause());
    }

    @Test void publicRequestCannotSubmitInternalPublicationEnvelope() {
        var request = new JsonObject();
        request.addProperty("operation", @CLASS@.MESSAGE);
        assertThrows(IllegalArgumentException.class, () -> ServiceMessageDispatch.requireRequestResponse(request));
        request.addProperty("operation", true);
        ServiceMessageDispatch.requireRequestResponse(request);
        ServiceMessageDispatch.requireRequestResponse(null);
        var context = new ServiceCallContext(() -> 1L, null);
        assertThrows(IllegalArgumentException.class, () -> context.call(ServicePublication.PREFIX + PORT, request));
        assertThrows(IllegalStateException.class, () -> @CLASS@.publish(context, PORT, PAYLOAD));
    }

    private static ServiceBusiness source(final Subscription first) {
        return ServiceBusiness.asynchronous((subject, body, context) -> {
            if (body.has("oneWay")) return @CLASS@.send(context, first.id(), PAYLOAD).thenApply(ignored -> new JsonObject());
            if (body.has("wrongVersion")) {
                var malformed = new JsonObject();
                malformed.addProperty("operation", @CLASS@.MESSAGE + ":another-version");
                malformed.add("payload", new JsonObject());
                return context.publishMessages(PORT, malformed);
            }
            String port = body.has("port") ? body.get("port").getAsString() : PORT;
            return @CLASS@.publish(context, port, PAYLOAD).thenApply(accepted -> {
                var result = new JsonObject();
                accepted.forEach((id, status) -> result.addProperty(id, status == ServicePublication.Acceptance.ACCEPTED));
                return result;
            });
        });
    }

    private static <T> T complete(final CompletionStage<T> value) throws Exception {
        return value.toCompletableFuture().get(5, TimeUnit.SECONDS);
    }
}
''';
