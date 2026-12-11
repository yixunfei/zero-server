import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceWebIngressJava(Iterable<ServiceIngressPlan> routes) =>
    _webIngress.replaceFirst('@ROUTES@', [
      for (final route in routes)
        'Map.entry(new RouteKey(${jsonEncode(route.service)}, ${jsonEncode(route.link.ingressHttp!.method)}, ${jsonEncode(route.link.ingressHttp!.path)}), ${jsonEncode(route.contract.wireOperation)})',
    ].join(',\n        '));

const _webIngress = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.BoundedFrameHandler;
import group.zn.zero.net.RequestDeadline;
import group.zn.zero.net.error.NetErrorCode;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.nio.CharBuffer;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;

/** 已选择的 HTTP 入站路由。实际业务交给职责的共享预算及类型化端口。 @author zn */
final class ServiceWebIngress implements HttpRequestHandler.WithDeadline {
    private record RouteKey(String service, String method, String path) { }

    @FunctionalInterface
    interface Dispatch {
        CompletionStage<JsonObject> invoke(String operation, String subject, JsonObject request, RequestDeadline deadline);
    }

    private static final Map<RouteKey, String> OPERATIONS = Map.ofEntries(
        @ROUTES@);

    private final String service;
    private final ServiceCredentials credentials;
    private final BoundedFrameHandler budget;
    private final ScheduledExecutorService timer;
    private final long responseNanos;
    private final Dispatch dispatch;

    ServiceWebIngress(final String service, final ServiceCredentials credentials, final BoundedFrameHandler budget,
            final ScheduledExecutorService timer, final long responseMillis, final Dispatch dispatch) {
        this.service = service;
        this.credentials = credentials;
        this.budget = budget;
        this.timer = timer;
        responseNanos = TimeUnit.MILLISECONDS.toNanos(responseMillis);
        this.dispatch = dispatch;
    }

    @Override public CompletionStage<HttpResponse> handle(final HttpRequest request,
            final CompletionStage<Void> disconnected, final RequestDeadline deadline) {
        final CompletionStage<HttpResponse> actual;
        try {
            actual = budget.submit(deadline, () -> execute(request, deadline));
        } catch (ZeroException rejected) {
            return CompletableFuture.completedStage(rejection(rejected));
        } catch (java.util.concurrent.RejectedExecutionException unavailable) {
            return CompletableFuture.completedStage(error(503, "SERVICE_UNAVAILABLE"));
        }
        var observation = new CompletableFuture<HttpResponse>();
        try {
            var expiry = timer.schedule(() -> observation.complete(error(504, "REQUEST_DEADLINE_RESULT_UNKNOWN")),
                    Math.min(responseNanos, deadline.remainingNanos()), TimeUnit.NANOSECONDS);
            actual.whenComplete((response, failure) -> {
                expiry.cancel(false);
                if (failure == null) observation.complete(response);
                else if (failure instanceof ZeroException rejected) observation.complete(rejection(rejected));
                else observation.complete(error(500, "SERVICE_UNAVAILABLE_RESULT_UNKNOWN"));
            });
        } catch (java.util.concurrent.RejectedExecutionException unavailable) {
            observation.complete(error(503, "SERVICE_UNAVAILABLE_RESULT_UNKNOWN"));
        }
        disconnected.whenComplete((ignored, failure) -> observation.cancel(false));
        return observation.minimalCompletionStage();
    }

    private CompletionStage<HttpResponse> execute(final HttpRequest request, final RequestDeadline deadline) {
        final String subject;
        try {
            String authorization = header(request, "authorization");
            if (authorization == null || !authorization.regionMatches(true, 0, "Bearer ", 0, 7)) {
                throw new IllegalArgumentException("AUTHENTICATION_FAILED");
            }
            subject = credentials.authenticate(authorization.substring(7));
        } catch (IllegalArgumentException invalidIdentity) {
            return CompletableFuture.completedStage(error(401, "AUTHENTICATION_FAILED"));
        }
        String operation = OPERATIONS.get(new RouteKey(service, request.method(), request.uri()));
        if (operation == null) {
            boolean knownPath = OPERATIONS.keySet().stream()
                    .anyMatch(route -> route.service().equals(service) && route.path().equals(request.uri()));
            return CompletableFuture.completedStage(error(knownPath ? 405 : 404,
                    knownPath ? "METHOD_NOT_SELECTED" : "ROUTE_NOT_SELECTED"));
        }
        var body = request.body();
        if ("POST".equals(request.method()) && !jsonContentType(header(request, "content-type"))) {
            return CompletableFuture.completedStage(error(415, "JSON_CONTENT_TYPE_REQUIRED"));
        }
        var envelope = new JsonObject();
        envelope.addProperty("operation", operation);
        try {
            if ("GET".equals(request.method())) {
                if (body.length != 0) throw new IllegalArgumentException("INVALID_REQUEST");
                envelope.add("payload", new JsonObject());
            } else {
                String payload = StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(body)).toString();
                envelope.add("payload", ServiceJson.parse(payload));
            }
            deadline.requireRemaining();
            return dispatch.invoke(operation, subject, envelope, deadline).thenApply(ServiceWebIngress::result);
        } catch (IllegalArgumentException | CharacterCodingException invalid) {
            return CompletableFuture.completedStage(error(400, "INVALID_REQUEST"));
        }
    }

    private static String header(final HttpRequest request, final String name) {
        return request.headers().entrySet().stream().filter(entry -> name.equalsIgnoreCase(entry.getKey()))
                .map(Map.Entry::getValue).findFirst().orElse(null);
    }

    private static boolean jsonContentType(final String type) {
        return "application/json".equalsIgnoreCase(type) || "application/json; charset=utf-8".equalsIgnoreCase(type);
    }

    private static HttpResponse result(final JsonObject value) {
        var code = value.get("errorCode");
        if (code != null && "OPERATION_NOT_IMPLEMENTED".equals(code.getAsString())) {
            return error(501, "OPERATION_NOT_IMPLEMENTED");
        }
        return response(200, value);
    }

    private static HttpResponse rejection(final ZeroException failure) {
        if (failure.errorCode() == NetErrorCode.INBOUND_OVERFLOW) return error(503, "INBOUND_OVERFLOW");
        if (failure.errorCode() == NetErrorCode.REQUEST_TIMEOUT) return error(504, "REQUEST_DEADLINE_RESULT_UNKNOWN");
        return error(503, "SERVICE_UNAVAILABLE");
    }

    private static HttpResponse error(final int status, final String code) {
        return response(status, ServiceJson.error(code));
    }

    private static HttpResponse response(final int status, final JsonObject value) {
        var headers = Map.of("content-type", "application/json", "cache-control", "no-store");
        try {
            var encoded = StandardCharsets.UTF_8.newEncoder().encode(CharBuffer.wrap(value.toString()));
            if (encoded.remaining() <= ServiceJson.TEXT_BYTES) {
                byte[] bytes = new byte[encoded.remaining()];
                encoded.get(bytes);
                return new HttpResponse(status, headers, bytes);
            }
        } catch (CharacterCodingException invalid) {
            // 响应不可表示时用固定错误，避免泄漏用户载荷或误报成功。
            return invalidResponse(headers);
        }
        return invalidResponse(headers);
    }

    private static HttpResponse invalidResponse(final Map<String, String> headers) {
        return new HttpResponse(500, headers, "{\"errorCode\":\"RESPONSE_NOT_REPRESENTABLE_RESULT_UNKNOWN\"}"
                .getBytes(StandardCharsets.UTF_8));
    }
}
''';
