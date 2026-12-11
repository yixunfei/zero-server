/// 默认入口的最小业务示例；自定义工厂不注入此实现，不承担资源生命周期。
String serviceDefaultCallsJava(
        {required bool bound, required bool direct, required bool typedState}) =>
    _source
        .replaceAll('@STATE_BINDINGS@', bound ? _stateBindings : '')
        .replaceAll('@LEGACY_STATE@',
            typedState ? ' && !ServiceTypedStateBindings.uses(link.id())' : '')
        .replaceAll('@HTTP_INSPECT@', direct ? _inspect : '')
        .replaceAll('@CALL_SELECTION@', direct ? _directSelection : '')
        .replaceAll('@CALL_FILTER@', direct && !bound ? _directOnly : '')
        .replaceAll(
            '@CALL_RESPONSE@',
            direct
                ? 'direct ? response.exceptionally(DefaultServiceCalls::directFailure) : response'
                : 'response')
        .replaceAll('@DIRECT_FAILURE@', direct ? _directFailure : '');

const _stateBindings = r'''
        for (String domain : resources.spec().stateDomains()) {
            if (ServiceCallRuntime.links().stream().anyMatch(link -> domain.equals(link.stateDomainRef())
                    && resources.spec().id().equals(link.target())@LEGACY_STATE@)) {
                resources.state(domain).bind(Set.of("replace"),
                        (intent, previous) -> new group.zn.zero.ownership.OwnedStateService.Change(intent.input(), "stored"));
            }
        }''';

const _inspect = r'''
            if ("inspect".equals(ServiceJson.string(request, "operation")) && request.size() == 1
                    && ServiceCallRuntime.links().stream().anyMatch(link -> link.directTransport() != null
                            && link.target().equals(resources.spec().id()) && link.operations().contains("inspect"))) {
                var result = new com.google.gson.JsonObject();
                result.addProperty("service", resources.spec().id());
                return java.util.concurrent.CompletableFuture.completedStage(ServiceJson.success(result));
            }''';

const _directSelection = r'''
            boolean direct = ServiceCallRuntime.links().stream().anyMatch(link -> link.directTransport() != null
                    && selected.equals(link.id()) && resources.spec().id().equals(link.source()));''';

const _directOnly = r'''
            if (!direct) {
                return java.util.concurrent.CompletableFuture.completedStage(ServiceJson.error("OPERATION_NOT_SELECTED"));
            }''';

const _directFailure = r'''
    private static com.google.gson.JsonObject directFailure(final Throwable failure) {
        Throwable cause = failure;
        while (cause instanceof java.util.concurrent.CompletionException && cause.getCause() != null) cause = cause.getCause();
        if (cause instanceof group.zn.zero.core.error.ZeroException error
                && error.errorCode() instanceof group.zn.zero.rpc.error.RpcErrorCode) {
            return ServiceJson.error(error.code());
        }
        throw new java.util.concurrent.CompletionException(cause);
    }
''';

const _source = r'''package group.zn.zero.prototype;

import java.util.Set;

/** 演示已选服务调用。真实业务规则和细粒度权限由用户的工厂提供。 @author zn */
final class DefaultServiceCalls {
    private DefaultServiceCalls() { }
    static ServiceBusiness create(final ServiceResources resources) {
        if (!resources.spec().remote()) return new DefaultServiceBusiness(resources);@STATE_BINDINGS@
        var ordinary = new DefaultServiceBusiness(resources);
        return ServiceBusiness.asynchronous((subject, request, context) -> {@HTTP_INSPECT@
            if (!"call".equals(ServiceJson.string(request, "operation"))) return ordinary.executeAsync(subject, request, context);
            if (!request.keySet().equals(Set.of("operation", "link", "request")) || !request.get("request").isJsonObject()) {
                throw new IllegalArgumentException("call example requires operation/link/request");
            }
            String selected = ServiceJson.string(request, "link");@CALL_SELECTION@@CALL_FILTER@
            var response = context.call(selected, request.getAsJsonObject("request"));
            return @CALL_RESPONSE@;
        });
    }@DIRECT_FAILURE@
}
''';
