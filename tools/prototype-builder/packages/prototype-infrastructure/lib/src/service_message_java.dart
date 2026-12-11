import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'service_operation_java.dart';

String serviceMessageClass(MessagePayloadContract contract) =>
    serviceProtocolJavaClass('Message', contract.id);

Map<String, String> serviceMessageJavaFiles(List<ServiceMessagePlan> routes) {
  if (routes.isEmpty) return const {};
  final contracts = {
    for (final route in routes) route.contract.id: route.contract,
  };
  final publications = <String, List<String>>{};
  final subscribedContracts = <String>{};
  final kafkaPublicationContracts = <String>{};
  final kafkaContracts = {
    for (final route in routes)
      if (route.broker != null) route.contract.id,
  };
  final moduleContracts = {
    for (final route in routes)
      if (route.targetModuleRef != null) route.contract.id,
  };
  final moduleSubscriptions = <String>{};
  for (final route in routes.where((route) => route.subscription)) {
    (publications[route.link.sourcePortRef] ??= []).add(route.id);
    subscribedContracts.add(route.contract.id);
    if (route.targetModuleRef != null) moduleSubscriptions.add(route.contract.id);
    if (route.broker != null) kafkaPublicationContracts.add(route.contract.id);
  }
  final bindings = [
    for (final route in routes)
      'Map.entry(${jsonEncode(route.id)}, new Binding('
          '${jsonEncode(route.source.id)}, ${jsonEncode(route.target.id)}, '
          '${route.deadlineMillis}, ${serviceMessageClass(route.contract)}::decode))',
  ];
  return {
    'ServiceMessageDispatch.java': _dispatch
        .replaceFirst('@BINDINGS@', bindings.join(',\n            '))
        .replaceFirst('@LOCAL_BINDINGS@', kafkaContracts.isEmpty
            ? 'BINDINGS.values()'
            : 'BINDINGS.entrySet().stream().filter(entry -> !ServiceKafkaMessageRuntime.selected(entry.getKey())).map(Map.Entry::getValue).toList()'),
    if (publications.isNotEmpty)
      'ServicePublication.java': _publication.replaceFirst(
          '@ROUTES@',
          publications.entries
              .map((entry) =>
                  'Map.entry(${jsonEncode(entry.key)}, List.of(${entry.value.map(jsonEncode).join(', ')}))')
              .join(',\n            ')).replaceFirst('@KAFKA_PREFIX@',
          kafkaPublicationContracts.isEmpty ? '' : '    static final String KAFKA_PREFIX = "publish-kafka:";\n'),
    for (final contract in contracts.values)
      '${serviceMessageClass(contract)}.java':
          _messageJava(contract,
              subscription: subscribedContracts.contains(contract.id),
              kafka: kafkaContracts.contains(contract.id),
              kafkaPublication: kafkaPublicationContracts.contains(contract.id),
              modulePort: moduleContracts.contains(contract.id),
              moduleSubscription: moduleSubscriptions.contains(contract.id)),
  };
}

String _messageJava(MessagePayloadContract contract,
    {required bool subscription,
    required bool kafka,
    required bool kafkaPublication,
    required bool modulePort,
    required bool moduleSubscription}) => _message
    .replaceFirst('@SEND_COMPLETION@', kafka
        ? 'Complete at the selected delivery boundary: Kafka broker acknowledgement or local executor admission.'
        : 'Complete when the target executor accepts the delivery, independently of receiver work.')
    .replaceAll('@SUBSCRIPTION_GUARD@',
        subscription ? ' || request.has(ServicePublication.SUBSCRIPTION)' : '')
    .replaceAll(
        '@SEND_BODY@',
        subscription
            ? 'return context.sendMessage(link, encode(message));'
            : '$_encodeMessage\n        return context.sendMessage(link, envelope);')
    .replaceAll('@PUBLISH_API@', subscription ? _publishApi : '')
    .replaceAll('@KAFKA_PUBLISH_API@', kafkaPublication ? _kafkaPublishApi : '')
    .replaceAll('@MODULE_API@', modulePort
        ? _moduleApi.replaceFirst('@PORT_DECODER@',
            moduleSubscription ? 'decodePortDelivery' : 'decode') +
            (moduleSubscription ? _moduleSubscriptionDecoder : '')
        : '')
    .replaceAll('@DECODE_BODY@',
        subscription ? 'return readPayload(envelope);' : _readPayload)
    .replaceAll('@CLASS@', serviceMessageClass(contract))
    .replaceAll('@MESSAGE@', jsonEncode('message:${contract.wireMessage}'))
    .replaceAll('@FIELDS@', serviceProtocolRecordFields(contract.payload))
    .replaceAll('@KEYS@', serviceProtocolFieldKeys(contract.payload))
    .replaceAll('@READ@',
        serviceProtocolReadFields(contract.payload, 'ServiceMessageDispatch'))
    .replaceAll(
        '@WRITE@', serviceProtocolWriteFields(contract.payload, 'message'));

const _dispatch = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonPrimitive;
import java.util.Collection;
import java.util.Map;
import java.util.Set;
import java.util.function.Consumer;
import java.util.stream.Collectors;

/** Selected one-way message relations. @author zn */
final class ServiceMessageDispatch {
    static final String SEND_PREFIX = "message:";
    private static final String HANDLED = "$messageHandled";
    private static final Map<String, Binding> BINDINGS = Map.ofEntries(
            @BINDINGS@);
    private static final Set<String> TARGETS = BINDINGS.values().stream()
            .map(Binding::target).collect(Collectors.toUnmodifiableSet());
    private ServiceMessageDispatch() { }

    record Binding(String source, String target, int deadlineMillis, Consumer<JsonObject> validate) { }

    static Binding binding(final String id) { return BINDINGS.get(id); }
    static Collection<Binding> bindings() { return @LOCAL_BINDINGS@; }
    static boolean targets(final String id) { return TARGETS.contains(id); }

    static void requireRequestResponse(final JsonObject request) {
        if (request != null && request.get("operation") instanceof JsonPrimitive selector
                && selector.isString() && selector.getAsString().startsWith(SEND_PREFIX)) {
            throw new IllegalArgumentException("SERVICE_MESSAGE_REQUIRES_SELECTED_LINK");
        }
    }

    static JsonObject handled() {
        var result = new JsonObject();
        result.addProperty(HANDLED, true);
        return result;
    }

    static boolean isHandled(final JsonObject result) { return handled().equals(result); }

''' +
    serviceProtocolPayloadReadersJava +
    r'''}
''';

const _message = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import com.google.gson.JsonPrimitive;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.CompletionStage;

/** Generated payload and adapters for a single version of a one-way message. @author zn */
public final class @CLASS@ {
    public static final String MESSAGE = @MESSAGE@;
    private static final JsonPrimitive SELECTOR = new JsonPrimitive(MESSAGE);
    private @CLASS@() { }

    public record Payload(@FIELDS@) { }

    @FunctionalInterface
    public interface Handler {
        CompletionStage<Void> handle(String trustedSubject, Payload message, ServiceCallContext context);
    }

    /** Attach a user handler to the selected receiver's service factory. */
    public static ServiceBusiness bind(final Handler handler, final ServiceBusiness fallback) {
        Objects.requireNonNull(handler, "handler");
        Objects.requireNonNull(fallback, "fallback");
        return ServiceBusiness.asynchronous((subject, request, context) -> {
            if (!SELECTOR.equals(request.get("operation"))@SUBSCRIPTION_GUARD@) return fallback.executeAsync(subject, request, context);
            return handler.handle(subject, decode(request), context).thenApply(ignored -> ServiceMessageDispatch.handled());
        });
    }

    /** @SEND_COMPLETION@ */
    public static CompletionStage<Void> send(final ServiceCallContext context, final String link, final Payload message) {
        @SEND_BODY@
    }

    static Payload decode(final JsonObject envelope) {
        ServiceJson.keys(envelope, Set.of("operation", "payload"));
        @DECODE_BODY@
    }
@PUBLISH_API@@KAFKA_PUBLISH_API@@MODULE_API@}
''';

const _moduleApi = r'''
    /** Bind exactly one selected provide port during the receiver factory. */
    public static void bindPort(final ServiceResources resources, final String port, final Handler handler) {
        Objects.requireNonNull(handler, "handler");
        resources.bindRequestPort(port, MESSAGE, ServiceBusiness.asynchronous((subject, request, context) ->
                handler.handle(subject, @PORT_DECODER@(request), context).thenApply(ignored -> ServiceMessageDispatch.handled())));
    }
''';

const _moduleSubscriptionDecoder = r'''
    private static Payload decodePortDelivery(final JsonObject request) {
        if (!request.has(ServicePublication.SUBSCRIPTION)) return decode(request);
        ServiceJson.keys(request, Set.of("operation", "payload", ServicePublication.SUBSCRIPTION));
        if (!ServicePublication.subscription(ServiceJson.string(request, ServicePublication.SUBSCRIPTION))) {
            throw new IllegalArgumentException("SERVICE_SUBSCRIPTION_NOT_SELECTED");
        }
        return readPayload(request);
    }
''';

const _encodeMessage = r'''Objects.requireNonNull(message, "message");
        var payload = new JsonObject();
        @WRITE@
        var envelope = new JsonObject();
        envelope.addProperty("operation", MESSAGE);
        envelope.add("payload", payload);''';

const _readPayload =
    r'''if (!SELECTOR.equals(envelope.get("operation"))) throw new IllegalArgumentException("INVALID_MESSAGE_VERSION");
        var payload = ServiceMessageDispatch.object(envelope, "payload");
        ServiceJson.keys(payload, Set.of(@KEYS@));
        return new Payload(@READ@);''';

const _publishApi = '''

    /** Return executor acceptance for each explicitly selected subscription. */
    public static CompletionStage<java.util.Map<String, ServicePublication.Acceptance>> publish(
            final ServiceCallContext context, final String port, final Payload message) {
        return context.publishMessages(port, encode(message)).thenApply(ServicePublication::decode);
    }

    /** Attach a handler to exactly one subscription relation on this receiver. */
    public static ServiceBusiness subscribe(final String link, final Handler handler, final ServiceBusiness fallback) {
        var subscription = new JsonPrimitive(Objects.requireNonNull(link, "link"));
        Objects.requireNonNull(handler, "handler");
        Objects.requireNonNull(fallback, "fallback");
        return ServiceBusiness.asynchronous((subject, request, context) -> {
            if (!SELECTOR.equals(request.get("operation")) || !subscription.equals(request.get(ServicePublication.SUBSCRIPTION))) {
                return fallback.executeAsync(subject, request, context);
            }
            ServiceJson.keys(request, Set.of("operation", "payload", ServicePublication.SUBSCRIPTION));
            return handler.handle(subject, readPayload(request), context).thenApply(ignored -> ServiceMessageDispatch.handled());
        });
    }

    private static JsonObject encode(final Payload message) {
        $_encodeMessage
        return envelope;
    }

    private static Payload readPayload(final JsonObject envelope) {
        $_readPayload
    }
''';

const _publication = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.stream.Collectors;

/** Executor acceptance per explicitly selected subscription. @author zn */
public final class ServicePublication {
    public enum Acceptance { ACCEPTED, REJECTED }

    static final String PREFIX = "publish:";
@KAFKA_PREFIX@    static final String SUBSCRIPTION = "$subscription";
    private static final Map<String, List<String>> ROUTES = Map.ofEntries(
            @ROUTES@);
    private static final Set<String> SUBSCRIPTIONS = ROUTES.values().stream()
            .flatMap(List::stream).collect(Collectors.toUnmodifiableSet());

    private ServicePublication() { }

    static List<String> relations(final String sourcePort) { return ROUTES.get(sourcePort); }
    static boolean subscription(final String id) { return SUBSCRIPTIONS.contains(id); }

    static Map<String, Acceptance> decode(final JsonObject result) {
        var acceptance = new LinkedHashMap<String, Acceptance>();
        result.entrySet().forEach(entry -> acceptance.put(entry.getKey(),
                entry.getValue().getAsBoolean() ? Acceptance.ACCEPTED : Acceptance.REJECTED));
        return java.util.Collections.unmodifiableMap(acceptance);
    }
}
''';

const _kafkaPublishApi = r'''
    /** Complete when Kafka acknowledges one record for the selected publication port. */
    public static CompletionStage<Void> publishKafka(
            final ServiceCallContext context, final String port, final Payload message) {
        return context.publishKafkaMessages(port, encode(message));
    }
''';
