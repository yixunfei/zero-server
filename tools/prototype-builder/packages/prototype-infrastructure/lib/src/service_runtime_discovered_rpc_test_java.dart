import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'service_operation_java.dart';

String serviceDiscoveredCallTestJava(
    ServiceAssemblyPlan plan, ServiceCallLink link) {
  final contract = link.operationContract;
  final typed = contract != null;
  final rendered = _test
      .replaceAll('@COUNTERS@', typed ? _counters : '')
      .replaceAll(
          '@CALLER@',
          typed
              ? _typedCaller
              : 'return ServiceBusiness.asynchronous((subject, body, context) -> context.call(@LINK@, body));')
      .replaceAll(
          '@FIRST@',
          typed
              ? 'discoveredTarget(targetSettings, firstRuns)'
              : 'discoveredTarget(targetSettings, "first")')
      .replaceAll(
          '@SECOND@',
          typed
              ? 'discoveredTarget(targetSettings, secondRuns)'
              : 'discoveredTarget(targetSettings, "second")')
      .replaceAll('@ROTATION_ASSERT@', typed ? _typedRotation : _legacyRotation)
      .replaceAll(
          '@WITHDRAWAL_ASSERT@',
          typed
              ? _typedWithdrawal
              : 'assertEquals("first", client.receive().get("instance").getAsString());')
      .replaceAll('@TARGET_HELPER@', typed ? _typedTarget : _legacyTarget)
      .replaceAll('@SOURCE@', jsonEncode(link.source))
      .replaceAll('@TARGET@', jsonEncode(link.target))
      .replaceAll('@CALLER_PROCESS@', jsonEncode(plan.processFor(link.source)))
      .replaceAll('@TARGET_PROCESS@', jsonEncode(plan.processFor(link.target)))
      .replaceAll('@LINK@', jsonEncode(link.id))
      .replaceAll(
          '@OPERATION@', jsonEncode(typed ? 'probe' : link.operations.first));
  if (contract == null) return rendered;
  return rendered
      .replaceAll(
          '@TARGET_SETUP@',
          link.needsUserPortHandler
              ? '@CLASS@.bindPort(resources, ${jsonEncode(link.portLink!.targetPortRef)}, handler);\n'
                  '            return new DefaultServiceBusiness(resources);'
              : 'return @CLASS@.bind(handler, new DefaultServiceBusiness(resources));')
      .replaceAll('@CLASS@', serviceOperationClass(contract))
      .replaceAll('@REQUEST@', _samples(contract.request))
      .replaceAll('@RESPONSE@', _samples(contract.response));
}

String _samples(List<OperationField> fields) => fields
    .map((field) => switch (field.type) {
          OperationFieldType.integer => '17L',
          OperationFieldType.boolean => 'true',
          OperationFieldType.text => '"discovery-probe"',
        })
    .join(', ');

const _test =
    r'''@Test void discoveredKafkaCallRotatesAndWithdrawsActualInstances() throws Exception {
        String source = @SOURCE@;
        String target = @TARGET@;
        var callerSettings = configured();
        var targetValues = new LinkedHashMap<>(callerSettings.snapshot());
        var targetServices = ServiceProcesses.services(@TARGET_PROCESS@);
        targetValues.put(target + ".credentialsFile", callerSettings.text(source + ".credentialsFile"));
        for (String endpoint : ServiceEndpoints.forService(target)) targetValues.put(endpoint + ".port", "0");
        ServiceTestTls.configure(targetValues, temporary, targetServices);
        ServiceTestRemote.configure(targetValues, targetServices);
        ServiceTestDiscovery.configure(targetValues, targetServices);
        var targetSettings = ServiceSettings.checked(targetValues);
        var request = new com.google.gson.JsonObject();
        request.addProperty("operation", @OPERATION@);
        String input = envelope(token, request.toString());
        var directory = new java.util.concurrent.atomic.AtomicReference<ServiceDiscoveryDirectory>();
@COUNTERS@        try (var caller = ServiceApplication.forProcess(@CALLER_PROCESS@, callerSettings,
                    id -> resources -> {
                        if (!source.equals(id)) return new DefaultServiceBusiness(resources);
                        directory.set(resources.discovery());
                        @CALLER@
                    })) {
            var transport = selected(source, callerSettings);
            var tcp = group.zn.zero.net.ServerType.TCP;
            try (var client = new Client(source, callerSettings, transport, caller.port(source, transport))) {
                client.send(input);
                assertEquals("SERVICE_UNAVAILABLE_RESULT_UNKNOWN", client.receive().get("errorCode").getAsString());
                try (var first = @FIRST@) {
                    try (var second = @SECOND@) {
                        awaitDiscoveredPorts(directory.get(), target, Set.of(first.port(target, tcp), second.port(target, tcp)));
                        @ROTATION_ASSERT@
                    }
                    awaitDiscoveredPorts(directory.get(), target, Set.of(first.port(target, tcp)));
                    client.send(input);
                    @WITHDRAWAL_ASSERT@
                }
                awaitDiscoveredPorts(directory.get(), target, Set.of());
                client.send(input);
                assertEquals("SERVICE_UNAVAILABLE_RESULT_UNKNOWN", client.receive().get("errorCode").getAsString());
            }
        }
    }

    private static void awaitDiscoveredPorts(final ServiceDiscoveryDirectory directory, final String target,
            final Set<Integer> expected) throws Exception {
        long deadline = System.nanoTime() + java.util.concurrent.TimeUnit.SECONDS.toNanos(2);
        Set<Integer> actual;
        do {
            actual = new java.util.HashSet<>();
            for (var instance : directory.lookup(target, group.zn.zero.net.ServerType.TCP)) {
                assertEquals(ServiceDiscoveredRpcRoutes.MARKER_VALUE, instance.metadata().get(ServiceDiscoveredRpcRoutes.MARKER_KEY));
                actual.add(instance.port());
            }
            if (actual.equals(expected)) return;
            Thread.sleep(20);
        } while (System.nanoTime() < deadline);
        assertEquals(expected, actual, "caller registry view after publish or withdraw");
    }

@TARGET_HELPER@''';

const _legacyRotation = r'''client.send(input);
                        String a = client.receive().get("instance").getAsString();
                        client.send(input);
                        String b = client.receive().get("instance").getAsString();
                        assertEquals(Set.of("first", "second"), new java.util.HashSet<>(java.util.List.of(a, b)));''';

const _legacyTarget =
    r'''    private static ServiceApplication discoveredTarget(final ServiceSettings settings, final String instance) throws Exception {
        return ServiceApplication.forProcess(@TARGET_PROCESS@, settings, ignored -> resources -> (subject, body) -> {
            assertEquals("alice", subject);
            var response = new com.google.gson.JsonObject();
            response.addProperty("instance", instance);
            return response;
        });
    }
''';

const _counters =
    r'''        var firstRuns = new java.util.concurrent.atomic.AtomicInteger();
        var secondRuns = new java.util.concurrent.atomic.AtomicInteger();
''';

const _typedCaller =
    r'''return ServiceBusiness.asynchronous((subject, body, context) ->
                                @CLASS@.call(context, @LINK@, new @CLASS@.Request(@REQUEST@))
                                        .thenApply(result -> {
                                            assertTrue(result instanceof @CLASS@.Response);
                                            return ServiceJson.parse("{\"ok\":true}");
                                        }));''';

const _typedRotation = r'''client.send(input);
                        assertTrue(client.receive().get("ok").getAsBoolean());
                        client.send(input);
                        assertTrue(client.receive().get("ok").getAsBoolean());
                        assertEquals(1, firstRuns.get());
                        assertEquals(1, secondRuns.get());''';

const _typedWithdrawal =
    r'''assertTrue(client.receive().get("ok").getAsBoolean());
                    assertEquals(2, firstRuns.get());
                    assertEquals(1, secondRuns.get());''';

const _typedTarget =
    r'''    private static ServiceApplication discoveredTarget(final ServiceSettings settings,
            final java.util.concurrent.atomic.AtomicInteger invoked) throws Exception {
        return ServiceApplication.forProcess(@TARGET_PROCESS@, settings, ignored -> resources -> {
            @CLASS@.Handler handler = (subject, request, context) -> {
                assertEquals("alice", subject);
                invoked.incrementAndGet();
                return java.util.concurrent.CompletableFuture.completedStage(new @CLASS@.Response(@RESPONSE@));
            };
            @TARGET_SETUP@
        });
    }
''';
