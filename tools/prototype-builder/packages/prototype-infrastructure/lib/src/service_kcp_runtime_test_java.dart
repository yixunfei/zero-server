import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'service_operation_test_java.dart';

String serviceKcpRuntimeTests(ServiceIngressPlan route) => _tests
    .replaceAll('@ROLE@', jsonEncode(route.service))
    .replaceAll('@REGISTER_OK@', route.targetModuleRef == null ? 'return business;' : _registerOk)
    .replaceAll('@REGISTER_FAILED@', route.targetModuleRef == null ? 'return failed;' : _registerFailed)
    .replaceAll('@PORT@', jsonEncode(route.link.targetPortRef))
    .replaceAll('@OPERATION@', jsonEncode(route.contract.wireOperation))
    .replaceAll('@REQUEST@', jsonEncode(jsonEncode({
      'operation': route.contract.wireOperation,
      'payload': operationProbeFields(route.contract.request),
    })))
    .replaceAll('@RESULT@', jsonEncode(jsonEncode({
      'payload': operationProbeFields(route.contract.response),
    })));

const _tests = r'''    @Test void kcpApplicationAuthenticatesAndDispatchesTheSelectedPort() throws Exception {
        var settings = configured();
        var calls = new java.util.concurrent.atomic.AtomicInteger();
        var input = ServiceJson.parse(@REQUEST@);
        var expected = ServiceJson.parse(@RESULT@);
        ServiceBusiness business = ServiceBusiness.asynchronous((subject, request, context) -> {
            assertEquals("alice", subject);
            assertEquals(input, request);
            assertTrue(context.remainingNanos() > 0);
            calls.incrementAndGet();
            return java.util.concurrent.CompletableFuture.completedStage(expected);
        });
        int tcp;
        int udp;
        try (var app = new ServiceApplication(settings, id -> resources -> {
            if (!@ROLE@.equals(id)) return new DefaultServiceBusiness(resources);
            @REGISTER_OK@
        })) {
            tcp = app.port(@ROLE@, group.zn.zero.net.ServerType.KCP);
            assertTrue(tcp > 0);
            try (var probe = new KcpTestPeer(settings, tcp, token)) {
                udp = probe.udp();
                assertTrue(udp > 0);
                var missing = input.deepCopy();
                missing.remove("payload");
                assertKcpError("INVALID_OR_UNAUTHORIZED_REQUEST", probe.call(missing));
                var unknown = input.deepCopy();
                unknown.addProperty("operation", "unselected");
                assertKcpError("INVALID_OR_UNAUTHORIZED_REQUEST", probe.call(unknown));
                var envelope = new com.google.gson.JsonObject();
                envelope.add("request", input);
                envelope.addProperty("token", "forged");
                assertKcpError("INVALID_OR_UNAUTHORIZED_REQUEST", probe.envelope(envelope));
                assertEquals(expected, probe.call(input));
                assertEquals(1, calls.get());
            }
        }
        try (var tcpProbe = new java.net.ServerSocket(); var udpProbe = new java.net.DatagramSocket(null)) {
            tcpProbe.bind(new java.net.InetSocketAddress("127.0.0.1", tcp));
            udpProbe.bind(new java.net.InetSocketAddress("127.0.0.1", udp));
        }
    }

    @Test void kcpMissingHandlerAndFrameworkFailureStayExplicit() throws Exception {
        var settings = configured();
        var input = ServiceJson.parse(@REQUEST@);
        try (var app = new ServiceApplication(settings)) {
            int port = app.port(@ROLE@, group.zn.zero.net.ServerType.KCP);
            try (var probe = new KcpTestPeer(settings, port, token)) {
                assertKcpError("OPERATION_NOT_IMPLEMENTED", probe.call(input));
            }
        }
        ServiceBusiness failed = ServiceBusiness.asynchronous((subject, request, context) ->
                java.util.concurrent.CompletableFuture.failedStage(new IllegalStateException("fixture")));
        try (var app = new ServiceApplication(settings, id -> resources -> {
            if (!@ROLE@.equals(id)) return new DefaultServiceBusiness(resources);
            @REGISTER_FAILED@
        })) {
            int port = app.port(@ROLE@, group.zn.zero.net.ServerType.KCP);
            try (var probe = new KcpTestPeer(settings, port, token)) {
                assertKcpError("SERVICE_UNAVAILABLE_RESULT_UNKNOWN", probe.call(input));
            }
        }
    }

    @Test void kcpValidatesUdpAndRollsBackWhenTheDatagramPortIsBusy() throws Exception {
        var settings = configured();
        String prefix = @ROLE@ + ".kcp";
        for (String value : java.util.List.of("localhost", "0.0.0.0", "::", "*")) {
            assertThrows(IllegalArgumentException.class, () -> ServiceEndpoints.validateSetting(prefix + ".host", value));
        }
        for (String value : java.util.List.of("-1", "65536", "01", "abc")) {
            assertThrows(IllegalArgumentException.class, () -> ServiceEndpoints.validateSetting(prefix + ".dataPort", value));
        }
        var values = new java.util.LinkedHashMap<>(settings.snapshot());
        values.put(@ROLE@ + ".runtime.network.maxConnections", "65537");
        assertThrows(IllegalArgumentException.class, () -> ServiceNetwork.prepare(@ROLE@, ServiceSettings.checked(values)));
        values.put(@ROLE@ + ".runtime.network.maxConnections", "4");
        var loopback = java.net.InetAddress.getByName("127.0.0.1");
        try (var udp = new java.net.DatagramSocket(0, loopback)) {
            values.put(prefix + ".dataPort", Integer.toString(udp.getLocalPort()));
            assertThrows(RuntimeException.class, () -> new ServiceApplication(ServiceSettings.checked(values)));
        }
        try (var recovered = new ServiceApplication(ServiceSettings.checked(values))) {
            assertTrue(recovered.port(@ROLE@, group.zn.zero.net.ServerType.KCP) > 0);
        }
    }

    private static void assertKcpError(final String code, final com.google.gson.JsonObject value) {
        assertEquals(code, ServiceJson.string(value, "errorCode"));
    }

    private static final class KcpTestPeer implements AutoCloseable {
        private final group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors execution;
        private final ServiceKcpControl control;
        private final group.zn.zero.net.kcp.KcpClient client;
        private final java.util.concurrent.ArrayBlockingQueue<group.zn.zero.protocol.ProtocolFrame> replies =
                new java.util.concurrent.ArrayBlockingQueue<>(2);
        private long sequence;

        KcpTestPeer(final ServiceSettings settings, final int port, final String token) throws Exception {
            var trust = ServiceTestTls.client(settings, @ROLE@ + ".kcp");
            var timeout = java.time.Duration.ofSeconds(5);
            control = ServiceKcpControl.open("127.0.0.1", port, trust, token, timeout);
            execution = group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors.remoteIo("kcp-client-test");
            client = new group.zn.zero.net.kcp.KcpClient(control.connectInfo(), execution.remoteIoExecutor(),
                    (connection, frame) -> {
                        assertTrue(replies.offer(frame));
                        return java.util.concurrent.CompletableFuture.completedStage(java.util.List.of());
                    }, new group.zn.zero.net.ConnectionListener() { }, null);
            try { client.connect().toCompletableFuture().get(5, java.util.concurrent.TimeUnit.SECONDS); }
            catch (Exception | Error failure) {
                try { close(); } catch (Exception cleanup) { failure.addSuppressed(cleanup); }
                throw failure;
            }
        }

        int udp() { return control.connectInfo().port(); }

        com.google.gson.JsonObject call(final com.google.gson.JsonObject body) throws Exception {
            return exchange(ServiceKcpControl.request(++sequence, body));
        }

        com.google.gson.JsonObject envelope(final com.google.gson.JsonObject body) throws Exception {
            return exchange(ServiceProtocol.encode(++sequence, body.toString()));
        }

        private com.google.gson.JsonObject exchange(final group.zn.zero.protocol.ProtocolFrame frame) throws Exception {
            client.sendFrame(frame).toCompletableFuture().get(5, java.util.concurrent.TimeUnit.SECONDS);
            var incoming = replies.poll(5, java.util.concurrent.TimeUnit.SECONDS);
            assertNotNull(incoming);
            var decoded = ServiceProtocol.decode(incoming);
            assertEquals(sequence, decoded.id());
            return ServiceJson.parse(decoded.json());
        }

        @Override public void close() throws Exception {
            try {
                client.close().toCompletableFuture().get(5, java.util.concurrent.TimeUnit.SECONDS);
            } finally {
                try { control.close(); } finally { execution.close(); }
            }
        }
    }

''';

const _registerOk = r'''resources.bindRequestPort(@PORT@, @OPERATION@, business);
            assertThrows(IllegalArgumentException.class, () -> resources.bindRequestPort(@PORT@, @OPERATION@, business));
            assertThrows(IllegalArgumentException.class, () -> resources.bindRequestPort("unselected", @OPERATION@, business));
            return (subject, request) -> { throw new AssertionError("module reached role"); };''';

const _registerFailed = r'''resources.bindRequestPort(@PORT@, @OPERATION@, failed);
            return new DefaultServiceBusiness(resources);''';
