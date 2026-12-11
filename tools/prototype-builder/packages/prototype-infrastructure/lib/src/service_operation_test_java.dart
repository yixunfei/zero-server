import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'service_operation_java.dart';

String serviceLocalOperationTestJava(ServiceCallLink call) =>
    _localTest.replaceAll('@SOURCE@', jsonEncode(call.source)).replaceAll(
        '@OPERATION@', jsonEncode(call.operationContract!.wireOperation));

String serviceOnlineOperationTestJava(ServiceCallLink call) {
  final contract = call.operationContract!;
  String values(List<OperationField> fields) => fields.map((field) {
    final value = _sample(field.type);
    return value is int ? '${value}L' : jsonEncode(value);
  }).join(', ');
  final module = call.needsUserPortHandler;
  return _onlineOperationTest
      .replaceAll('@TEST_METHOD@', module
          ? 'sameProcessOperationSelectsTheModuleHandlerAndRejectsAnUnboundPort'
          : 'sameProcessOperationInvokesTheRoleHandlerAndRejectsAnUnboundContract')
      .replaceAll('@TARGET_HANDLER@', module
          ? _onlineModuleHandler.replaceAll(
              '@PORT@', jsonEncode(call.portLink!.targetPortRef))
          : _onlineRoleHandler)
      .replaceAll('@SOURCE@', jsonEncode(call.source))
      .replaceAll('@TARGET@', jsonEncode(call.target))
      .replaceAll('@LINK@', jsonEncode(call.id))
      .replaceAll('@CLASS@', serviceOperationClass(contract))
      .replaceAll('@REQUEST@', values(contract.request))
      .replaceAll('@RESPONSE@', values(contract.response));
}

String serviceLocalWaitTestJava(ServiceCallLink call) {
  final contract = call.operationContract!;
  final sample = contract.request.map((field) {
    final value = _sample(field.type);
    return value is int ? '${value}L' : jsonEncode(value);
  }).join(', ');
  return _localWaitTest
      .replaceAll('@SOURCE@', jsonEncode(call.source))
      .replaceAll('@LINK@', jsonEncode(call.id))
      .replaceAll('@CLASS@', serviceOperationClass(contract))
      .replaceAll('@REQUEST@', sample);
}

const _localWaitTest = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.LinkedHashMap;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 同步模式、当前请求线程及中断边界。 @author zn */
class ServiceLocalWaitAssemblyTest {
    private static final String SOURCE = @SOURCE@;
    private static final String LINK = @LINK@;

    @Test void waitRequiresTheConfiguredModeAndCurrentHandler() throws Exception {
        var request = new @CLASS@.Request(@REQUEST@);
        var outside = new ServiceCallContext(() -> TimeUnit.SECONDS.toNanos(5), null);
        assertThrows(IllegalStateException.class, () -> @CLASS@.callAndWait(outside, LINK, request));
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        values.put(SOURCE + ".runtime.localCall.requestTimeoutMillis", "5000");
        try (var app = ServiceApplication.forLocal(ServiceSettings.checked(values), id -> resources ->
                ServiceBusiness.asynchronous((subject, body, context) -> {
                    assertEquals(SOURCE, id);
                    assertTrue(Thread.currentThread().isVirtual());
                    assertThrows(IllegalArgumentException.class, () -> @CLASS@.call(context, LINK, request));
                    assertThrows(IllegalArgumentException.class, () -> @CLASS@.callAndWait(context, "unselected:link", request));
                    Thread.currentThread().interrupt();
                    try {
                        assertThrows(InterruptedException.class, () -> @CLASS@.callAndWait(context, LINK, request));
                        assertTrue(Thread.currentThread().isInterrupted());
                    } finally {
                        Thread.interrupted();
                    }
                    return CompletableFuture.completedFuture(new JsonObject());
                }))) {
            assertEquals(new JsonObject(), app.executeLocalAsync(SOURCE, new JsonObject())
                    .toCompletableFuture().get(5, TimeUnit.SECONDS));
        }
    }
}
''';

const _localTest = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.LinkedHashMap;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** Checks the generated local entry and its actual work budget. @author zn */
class ServiceLocalOperationAssemblyTest {
    private static final String SOURCE = @SOURCE@;

    @Test void explicitLocalEntrySharesActualBudgetAndRejectsBypass() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        values.put(SOURCE + ".runtime.localCall.maxInflight", "1");
        values.put(SOURCE + ".runtime.localCall.requestTimeoutMillis", "5000");
        var actual = new CompletableFuture<JsonObject>();
        var entered = new CompletableFuture<Void>();
        var request = new JsonObject();
        request.addProperty("operation", "probe");
        try (var app = ServiceApplication.forLocal(ServiceSettings.checked(values),
                id -> resources -> ServiceBusiness.asynchronous((subject, body, context) -> {
                    assertEquals("local", subject);
                    assertEquals("probe", ServiceJson.string(body, "operation"));
                    entered.complete(null);
                    return actual;
                }))) {
            try {
                assertThrows(IllegalStateException.class, () -> app.executeLocal(SOURCE, request));
                var bound = new JsonObject();
                bound.addProperty("operation", @OPERATION@);
                assertThrows(IllegalArgumentException.class, () -> app.executeLocalAsync(SOURCE, bound));
                assertThrows(IllegalArgumentException.class, () -> app.executeLocalAsync("unselected:entry", request));
                var call = app.executeLocalAsync(SOURCE, request);
                entered.get(5, TimeUnit.SECONDS);
                assertFalse(call.toCompletableFuture().isDone());
                assertThrows(IllegalStateException.class, () -> app.executeLocalAsync(SOURCE, request));
                actual.complete(new JsonObject());
                assertEquals(new JsonObject(), call.toCompletableFuture().get(5, TimeUnit.SECONDS));
            } finally {
                actual.complete(new JsonObject());
            }
        }
    }
}
''';

const _onlineOperationTest = r'''
    @Test void @TEST_METHOD@() throws Exception {
        var settings = configured();
        var transport = selected(@SOURCE@, settings);
        var request = new @CLASS@.Request(@REQUEST@);
        var response = new @CLASS@.Response(@RESPONSE@);
        for (boolean bound : new boolean[]{true, false}) {
            var calls = new java.util.concurrent.atomic.AtomicInteger();
            try (var app = new ServiceApplication(settings, id -> resources -> {
                if (@SOURCE@.equals(id)) return ServiceBusiness.asynchronous((subject, body, context) ->
                        @CLASS@.call(context, @LINK@, request).thenApply(result -> {
                            assertEquals(response, result);
                            return ServiceJson.success(new com.google.gson.JsonObject());
                        }));
@TARGET_HANDLER@
                return new DefaultServiceBusiness(resources);
            }); var client = new Client(@SOURCE@, settings, transport, app.port(@SOURCE@, transport))) {
                client.send(envelope(token, "{\"operation\":\"forward\"}"));
                assertEquals(bound, client.receive().get("ok").getAsBoolean());
                assertEquals(bound ? 1 : 0, calls.get());
            }
        }
    }
''';

const _onlineModuleHandler =
    r'''                if (bound && @TARGET@.equals(id)) @CLASS@.bindPort(resources, @PORT@, (subject, body, context) -> {
                    assertEquals("alice", subject);
                    assertEquals(request, body);
                    calls.incrementAndGet();
                    return java.util.concurrent.CompletableFuture.completedFuture(response);
                });''';

const _onlineRoleHandler =
    r'''                if (bound && @TARGET@.equals(id)) return @CLASS@.bind((subject, body, context) -> {
                    assertEquals("alice", subject);
                    assertEquals(request, body);
                    calls.incrementAndGet();
                    return java.util.concurrent.CompletableFuture.completedFuture(response);
                }, (subject, body) -> { throw new AssertionError("unselected operation"); });''';

Map<String, String> serviceOperationTestFiles(List<ServiceCallLink> calls,
    {List<ServiceIngressPlan> ingress = const []}) {
  final contracts = <String, (OperationContract, String?)>{
    for (final call in calls)
      if (call.operationContract case final contract?)
        contract.id: (contract, call.id),
  };
  for (final route in ingress) {
    contracts.putIfAbsent(route.contract.id, () => (route.contract, null));
  }
  final publicCodecs = {for (final route in ingress) route.contract.id};
  return {
    for (final (contract, link) in contracts.values)
      '${serviceOperationClass(contract)}ContractTest.java':
          _test(contract, link, publicCodecs.contains(contract.id)),
  };
}

String _test(OperationContract contract, String? link, bool ingress) {
  String sample(OperationField field) {
    final value = _sample(field.type);
    return value is int ? '${value}L' : jsonEncode(value);
  }

  String values(List<OperationField> fields) => fields.map(sample).join(', ');
  String payload(String name, List<OperationField> fields) => [
        'var $name = new JsonObject();',
        for (final field in fields)
          '$name.addProperty(${jsonEncode(field.name)}, ${sample(field)});',
      ].join('\n        ');
  var extra = 'unexpected';
  final names = contract.request.map((field) => field.name).toSet();
  while (names.contains(extra)) {
    extra += '_';
  }
  return _contractTest
      .replaceAll('@PUBLIC_CODEC@', ingress ? _publicCodec : '')
      .replaceAll(
          '@SELECTED_BINDING@',
          link == null
              ? ''
              : '\n        assertNotNull(ServiceOperationDispatch.binding(${jsonEncode(link)}));')
      .replaceAll(
          '@NOT_NULL_IMPORT@',
          link == null
              ? ''
              : 'import static org.junit.jupiter.api.Assertions.assertNotNull;\n')
      .replaceAll('@CLASS@', serviceOperationClass(contract))
      .replaceAll(
          '@REQUEST_PAYLOAD@', payload('requestPayload', contract.request))
      .replaceAll(
          '@RESPONSE_PAYLOAD@', payload('responsePayload', contract.response))
      .replaceAll('@REQUEST_VALUES@', values(contract.request))
      .replaceAll(
          '@WRONG_TYPES@',
          [
            for (final field in contract.request)
              '''requestPayload.addProperty(${jsonEncode(field.name)}, ${field.type == OperationFieldType.text ? 'false' : '"invalid"'});
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decodeRequest(request));
        requestPayload.addProperty(${jsonEncode(field.name)}, ${sample(field)});'''
                  .replaceAll('@CLASS@', serviceOperationClass(contract)),
          ].join('\n        '))
      .replaceAll('@RESPONSE_VALUES@', values(contract.response))
      .replaceAll('@EXTRA@', jsonEncode(extra))
      .replaceAll(
          '@DECLARED_ERROR@',
          contract.errors.isEmpty
              ? ''
              : '''
        response.addProperty("error", ${jsonEncode(contract.errors.first)});
        assertEquals(new ${serviceOperationClass(contract)}.Failure(${jsonEncode(contract.errors.first)}),
                ${serviceOperationClass(contract)}.decodeResult(response));
''');
}

Map<String, Object> operationProbeFields(List<OperationField> fields) => {
      for (final field in fields) field.name: _sample(field.type),
    };

Object _sample(OperationFieldType type) => switch (type) {
      OperationFieldType.text => 'probe',
      OperationFieldType.integer => -7,
      OperationFieldType.boolean => true,
    };

const _contractTest = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
@NOT_NULL_IMPORT@import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Tests the generated protocol's declared fields, version and error shape. @author zn */
class @CLASS@ContractTest {
    @Test void requestRequiresTheSelectedVersionAndExactFields() {
        @REQUEST_PAYLOAD@
        var request = new JsonObject();
        request.addProperty("operation", @CLASS@.OPERATION);
        request.add("payload", requestPayload);
        assertEquals(new @CLASS@.Request(@REQUEST_VALUES@), @CLASS@.decodeRequest(request));@PUBLIC_CODEC@
        @WRONG_TYPES@
        requestPayload.addProperty(@EXTRA@, true);
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decodeRequest(request));
        requestPayload.remove(@EXTRA@);
        request.addProperty("operation", @CLASS@.OPERATION + ":other");
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decodeRequest(request));
        request.addProperty("operation", @CLASS@.OPERATION);
        request.addProperty("payload", "wrong");
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decodeRequest(request));
    }

    @Test void responseUsesDeclaredPayloadOrError() {
        @RESPONSE_PAYLOAD@
        var response = new JsonObject();
        response.add("payload", responsePayload);
        assertEquals(new @CLASS@.Response(@RESPONSE_VALUES@), @CLASS@.decodeResult(response));
        response.remove("payload");
        @DECLARED_ERROR@
        response.addProperty("error", "UNDECLARED@");
        assertThrows(IllegalArgumentException.class, () -> @CLASS@.decodeResult(response));
    }

    @Test void selectedOperationCanOnlyEnterThroughItsBinding() {
        var request = new JsonObject();
        assertFalse(ServiceOperationDispatch.isBoundRequest(request));
        request.add("operation", new JsonObject());
        assertFalse(ServiceOperationDispatch.isBoundRequest(request));
        request.addProperty("operation", 1);
        assertFalse(ServiceOperationDispatch.isBoundRequest(request));
        request.addProperty("operation", "ordinary");
        assertFalse(ServiceOperationDispatch.isBoundRequest(request));
        request.addProperty("operation", @CLASS@.OPERATION);
        assertTrue(ServiceOperationDispatch.isBoundRequest(request));@SELECTED_BINDING@
        assertNull(ServiceOperationDispatch.binding("unselected:link"));
    }
}
''';

const _publicCodec = r'''
        assertEquals(request, @CLASS@.encodeRequest(new @CLASS@.Request(@REQUEST_VALUES@)));''';

String serviceOperationIngressTestJava(List<ServiceIngressPlan> ingress) {
  final modulePorts = ingress.any((route) => route.targetModuleRef != null);
  String literal(Map<String, Object> json) => jsonEncode(jsonEncode(json));
  final cases = ingress.map((route) {
    final selector = jsonEncode(route.contract.wireOperation);
    final request = literal({
      'operation': route.contract.wireOperation,
      'payload': operationProbeFields(route.contract.request),
    });
    final result =
        literal({'payload': operationProbeFields(route.contract.response)});
    final port = modulePorts
        ? ', ${jsonEncode(route.targetModuleRef == null ? null : route.link.targetPortRef)}'
        : '';
    return 'new Route(${jsonEncode(route.service)}, ServerType.${route.transport.toUpperCase()}, '
        '$selector, $request, $result$port)';
  });
  return _ingressTest
      .replaceFirst('@ROUTES@', cases.join(',\n        '))
      .replaceFirst('@PORT_FIELD@', modulePorts ? ', String port' : '')
      .replaceAll('@NO_PORT_ARGUMENT@', modulePorts ? ', null' : '')
      .replaceFirst('@DISPATCH_ARGUMENTS@', modulePorts ? _moduleIngressTestArguments : 'business');
}

const _ingressTest = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.net.ServerType;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionException;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 按明确监听校验请求、响应及实际阶段。 @author zn */
class ServiceOperationIngressTest {
    private static final List<Route> ROUTES = List.of(
        @ROUTES@);

    @Test void acceptsOnlyTheSelectedServiceListenerAndOperation() {
        assertFalse(ServiceOperationDispatch.isProtocolSelector("ordinary"));
        for (var route : ROUTES) {
            assertTrue(ServiceOperationDispatch.isProtocolSelector(route.operation()));
            var request = ServiceJson.parse(route.request());
            var actual = new CompletableFuture<JsonObject>();
            var business = ServiceBusiness.asynchronous((subject, body, context) -> {
                assertEquals("fixture", subject);
                assertEquals(request, body);
                return actual;
            });
            var result = route.receive(request, business);
            assertFalse(result.toCompletableFuture().isDone());
            var value = ServiceJson.parse(route.result());
            actual.complete(value);
            assertEquals(value, result.toCompletableFuture().join());
            var invalid = request.deepCopy();
            invalid.remove("payload");
            assertThrows(IllegalArgumentException.class, () -> route.receive(invalid, business));
            assertThrows(IllegalArgumentException.class, () -> ServiceOperationDispatch.receive(
                    "unselected", route.transport(), route.operation(), "fixture", request, context(), business@NO_PORT_ARGUMENT@));
            assertThrows(IllegalArgumentException.class, () -> ServiceOperationDispatch.receive(
                    route.service(), route.transport(), route.operation() + ":invalid", "fixture", request, context(), business@NO_PORT_ARGUMENT@));
        }
    }

    @Test void rejectsMalformedResultsAndReportsAnUnimplementedHandler() {
        for (var route : ROUTES) {
            var request = ServiceJson.parse(route.request());
            var invalid = ServiceBusiness.asynchronous((subject, body, context) ->
                    CompletableFuture.completedStage(new JsonObject()));
            assertThrows(CompletionException.class, () -> route.receive(request, invalid).toCompletableFuture().join());
            var missing = ServiceBusiness.asynchronous((subject, body, context) ->
                    CompletableFuture.failedStage(new ServiceOperationDispatch.Unimplemented()));
            assertEquals(ServiceJson.error("OPERATION_NOT_IMPLEMENTED"), route.receive(request, missing).toCompletableFuture().join());
        }
    }

    private static ServiceCallContext context() {
        return new ServiceCallContext(() -> TimeUnit.SECONDS.toNanos(3), null);
    }

    private record Route(String service, ServerType transport, String operation, String request, String result@PORT_FIELD@) {
        CompletionStage<JsonObject> receive(final JsonObject body, final ServiceBusiness business) {
            return ServiceOperationDispatch.receive(service, transport, operation, "fixture", body, context(), @DISPATCH_ARGUMENTS@);
        }
    }
}
''';

const _moduleIngressTestArguments = r'''port == null ? business : (subject, request) -> {
                throw new AssertionError("module request reached the role handler");
            }, (selected, subject, request, call) -> {
                assertEquals(port, selected);
                return business.executeAsync(subject, request, call);
            }''';
