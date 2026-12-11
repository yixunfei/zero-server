import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

String serviceTypedStateBindingsJava(Iterable<ServiceCallLink> calls) {
  final entries = [
    for (final call in calls)
      if (call.typedStateOwner case final binding?)
        'Map.entry(${jsonEncode(call.id)}, ${jsonEncode(binding.operation.name)})',
  ];
  final remote = calls.any((call) =>
      call.typedStateOwner != null && call.transport == ServiceCallTransport.kafka);
  return _adapter
      .replaceAll('@OPERATIONS@', entries.join(',\n            '))
      .replaceAll('@REMOTE_COMMIT@', remote ? _remoteCommit : '');
}

const _remoteCommit = r'''
    static boolean allowsRemoteCommit(final String link, final String operation) {
        return "commit".equals(operation) && writes(link);
    }
''';

String serviceTypedStateBindingsTestJava(ServiceCallLink call) => _test
    .replaceAll('@LINK@', jsonEncode(call.id))
    .replaceAll('@OPERATION@', jsonEncode(call.typedStateOwner!.operation.name));

const _test = r'''package group.zn.zero.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.OwnershipErrorCode;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** A selected link keeps the full original state intent and existing machine errors. @author zn */
class ServiceTypedStateBindingsTest {
    @Test void preservesIntentAndRepresentsUnobservedReceipt() {
        var typed = ServiceJson.parse("{\"operation\":\"selected\",\"payload\":{\"action\":\"fixture\","
                + "\"requestId\":\"intent-1\",\"expectedVersion\":7,\"input\":\"original\"}}");
        var raw = ServiceTypedStateBindings.intent(@LINK@, typed);
        assertEquals(@OPERATION@, ServiceJson.string(raw, "operation"));
        var intent = ServiceStateProtocol.intent("trusted", raw);
        assertEquals("trusted", intent.subject());
        assertEquals("intent-1", intent.requestId());
        assertEquals("original", intent.input());
        assertEquals(7, intent.expectedVersion().value());
        assertEquals("selected", ServiceJson.string(typed, "operation"));
        var absent = ServiceTypedStateBindings.result(ServiceStateProtocol.response(java.util.Optional.empty()))
                .getAsJsonObject("payload");
        assertEquals("UNOBSERVED", ServiceJson.string(absent, "status"));
        assertEquals(0, ServiceOperationDispatch.integer(absent, "version"));
        assertEquals("", ServiceJson.string(absent, "response"));
        var failure = assertThrows(ZeroException.class, () -> ServiceTypedStateBindings.result(
                ServiceJson.error(OwnershipErrorCode.STALE_FENCE.code())));
        assertEquals(OwnershipErrorCode.STALE_FENCE, failure.errorCode());
    }
}
''';

const _adapter = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.OwnershipErrorCode;
import group.zn.zero.rpc.error.RpcErrorCode;
import java.util.Map;

/** Preserves the typed wire contract and adapts only its explicit state intent. @author zn */
final class ServiceTypedStateBindings {
    private static final Map<String, String> OPERATIONS = Map.ofEntries(
            @OPERATIONS@);

    private ServiceTypedStateBindings() { }

    static boolean uses(final String link) { return OPERATIONS.containsKey(link); }

    static boolean writes(final String link) { return "commit".equals(OPERATIONS.get(link)); }@REMOTE_COMMIT@

    static JsonObject intent(final String link, final JsonObject typed) {
        var raw = typed.getAsJsonObject("payload").deepCopy();
        raw.addProperty("expectedVersion", Long.toString(ServiceOperationDispatch.integer(raw, "expectedVersion")));
        raw.addProperty("operation", OPERATIONS.get(link));
        return raw;
    }

    static JsonObject result(final JsonObject raw) {
        if (raw.has("errorCode")) throw stateFailure(ServiceJson.string(raw, "errorCode"));
        var body = raw.getAsJsonObject("result");
        var status = ServiceJson.string(body, "status");
        var payload = new JsonObject();
        payload.addProperty("status", status);
        if ("UNOBSERVED".equals(status)) {
            payload.addProperty("version", 0);
            payload.addProperty("response", "");
        } else {
            if (!"COMMITTED".equals(status) && !"REPLAYED".equals(status)) {
                throw ZeroException.of(RpcErrorCode.HANDLER_FAILED);
            }
            payload.addProperty("version", ServiceJson.longValue(body, "version", 0, Long.MAX_VALUE));
            payload.addProperty("response", ServiceJson.string(body, "response"));
        }
        var typed = new JsonObject();
        typed.add("payload", payload);
        return typed;
    }

    private static ZeroException stateFailure(final String code) {
        for (var known : OwnershipErrorCode.values()) {
            if (known.code().equals(code)) return ZeroException.of(known);
        }
        if ("STATE_RULES_REQUIRED".equals(code)) {
            return ZeroException.of(RpcErrorCode.HANDLER_FAILED, "state mutation rules required", null);
        }
        return ZeroException.of(RpcErrorCode.INVALID_REQUEST);
    }
}
''';
