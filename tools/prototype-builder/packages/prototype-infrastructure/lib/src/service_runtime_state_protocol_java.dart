/// 原业务意图/收据协议共用，调用方查询与owner入口不能各自解释同一字段。
const serviceStateProtocolJava = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.ownership.CommitResult;
import group.zn.zero.ownership.OwnedStateService;
import group.zn.zero.ownership.OwnershipException;
import group.zn.zero.ownership.StateVersion;
import java.util.Optional;
import java.util.Set;

/** 固定状态适配协议；无provider、重试或身份推断，不代表业务规则已实现。 @author zn */
final class ServiceStateProtocol {
    private ServiceStateProtocol() { }
    static OwnedStateService.Intent intent(final String trustedSubject, final JsonObject request) {
        ServiceJson.keys(request, Set.of("operation", "action", "requestId", "expectedVersion", "input"));
        String operation = ServiceJson.string(request, "operation");
        if (!"commit".equals(operation) && !"receipt".equals(operation)) throw new IllegalArgumentException("invalid state operation");
        return new OwnedStateService.Intent(trustedSubject, ServiceJson.string(request, "action"),
                ServiceJson.string(request, "requestId"), new StateVersion(ServiceJson.longValue(request, "expectedVersion", 0, Long.MAX_VALUE)),
                ServiceJson.string(request, "input"));
    }
    static JsonObject response(final Optional<CommitResult<String>> result) {
        var body = new JsonObject();
        body.addProperty("status", result.map(value -> value.replayed() ? "REPLAYED" : "COMMITTED").orElse("UNOBSERVED"));
        result.ifPresent(value -> {
            body.addProperty("version", Long.toString(value.newVersion().value())); body.addProperty("response", value.payload());
        });
        return ServiceJson.success(body);
    }
    static JsonObject failure(final OwnershipException failure) {
        var body = ServiceJson.error(failure.errorCode().code());
        body.addProperty("recovery", "query-original-operation-before-new-intent"); return body;
    }
}
''';
