import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

String serviceOperationClass(OperationContract contract) =>
    serviceProtocolJavaClass('Operation', contract.id);

String serviceProtocolJavaClass(String prefix, String id) {
  final suffix = id.split('').map((character) => switch (character) {
        '.' => '_0',
        '-' => '_1',
        '_' => '_2',
        _ when character != character.toLowerCase() =>
          '_${character.toLowerCase()}',
        _ => character,
      });
  return '${prefix}_${suffix.join()}';
}

Map<String, String> serviceOperationJavaFiles(List<ServiceCallLink> calls,
    {List<ServiceIngressPlan> ingress = const []}) {
  final selected =
      calls.where((call) => call.operationContract != null).toList();
  if (selected.isEmpty && ingress.isEmpty) return const {};
  final contracts = {
    for (final call in selected)
      call.operationContract!.id: call.operationContract!,
  };
  final synchronous =
      selected.where((call) => call.waitsSynchronously).toList();
  final synchronousContracts =
      synchronous.map((call) => call.operationContract!.id).toSet();
  final moduleContracts = {
    for (final call in selected)
      if (call.needsUserPortHandler) call.operationContract!.id,
    for (final route in ingress)
      if (route.targetModuleRef != null) route.contract.id,
  };
  final internalContracts = contracts.keys.toSet();
  final ingressContracts = {for (final route in ingress) route.contract.id};
  for (final route in ingress) {
    contracts.putIfAbsent(route.contract.id, () => route.contract);
  }
  final entries = [
    for (final call in selected)
      'case ${jsonEncode(call.id)} -> new Binding(${call.portLink!.requestBinding!.deadlineMillis}, '
          '${serviceOperationClass(call.operationContract!)}::decodeRequest, '
          '${serviceOperationClass(call.operationContract!)}::decodeResult);',
  ];
  return {
    'ServiceOperationDispatch.java': _dispatch
        .replaceFirst('@BINDINGS@', entries.join('\n            '))
        .replaceFirst('@INGRESS@',
            ingress.isEmpty ? '' : _listenerDispatch(ingress, contracts.keys))
        .replaceFirst(
            '@SYNCHRONOUS_LINKS@',
            synchronous.isEmpty
                ? ''
                : _synchronousLinks.replaceFirst('@LINKS@',
                    synchronous.map((call) => jsonEncode(call.id)).join(', ')))
        .replaceFirst(
            '@OPERATIONS@',
            contracts.values
                .map((item) => jsonEncode(item.wireOperation))
                .join(', ')),
    for (final contract in contracts.values)
      '${serviceOperationClass(contract)}.java': _operationJava(contract,
          synchronous: synchronousContracts.contains(contract.id),
          internal: internalContracts.contains(contract.id),
          modulePort: moduleContracts.contains(contract.id),
          ingress: ingressContracts.contains(contract.id)),
  };
}

String serviceProtocolRecordFields(List<OperationField> fields) => fields
    .map((field) => '${switch (field.type) {
          OperationFieldType.text => 'String',
          OperationFieldType.integer => 'long',
          OperationFieldType.boolean => 'boolean',
        }} field_${field.name}')
    .join(', ');
String serviceProtocolFieldKeys(List<OperationField> fields) =>
    fields.map((field) => jsonEncode(field.name)).join(', ');
String serviceProtocolReadFields(
        List<OperationField> fields, String dispatch) =>
    fields
        .map((field) => '${switch (field.type) {
              OperationFieldType.text => 'ServiceJson.string',
              OperationFieldType.integer => '$dispatch.integer',
              OperationFieldType.boolean => '$dispatch.bool',
            }}(payload, ${jsonEncode(field.name)})')
        .join(', ');
String serviceProtocolWriteFields(
        List<OperationField> fields, String parameter) =>
    fields
        .map((field) =>
            'payload.addProperty(${jsonEncode(field.name)}, $parameter.field_${field.name}());')
        .join('\n        ');
String _operationJava(OperationContract contract,
    {required bool synchronous,
    required bool internal,
    required bool modulePort,
    required bool ingress}) {
  return _operation
      .replaceFirst('@MODULE_PORT@', modulePort ? _modulePort : '')
      .replaceAll(
          '@CLIENT@',
          internal
              ? '$_internalClient${synchronous ? ingress ? _synchronousClient.replaceFirst('private static JsonObject encodeRequest', 'public static JsonObject encodeRequest') : _synchronousClient : ingress ? _ingressClient : ''}'
              : _encodeIngressRequest)
      .replaceAll('@RESULT_VISIBILITY@', ingress ? 'public ' : '')
      .replaceAll(
          '@ASYNC_RESULT@',
          synchronous || ingress
              ? 'return envelope;'
              : 'return context.call(link, envelope).thenApply(@CLASS@::decodeResult);')
      .replaceAll('@CLASS@', serviceOperationClass(contract))
      .replaceAll('@OPERATION@', jsonEncode(contract.wireOperation))
      .replaceAll(
          '@REQUEST_FIELDS@', serviceProtocolRecordFields(contract.request))
      .replaceAll(
          '@RESPONSE_FIELDS@', serviceProtocolRecordFields(contract.response))
      .replaceAll('@REQUEST_KEYS@', serviceProtocolFieldKeys(contract.request))
      .replaceAll(
          '@RESPONSE_KEYS@', serviceProtocolFieldKeys(contract.response))
      .replaceAll(
          '@REQUEST_READ@',
          serviceProtocolReadFields(
              contract.request, 'ServiceOperationDispatch'))
      .replaceAll(
          '@RESPONSE_READ@',
          serviceProtocolReadFields(
              contract.response, 'ServiceOperationDispatch'))
      .replaceAll('@REQUEST_WRITE@',
          serviceProtocolWriteFields(contract.request, 'request'))
      .replaceAll('@RESPONSE_WRITE@',
          serviceProtocolWriteFields(contract.response, 'response'))
      .replaceAll('@ERROR_CODES@', contract.errors.map(jsonEncode).join(', '));
}

const _dispatch = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.Set;
import java.util.function.Consumer;

/** Explicit link bindings for the selected operation protocols. @author zn */
final class ServiceOperationDispatch {
    private static final Set<String> OPERATIONS = Set.of(@OPERATIONS@);
    private ServiceOperationDispatch() { }

    record Binding(int deadlineMillis, Consumer<JsonObject> validateRequest, Consumer<JsonObject> validateResult) { }

    static Binding binding(final String id) {
        return switch (id) {
            @BINDINGS@
            default -> null;
        };
    }

@INGRESS@@SYNCHRONOUS_LINKS@    static boolean isOperation(final String operation) { return OPERATIONS.contains(operation); }

    static boolean isBoundRequest(final JsonObject request) {
        var operation = request.get("operation");
        return operation != null && operation.isJsonPrimitive() && operation.getAsJsonPrimitive().isString()
                && isOperation(operation.getAsString());
    }

''' +
    serviceProtocolPayloadReadersJava +
    r'''}
''';

const serviceProtocolPayloadReadersJava =
    r'''    static JsonObject object(final JsonObject parent, final String key) {
        var value = parent.get(key);
        if (value == null || !value.isJsonObject()) throw new IllegalArgumentException("INVALID_REQUEST");
        return value.getAsJsonObject();
    }

    static long integer(final JsonObject parent, final String key) {
        var value = parent.get(key);
        if (value == null || !value.isJsonPrimitive() || !value.getAsJsonPrimitive().isNumber()) {
            throw new IllegalArgumentException("INVALID_REQUEST");
        }
        try { return value.getAsBigDecimal().longValueExact(); }
        catch (ArithmeticException | NumberFormatException failure) {
            throw new IllegalArgumentException("INVALID_REQUEST");
        }
    }

    static boolean bool(final JsonObject parent, final String key) {
        var value = parent.get(key);
        if (value == null || !value.isJsonPrimitive() || !value.getAsJsonPrimitive().isBoolean()) {
            throw new IllegalArgumentException("INVALID_REQUEST");
        }
        return value.getAsBoolean();
    }
''';

const _synchronousLinks =
    r'''    private static final Set<String> SYNCHRONOUS_LINKS = Set.of(@LINKS@);

    static boolean waitsSynchronously(final String id) { return id != null && SYNCHRONOUS_LINKS.contains(id); }

''';

const _operation = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonPrimitive;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletionStage;

/** Generated types and adapters for one versioned operation contract. @author zn */
public final class @CLASS@ {
    public static final String OPERATION = @OPERATION@;
    private static final JsonPrimitive SELECTOR = new JsonPrimitive(OPERATION);
    private static final Set<String> ERROR_CODES = Set.of(@ERROR_CODES@);
    private @CLASS@() { }

    public record Request(@REQUEST_FIELDS@) { }
    public sealed interface Result permits Response, Failure { }
    public record Response(@RESPONSE_FIELDS@) implements Result { }
    public record Failure(String code) implements Result {
        public Failure {
            if (code == null || !ERROR_CODES.contains(code)) throw new IllegalArgumentException("UNDECLARED_OPERATION_ERROR");
        }
    }

    @FunctionalInterface
    public interface Handler {
        CompletionStage<Result> handle(String trustedSubject, Request request, ServiceCallContext context);
    }

    /** Attach a user handler to a target service factory, delegating other operations to its business. */
    public static ServiceBusiness bind(final Handler handler, final ServiceBusiness fallback) {
        Objects.requireNonNull(handler, "handler");
        Objects.requireNonNull(fallback, "fallback");
        return ServiceBusiness.asynchronous((subject, request, context) -> {
            if (!SELECTOR.equals(request.get("operation"))) return fallback.executeAsync(subject, request, context);
            return handler.handle(subject, decodeRequest(request), context).thenApply(@CLASS@::encodeResult);
        });
    }

@MODULE_PORT@@CLIENT@Objects.requireNonNull(request, "request");
        var payload = new JsonObject();
        @REQUEST_WRITE@
        var envelope = new JsonObject();
        envelope.addProperty("operation", OPERATION);
        envelope.add("payload", payload);
        @ASYNC_RESULT@
    }

    static Request decodeRequest(final JsonObject envelope) {
        ServiceJson.keys(envelope, Set.of("operation", "payload"));
        if (!SELECTOR.equals(envelope.get("operation"))) throw new IllegalArgumentException("INVALID_REQUEST");
        var payload = ServiceOperationDispatch.object(envelope, "payload");
        ServiceJson.keys(payload, Set.of(@REQUEST_KEYS@));
        return new Request(@REQUEST_READ@);
    }

    private static JsonObject encodeResult(final Result result) {
        var envelope = new JsonObject();
        switch (result) {
            case Failure failure -> envelope.addProperty("error", failure.code());
            case Response response -> {
                var payload = new JsonObject();
                @RESPONSE_WRITE@
                envelope.add("payload", payload);
            }
        }
        return envelope;
    }

    @RESULT_VISIBILITY@static Result decodeResult(final JsonObject envelope) {
        try {
            if (envelope.has("error")) {
                ServiceJson.keys(envelope, Set.of("error"));
                return new Failure(ServiceJson.string(envelope, "error"));
            }
            ServiceJson.keys(envelope, Set.of("payload"));
            var payload = ServiceOperationDispatch.object(envelope, "payload");
            ServiceJson.keys(payload, Set.of(@RESPONSE_KEYS@));
            return new Response(@RESPONSE_READ@);
        } catch (IllegalArgumentException failure) {
            throw new IllegalArgumentException("INVALID_OPERATION_RESPONSE");
        }
    }
}
''';

const _internalClient =
    r'''    /** Call through the authenticated source context and the explicitly selected link. */
    public static CompletionStage<Result> call(final ServiceCallContext context, final String link, final Request request) {
        ''';

const _modulePort = r'''    /** 在职责工厂中按稳定提供端口绑定类型化处理器。 */
    public static void bindPort(final ServiceResources resources, final String port, final Handler handler) {
        Objects.requireNonNull(resources).bindRequestPort(port, OPERATION, bind(handler, (subject, request) -> {
            throw new IllegalArgumentException("INVALID_REQUEST");
        }));
    }

''';

const _encodeIngressRequest = r'''    /** 构造已选监听接受的请求体。认证令牌由外层帧提供。 */
    public static JsonObject encodeRequest(final Request request) {
        ''';

const _ingressClient =
    r'''return context.call(link, encodeRequest(request)).thenApply(@CLASS@::decodeResult);
    }

''' +
        _encodeIngressRequest;

const _synchronousClient =
    r'''return context.call(link, encodeRequest(request)).thenApply(@CLASS@::decodeResult);
    }

    /**
     * 在持有本次上下文的受管本地 handler 线程上等待选定关系，期限取入口与关系中的较早者。
     * @throws InterruptedException 等待线程被中断。中断标记保留，目标阶段继续执行。
     * @throws java.util.concurrent.TimeoutException 等待到期。目标阶段继续持有实际名额。
     * @throws java.util.concurrent.ExecutionException 目标执行失败，原始原因保留。
     */
    public static Result callAndWait(final ServiceCallContext context, final String link, final Request request)
            throws InterruptedException, java.util.concurrent.ExecutionException, java.util.concurrent.TimeoutException {
        return decodeResult(context.callAndWait(link, encodeRequest(request)));
    }

    private static JsonObject encodeRequest(final Request request) {
        ''';

String _listenerDispatch(
    List<ServiceIngressPlan> routes, Iterable<String> ids) {
  final modulePorts = routes.any((route) => route.targetModuleRef != null);
  final entries = routes.map((route) {
    final codec = serviceOperationClass(route.contract);
    final serverType = route.transport.toUpperCase();
    final port = modulePorts
        ? ', ${jsonEncode(route.targetModuleRef == null ? null : route.link.targetPortRef)}'
        : '';
    return 'java.util.Map.entry(new Listener(${jsonEncode(route.service)}, '
        'group.zn.zero.net.ServerType.$serverType, $codec.OPERATION), '
        'new Codec($codec::decodeRequest, $codec::decodeResult$port))';
  });
  return _listeners
      .replaceFirst('@ENTRIES@', entries.join(',\n        '))
      .replaceFirst('@CONTRACT_IDS@', ids.map(jsonEncode).join(', '))
      .replaceFirst('@MODULE_PORT@', modulePorts ? ', String port' : '')
      .replaceFirst('@MODULE_HANDLER@', modulePorts ? _moduleIngressHandler : '')
      .replaceFirst('@MODULE_ARGUMENT@',
          modulePorts ? ', final ModuleIngressHandler ports' : '')
      .replaceFirst('@MODULE_INVOKE@', modulePorts ? _moduleIngressInvoke : '');
}

const _listeners =
    r'''    private record Listener(String service, group.zn.zero.net.ServerType transport, String operation) { }
    private record Codec(Consumer<JsonObject> request, Consumer<JsonObject> result@MODULE_PORT@) { }
@MODULE_HANDLER@    private static final Set<String> CONTRACT_IDS = Set.of(@CONTRACT_IDS@);
    private static final java.util.Map<Listener, Codec> LISTENERS = java.util.Map.ofEntries(
        @ENTRIES@);

    static boolean isProtocolSelector(final String operation) {
        int separator = operation.indexOf(':');
        return separator > 0 && CONTRACT_IDS.contains(operation.substring(0, separator));
    }

    /** 仅在网络认证后调用。返回实际工作，观察超时仍由网络入口管理。 */
    static java.util.concurrent.CompletionStage<JsonObject> receive(
            final String service, final group.zn.zero.net.ServerType transport, final String operation,
            final String subject, final JsonObject request, final ServiceCallContext context, final ServiceBusiness business@MODULE_ARGUMENT@) {
        var codec = LISTENERS.get(new Listener(service, transport, operation));
        if (codec == null) throw new IllegalArgumentException("OPERATION_NOT_SELECTED_FOR_LISTENER");
        codec.request().accept(request);
        context.requireRemaining();
        try {
            return java.util.Objects.requireNonNull(@MODULE_INVOKE@business.executeAsync(subject, request, context), "actual service work")
                    .handle((result, failure) -> {
                        if (failure != null) {
                            var cause = failure;
                            while (cause instanceof java.util.concurrent.CompletionException && cause.getCause() != null) {
                                cause = cause.getCause();
                            }
                            if (cause instanceof Unimplemented) return ServiceJson.error("OPERATION_NOT_IMPLEMENTED");
                            throw new java.util.concurrent.CompletionException(failure);
                        }
                        codec.result().accept(result);
                        return result;
                    });
        } catch (Unimplemented missing) {
            return java.util.concurrent.CompletableFuture.completedFuture(ServiceJson.error("OPERATION_NOT_IMPLEMENTED"));
        }
    }

    static final class Unimplemented extends UnsupportedOperationException {
        private static final long serialVersionUID = 1L;
        Unimplemented() { super("OPERATION_NOT_IMPLEMENTED"); }
    }

''';

const _moduleIngressInvoke =
    'codec.port() != null ? ports.execute(codec.port(), subject, request, context) : ';

const _moduleIngressHandler = r'''    @FunctionalInterface
    interface ModuleIngressHandler {
        java.util.concurrent.CompletionStage<JsonObject> execute(
                String port, String subject, JsonObject request, ServiceCallContext context);
    }

    static ServiceBusiness portHandler(final java.util.Map<String, ServiceBusiness> ports, final String port) {
        var handler = ports.get(port);
        if (handler == null) throw new Unimplemented();
        return handler;
    }

''';
