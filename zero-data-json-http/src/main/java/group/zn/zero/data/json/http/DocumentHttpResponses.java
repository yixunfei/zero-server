package group.zn.zero.data.json.http;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ErrorCode;
import group.zn.zero.data.json.StrictDocumentJson;
import group.zn.zero.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.util.LinkedHashMap;

/** 统一错误及 HTTP 状态映射；无状态、线程安全。 @author zn */
final class DocumentHttpResponses {
    private DocumentHttpResponses() { }

    static HttpResponse error(final DocumentHttpErrorCode error, final String trace) {
        return error(error.status(), error, trace);
    }

    static HttpResponse error(final int status, final ErrorCode error, final String trace) {
        var result = new JsonObject();
        result.addProperty("ok", false);
        result.addProperty("errorCode", error.code());
        return response(status, result.toString(), trace);
    }

    static HttpResponse api(final String output, final String trace) {
        var object = StrictDocumentJson.parse(output);
        if (!object.has("ok") || !object.get("ok").isJsonPrimitive()
                || !object.getAsJsonPrimitive("ok").isBoolean()) {
            throw new IllegalArgumentException("invalid document API response");
        }
        if (object.get("ok").getAsBoolean()) return response(200, output, trace);
        if (!object.has("errorCode") || !object.get("errorCode").isJsonPrimitive()
                || !object.getAsJsonPrimitive("errorCode").isString()) {
            throw new IllegalArgumentException("invalid document API response");
        }
        int status = switch (object.get("errorCode").getAsString()) {
            case "ZERO-DOCUMENT-INVALID-REQUEST" -> 400;
            case "ZERO-DOCUMENT-DOMAIN-NOT-FOUND", "ZERO-DOCUMENT-NOT-FOUND" -> 404;
            case "ZERO-DOCUMENT-VERSION-CONFLICT", "ZERO-DOCUMENT-IDEMPOTENCY-CONFLICT" -> 409;
            case "ZERO-DOCUMENT-READ-FAILED", "ZERO-DOCUMENT-WRITE-UNKNOWN" -> 503;
            default -> 500;
        };
        return response(status, output, trace);
    }

    private static HttpResponse response(final int status, final String body, final String trace) {
        var headers = new LinkedHashMap<String, String>();
        headers.put("content-type", "application/json; charset=utf-8");
        headers.put("cache-control", "no-store");
        headers.put("x-content-type-options", "nosniff");
        headers.put("x-trace-id", trace);
        if (status == 401) headers.put("www-authenticate", "Bearer");
        if (status == 405) headers.put("allow", "POST");
        return new HttpResponse(status, headers, body.getBytes(StandardCharsets.UTF_8));
    }
}
