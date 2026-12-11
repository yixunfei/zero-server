/// 真实所选TCP/TLS或WS/WSS入口；未完成的业务阶段必须持续占用原有预算。
const serviceAsyncNetworkTestsJava = r'''
    @Test void asynchronousResultRetainsActualBudgetAfterResponseDeadline() throws Exception {
        var values = new LinkedHashMap<>(configured().snapshot());
        var spec = ServiceApplication.SERVICES.stream().filter(ServiceSpec::remote).findFirst().orElseThrow();
        values.put(spec.id() + ".runtime.network.requestTimeoutMillis", "20");
        values.put(spec.id() + ".runtime.network.maxInflight", "1");
        var settings = ServiceSettings.checked(values);
        var credentials = ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"), 10000);
        var actual = new java.util.concurrent.CompletableFuture<com.google.gson.JsonObject>();
        var entered = new java.util.concurrent.CompletableFuture<Void>();
        var calls = new java.util.concurrent.atomic.AtomicInteger();
        var business = ServiceBusiness.asynchronous((subject, request) -> {
            assertEquals("alice", subject); assertTrue(Thread.currentThread().isVirtual());
            if (calls.incrementAndGet() == 1) { entered.complete(null); return actual; }
            return java.util.concurrent.CompletableFuture.completedFuture(ServiceJson.success(new com.google.gson.JsonObject()));
        });
        try (var resources = new ServiceResources(spec, settings, credentials.subjects());
             var network = new ServiceNetwork(spec.id(), settings, credentials, resources, business)) {
            var transport = selected(spec.id(), settings);
            try (var client = new Client(spec.id(), settings, transport, network.port(transport))) {
                client.send(envelope(token, "{\"operation\":\"deferred\"}"));
                entered.get(5, java.util.concurrent.TimeUnit.SECONDS);
                assertEquals("REQUEST_DEADLINE_RESULT_UNKNOWN", client.receive().get("errorCode").getAsString());
                assertFalse(actual.isDone()); assertEquals(1, network.activeRequests()); assertEquals(1, calls.get());
                try (var rejected = new Client(spec.id(), settings, transport, network.port(transport))) {
                    rejected.send(envelope(token, "{\"operation\":\"deferred\"}"));
                    assertThrows(Exception.class, rejected::receive);
                    assertEquals(1, calls.get()); assertEquals(1, network.activeRequests());
                }
                actual.complete(ServiceJson.success(new com.google.gson.JsonObject()));
                assertEquals(0, network.activeRequests());
                client.send(envelope(token, "{\"operation\":\"after\"}"));
                assertTrue(client.receive().get("ok").getAsBoolean()); assertEquals(2, calls.get());
            } finally { actual.complete(ServiceJson.success(new com.google.gson.JsonObject())); }
        }
    }
    @Test void asynchronousFailureNeverClaimsWriteWasNotExecuted() throws Exception {
        var settings = configured(); var calls = new java.util.concurrent.atomic.AtomicInteger();
        var spec = ServiceApplication.SERVICES.stream().filter(ServiceSpec::remote).findFirst().orElseThrow();
        try (var app = new ServiceApplication(settings, ignored -> resources -> ServiceBusiness.asynchronous((subject, request) -> {
            calls.incrementAndGet();
            String operation = ServiceJson.string(request, "operation");
            if ("null".equals(operation)) return null;
            if ("throw".equals(operation)) throw new IllegalArgumentException("sensitive business detail");
            var failed = new java.util.concurrent.CompletableFuture<com.google.gson.JsonObject>();
            if ("cancel".equals(operation)) failed.cancel(false);
            else failed.completeExceptionally(new IllegalStateException("sensitive business detail"));
            return failed;
        }))) {
            var transport = selected(spec.id(), settings);
            try (var client = new Client(spec.id(), settings, transport, app.port(spec.id(), transport))) {
                client.send(envelope("x".repeat(43), "{\"operation\":\"throw\"}"));
                assertFalse(client.receive().get("ok").getAsBoolean()); assertEquals(0, calls.get());
                for (String operation : java.util.List.of("null", "throw", "cancel", "failed")) {
                    client.send(envelope(token, "{\"operation\":\"" + operation + "\"}"));
                    var response = client.receive();
                    assertEquals("SERVICE_UNAVAILABLE_RESULT_UNKNOWN", response.get("errorCode").getAsString());
                    assertEquals("business-completion", response.get("stage").getAsString());
                    assertEquals("query-original-operation-before-new-intent", response.get("recovery").getAsString());
                    assertFalse(response.toString().contains("sensitive"));
                }
                assertEquals(4, calls.get());
            }
        }
    }
    @Test void closeWaitsForActualAsynchronousCompletionAndResponseWrite() throws Exception {
        var settings = configured();
        var spec = ServiceApplication.SERVICES.stream().filter(ServiceSpec::remote).findFirst().orElseThrow();
        var credentials = ServiceCredentials.load(settings.text(spec.id() + ".credentialsFile"), 10000);
        var actual = new java.util.concurrent.CompletableFuture<com.google.gson.JsonObject>();
        var entered = new java.util.concurrent.CompletableFuture<Void>();
        try (var resources = new ServiceResources(spec, settings, credentials.subjects());
             var network = new ServiceNetwork(spec.id(), settings, credentials, resources,
                ServiceBusiness.asynchronous((subject, request) -> { entered.complete(null); return actual; }))) {
            var transport = selected(spec.id(), settings);
            try (var client = new Client(spec.id(), settings, transport, network.port(transport))) {
                client.send(envelope(token, "{\"operation\":\"deferred\"}"));
                entered.get(5, java.util.concurrent.TimeUnit.SECONDS);
                var closed = java.util.concurrent.CompletableFuture.runAsync(network::close);
                try {
                    assertThrows(java.util.concurrent.TimeoutException.class, () -> closed.get(50, java.util.concurrent.TimeUnit.MILLISECONDS));
                    assertFalse(actual.isDone()); assertEquals(1, network.activeRequests());
                } finally { actual.complete(ServiceJson.success(new com.google.gson.JsonObject())); }
                closed.get(5, java.util.concurrent.TimeUnit.SECONDS);
                assertTrue(client.receive().get("ok").getAsBoolean());
                assertEquals(0, network.activeRequests()); assertFalse(actual.isCancelled());
            } finally { actual.complete(ServiceJson.success(new com.google.gson.JsonObject())); }
        }
    }
''';
