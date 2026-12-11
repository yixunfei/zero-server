import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 每次请求显式携带原期限、调用授权及可选追踪，不取得执行器。
String serviceCallContextJava(
        {required bool state,
        bool tracing = false,
        bool remote = false,
        bool terminal = false,
        bool synchronous = false,
        bool messages = false,
        bool publications = false,
        bool kafkaPublications = false,
        bool operationProtocols = false}) =>
    _callContext
        .replaceAll(
            '@SEND_MESSAGE@',
            messages
                ? '$_sendMessage${publications ? _publishMessages : ''}${kafkaPublications ? _publishKafkaMessages : ''}'
                : '')
        .replaceAll(
            '@REQUIRE_CALL_LINK@',
            messages
                ? 'if (link != null && '
                    '${publications ? '(link.startsWith(ServiceMessageDispatch.SEND_PREFIX) || link.startsWith(ServicePublication.PREFIX)${kafkaPublications ? ' || link.startsWith(ServicePublication.KAFKA_PREFIX)' : ''})' : 'link.startsWith(ServiceMessageDispatch.SEND_PREFIX)'}) '
                    'throw new IllegalArgumentException("SERVICE_MESSAGE_REQUIRES_TYPED_SEND");\n        '
                : '')
        .replaceAll('@ASYNC_CALL_GUARD@', synchronous ? _asyncCallGuard : '')
        .replaceAll('@SYNCHRONOUS_WAIT@', synchronous ? _synchronousWait : '')
        .replaceAll(
            '@OPERATION_DEADLINE@',
            operationProtocols || messages
                ? (messages ? _messageDeadline : _operationDeadline).replaceAll(
                    '@CONTEXT_FIELDS@',
                    "${state ? ', stateFence' : ''}${tracing ? ', trace' : ''}")
                : '')
        .replaceAll('@ADMISSION_FAILURES@',
            remote || terminal ? _admissionFailures(remote, terminal) : '')
        .replaceAll('@RETURN_ONLY_SUPPORT@', terminal ? _returnOnlySupport : '')
        .replaceAll(
            '@FORWARD_CALLS@',
            terminal
                ? 'calls == RETURN_ONLY ? RETURN_ONLY : nextCalls'
                : 'nextCalls')
        .replaceAll(
            '@STATE_FIELD@',
            state
                ? 'private final group.zn.zero.ownership.OwnershipLease stateFence;'
                : '')
        .replaceAll('@STATE_INITIALIZE@', state ? 'stateFence = null;' : '')
        .replaceAll('@STATE_FORWARD@', state ? ', stateFence' : '')
        .replaceAll(
            '@TRACE_IMPORTS@',
            tracing
                ? 'import group.zn.zero.log.TraceContext;\nimport group.zn.zero.log.TraceRuntime;\n'
                : '')
        .replaceAll(
            '@TRACE_FIELD@', tracing ? 'private final TraceContext trace;' : '')
        .replaceAll('@TRACE_INITIALIZE@', tracing ? 'trace = null;' : '')
        .replaceAll('@TRACE_FORWARD@', tracing ? ', trace' : '')
        .replaceAll(
            '@TRACE_CONTEXT_SUPPORT@',
            tracing
                ? _tracedContext
                    .replaceAll(
                        '@FENCE_PARAMETER@',
                        state
                            ? ',\n            final group.zn.zero.ownership.OwnershipLease stateFence'
                            : '')
                    .replaceAll('@FENCE_INITIALIZE@',
                        state ? 'this.stateFence = stateFence;' : '')
                    .replaceAll('@FENCE_FORWARD@', state ? ', stateFence' : '')
                : _untracedContext)
        .replaceAll(
            '@STATE_SUPPORT@',
            state
                ? r'''
    /** 仅组合根可创建的原请求fence；不可变，不能由业务JSON补充或由接收方刷新。 */
    ServiceCallContext(final LongSupplier remaining,
            final BiFunction<String, JsonObject, CompletionStage<JsonObject>> calls, final String traceId,
            final group.zn.zero.ownership.OwnershipLease stateFence) {
        this.remaining = java.util.Objects.requireNonNull(remaining); this.calls = calls;
        this.traceId = java.util.Objects.requireNonNull(traceId); this.stateFence = stateFence;
        @TRACE_FENCED_INITIALIZE@
    }
    group.zn.zero.ownership.OwnershipLease stateFence() { return stateFence; }
'''
                    .replaceAll('@TRACE_FENCED_INITIALIZE@',
                        tracing ? 'trace = null;' : '')
                : '');

const _callContext = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
@TRACE_IMPORTS@import java.util.concurrent.CompletionStage;
import java.util.function.BiFunction;
import java.util.function.LongSupplier;

/** 不可变的本次调用上下文；可跨异步续段传递，不包含token或可修改身份。 @author zn */
public final class ServiceCallContext {
@ADMISSION_FAILURES@@RETURN_ONLY_SUPPORT@    private final LongSupplier remaining;
    private final BiFunction<String, JsonObject, CompletionStage<JsonObject>> calls;
    private final String traceId;
    @STATE_FIELD@
    @TRACE_FIELD@
    ServiceCallContext(final LongSupplier remaining,
            final BiFunction<String, JsonObject, CompletionStage<JsonObject>> calls) {
        this(remaining, calls, "");
    }
    ServiceCallContext(final LongSupplier remaining,
            final BiFunction<String, JsonObject, CompletionStage<JsonObject>> calls, final String traceId) {
        this.remaining = java.util.Objects.requireNonNull(remaining); this.calls = calls;
        this.traceId = java.util.Objects.requireNonNull(traceId);
        @STATE_INITIALIZE@
        @TRACE_INITIALIZE@
    }
    @STATE_SUPPORT@
    @TRACE_CONTEXT_SUPPORT@
    /** 同一次实际调用的异步续段保留原期限、关联与原fence；不取得资源、不重新路由。 */
    ServiceCallContext forward(final BiFunction<String, JsonObject, CompletionStage<JsonObject>> nextCalls,
            final String nextTrace) {
        return new ServiceCallContext(remaining, @FORWARD_CALLS@, nextTrace@STATE_FORWARD@@TRACE_FORWARD@);
    }
    /** @return 本次调用的关联标识；有观测上下文时为链路 ID。 */
    public String traceId() { return traceId; }
    /** @return 原请求剩余纳秒，过期为0；转交上下文不重新起算期限。 */
    public long remainingNanos() { return Math.max(0, remaining.getAsLong()); }
@OPERATION_DEADLINE@    /** 新阶段开始前检查；过期不证明先前的写入未提交。 */
    public void requireRemaining() {
        if (remainingNanos() == 0) throw new IllegalStateException("original request deadline exceeded; result unknown");
    }
    /**
     * 调用已选链路；目标服务的实际阶段决定完成，取消观察不取消实际工作。
     * 身份、源服务与原期限均绑定本上下文，不能由请求JSON改写；只允许生成声明的操作。
     * @param link 稳定链路ID，见生成报告；未选择的链路拒绝。
     * @param request 有界JSON业务请求，包含operation；取得后复制，不与目标共享可变对象。
     * @return 独立观察阶段，目标实际完成后给出独立响应；失败结果可能未知，不自动重试。
     */
    public CompletionStage<JsonObject> call(final String link, final JsonObject request) {
        @ASYNC_CALL_GUARD@@REQUIRE_CALL_LINK@requireRemaining();
        if (calls == null) throw new IllegalStateException("no service calls selected for this entry");
        return calls.apply(link, request);
    }
@SYNCHRONOUS_WAIT@@SEND_MESSAGE@}
''';

const _sendMessage = r'''
    CompletionStage<Void> sendMessage(final String link, final JsonObject request) {
        java.util.Objects.requireNonNull(link, "link");
        if (calls == null) throw new IllegalStateException("no messages selected for this entry");
        return calls.apply(ServiceMessageDispatch.SEND_PREFIX + link, request).thenApply(ignored -> null);
    }
''';

const _publishMessages = r'''
    CompletionStage<JsonObject> publishMessages(final String port, final JsonObject request) {
        java.util.Objects.requireNonNull(port, "port");
        if (calls == null) throw new IllegalStateException("no publications selected for this entry");
        return calls.apply(ServicePublication.PREFIX + port, request);
    }
''';

const _publishKafkaMessages = r'''
    CompletionStage<Void> publishKafkaMessages(final String port, final JsonObject request) {
        java.util.Objects.requireNonNull(port, "port");
        if (calls == null) throw new IllegalStateException("no publications selected for this entry");
        return calls.apply(ServicePublication.KAFKA_PREFIX + port, request).thenApply(ignored -> null);
    }
''';

const _asyncCallGuard =
    r'''if (ServiceOperationDispatch.waitsSynchronously(link)) {
            throw new IllegalArgumentException("SERVICE_CALL_REQUIRES_SYNCHRONOUS_WAIT");
        }
        return submit(link, request);
    }

    private CompletionStage<JsonObject> submit(final String link, final JsonObject request) {
        ''';

const _synchronousWait = r'''
    JsonObject callAndWait(final String link, final JsonObject request)
            throws InterruptedException, java.util.concurrent.ExecutionException, java.util.concurrent.TimeoutException {
        if (!ServiceCallRuntime.ownsWaitContext(this)) {
            throw new IllegalStateException("SERVICE_CALL_WAIT_REQUIRES_LOCAL_HANDLER_THREAD");
        }
        if (!ServiceOperationDispatch.waitsSynchronously(link)) {
            throw new IllegalArgumentException("SERVICE_CALL_REQUIRES_ASYNC_CLIENT");
        }
        if (Thread.currentThread().isInterrupted()) throw new InterruptedException("service call wait interrupted");
        long deadline = System.nanoTime() + java.util.concurrent.TimeUnit.MILLISECONDS.toNanos(
                ServiceOperationDispatch.binding(link).deadlineMillis());
        var observation = submit(link, request).toCompletableFuture();
        long remaining = Math.min(remainingNanos(), Math.max(0L, deadline - System.nanoTime()));
        if (remaining == 0) throw new java.util.concurrent.TimeoutException("service call wait deadline exceeded");
        try {
            return observation.get(remaining, java.util.concurrent.TimeUnit.NANOSECONDS);
        } catch (InterruptedException failure) {
            Thread.currentThread().interrupt();
            throw failure;
        }
    }
''';

const _operationDeadline = r'''    /** 取原期限和关系期限中的较早者，保留原请求上下文。 */
    ServiceCallContext limited(final long deadline) {
        LongSupplier budget = () -> Math.min(remainingNanos(), Math.max(0, deadline - System.nanoTime()));
        return new ServiceCallContext(budget, calls, traceId@CONTEXT_FIELDS@);
    }
''';

const _messageDeadline = r'''    /** 取原期限和关系期限中的较早者，保留原请求上下文。 */
    ServiceCallContext limited(final long deadline) {
        return limited(deadline, System::nanoTime);
    }
    ServiceCallContext limited(final long deadline, final LongSupplier clock) {
        LongSupplier budget = () -> Math.min(remainingNanos(), Math.max(0, deadline - clock.getAsLong()));
        return new ServiceCallContext(budget, calls, traceId@CONTEXT_FIELDS@);
    }
''';

String _admissionFailures(bool remote, bool terminal) => _admission.replaceAll(
      '@VALUES@',
      [
        if (remote)
          '''/** No caller-side work slot was acquired and this call did not enter the transport. */
        OUTBOUND_CAPACITY_EXCEEDED("SERVICE_CALL_OUTBOUND_CAPACITY_EXCEEDED", "outbound service call capacity exceeded")''',
        if (terminal)
          '''/** This receiving operation ends the call chain. The attempted outbound call did not start. */
        NESTED_CALL_FORBIDDEN("SERVICE_CALL_NESTED_FORBIDDEN", "nested service call forbidden")''',
      ].join(',\n        '),
    );

const _admission = r'''
    /** Local admission for one declared outbound call. It does not describe the enclosing business request. */
    public enum AdmissionFailure implements group.zn.zero.core.error.ErrorCode {
        @VALUES@;

        private final String code;
        private final String message;
        AdmissionFailure(final String code, final String message) {
            this.code = code; this.message = message;
        }

        @Override public group.zn.zero.core.error.ErrorCategory category() {
            return group.zn.zero.core.error.ErrorCategory.SERVER_CALL;
        }
        @Override public String code() { return code; }
        @Override public String message() { return message; }
    }

''';

const _returnOnlySupport = r'''
    private static final BiFunction<String, JsonObject, CompletionStage<JsonObject>> RETURN_ONLY = (link, request) ->
            java.util.concurrent.CompletableFuture.failedStage(
                    group.zn.zero.core.error.ZeroException.of(AdmissionFailure.NESTED_CALL_FORBIDDEN));

    /** 保存原请求期限和追踪，拒绝该接收处理内的所有受管下游调用。 */
    ServiceCallContext withoutOutboundCalls() { return forward(RETURN_ONLY, traceId); }

''';

const _tracedContext = r'''
    private ServiceCallContext(final LongSupplier remaining,
            final BiFunction<String, JsonObject, CompletionStage<JsonObject>> calls,
            final String traceId@FENCE_PARAMETER@, final TraceContext trace) {
        this.remaining = java.util.Objects.requireNonNull(remaining); this.calls = calls;
        this.traceId = java.util.Objects.requireNonNull(traceId); this.trace = trace;
        @FENCE_INITIALIZE@
    }

    TraceContext trace() { return trace; }
    ServiceCallContext withTrace(final TraceContext value) {
        return new ServiceCallContext(remaining, calls, value == null ? traceId : value.traceId()@FENCE_FORWARD@, value);
    }

    /**
     * 显式包装实际异步续段；执行完恢复线程原上下文，不提交任务或改变实际完成语义。
     * @param action 由调用者在既有受管执行域执行的动作。
     * @return 绑定当前不可变父上下文的任务。
     */
    public Runnable propagate(final Runnable action) {
        java.util.Objects.requireNonNull(action, "action");
        return () -> TraceRuntime.runWithContext(trace, action);
    }
''';

const _untracedContext = r'''
    /** @return 保留业务异步任务；本工程未装配追踪时直接执行原动作。 */
    public Runnable propagate(final Runnable action) {
        return java.util.Objects.requireNonNull(action, "action");
    }
''';

String serviceCallRuntimeJava(ServiceAssemblyPlan plan) {
  final remote =
      plan.calls.any((call) => call.transport == ServiceCallTransport.kafka);
  final direct = plan.directCalls.isNotEmpty;
  final tracing = plan.tracedServices.isNotEmpty;
  final state = plan.stateDomains.isNotEmpty;
  final readRetry = plan.readRetryServices.isNotEmpty;
  final discover = plan.discoveredCallTargets.isNotEmpty;
  final terminal = plan.calls.any((call) => call.returnsDirectly);
  final protocols = plan.calls.any((call) => call.operationContract != null);
  final messagePorts = plan.messages.any((route) => route.targetModuleRef != null);
  final moduleIngress = plan.ingress.any((route) => route.targetModuleRef != null);
  final requestPorts = plan.calls.any((call) => call.needsUserPortHandler) ||
      messagePorts || moduleIngress;
  final inProcessRequestPorts = plan.calls.any((call) =>
      call.needsUserPortHandler &&
      call.transport == ServiceCallTransport.inProcess);
  final messages = plan.messages.isNotEmpty;
  final kafkaMessages = plan.messages.any((route) => route.broker != null);
  final publications = plan.messages.any((route) => route.subscription);
  final kafkaPublications = plan.messages.any((route) => route.subscription && route.broker != null);
  final operationFiles = protocols || plan.ingress.isNotEmpty;
  final local = plan.localCallServices;
  final synchronous = plan.calls.any((call) => call.waitsSynchronously);
  final typedDirect =
      plan.directCalls.any((call) => call.operationContract != null);
  final typedKafka = plan.calls.any((call) =>
      call.transport == ServiceCallTransport.kafka &&
      call.operationContract != null);
  final typedReceive = typedDirect || typedKafka;
  String messageHandler(String slot) =>
      '$slot == null ? null : ServiceRequestPorts.handler(linkId, $slot.requestPorts, $slot.business)';
  final kafkaMessageTarget = tracing
      ? _kafkaObservedParent
      : messagePorts ? '        var slot = slots.get(binding.target());\n' : '';
  final kafkaMessageInvoke = messagePorts
      ? 'invoke(slot, ${messageHandler('slot')}, subject, copied, '
          '${tracing ? 'observed, false, "service.message.receive"' : 'context, false'})'
      : tracing
          ? 'invoke(slot, subject, copied, observed, false, "service.message.receive")'
          : 'invoke(slots.get(binding.target()), subject, copied, context, false)';
  final typedState = plan.calls.any((call) => call.typedStateOwner != null);
  final typedRemoteState = plan.calls.any((call) =>
      call.typedStateOwner != null && call.transport == ServiceCallTransport.kafka);
  final receiveContext = tracing ? 'observed' : 'context';
  final receiveInvocation = state || requestPorts
      ? 'invoke(slot, business, subject, copied, @RECEIVE_CONTEXT@, false@TRACE_RECEIVE@)'
      : 'invoke(slot, subject, copied, @RECEIVE_CONTEXT@, false@TRACE_RECEIVE@)';
  final localOperation = inProcessRequestPorts
      ? 'invokeLocalOperation(link, subject, copied, bounded)'
      : 'invoke(slots.get(link.target()), subject, copied, bounded, true@TRACE_LOCAL@)';
  final directOrLocal = typedDirect
      ? 'link.directTransport() == null ? $localOperation : callDirect(source, link, subject, copied, bounded)'
      : localOperation;
  final operationInvocation = typedKafka
      ? 'link.remote() ? callRemote(source, link, subject, copied, bounded) : $directOrLocal'
      : directOrLocal;
  final definitions = plan.calls
      .map((call) =>
          'new Link(${jsonEncode(call.id)}, ${jsonEncode(call.source)}, ${jsonEncode(call.target)}, Set.of(${call.operations.map(jsonEncode).join(', ')}), ${call.transport == ServiceCallTransport.kafka}, ${jsonEncode(call.stateDomainRef)}, ${jsonEncode(call.semantics.name)}${readRetry ? ', ${call.retryReadOnly}' : ''}${discover ? ', ${call.discoverTarget}' : ''}${direct ? ', ${jsonEncode(call.direct == null ? null : call.transport.name)}' : ''}${terminal ? ', ${call.returnsDirectly}' : ''})')
      .join(',\n        ');
  return _runtime
      .replaceAll(
          '@RUNTIME_CONSTRUCTOR@',
          messages
              ? '$_messageRuntimeConstructor${kafkaMessages ? _kafkaMessageSupport.replaceFirst('@MARK_SUBSCRIPTION@', kafkaPublications ? _markKafkaSubscription : '')
                  .replaceAll('@KAFKA_TRACE_SUPPORT@', tracing ? _observedKafkaMessageSupport : '')
                  .replaceAll('@KAFKA_TRACE_RECEIVE@', tracing ? _observedKafkaMessageReceive : '')
                  .replaceAll('@KAFKA_OBSERVED_PARENT@', kafkaMessageTarget)
                  .replaceAll('@KAFKA_MESSAGE_INVOKE@', kafkaMessageInvoke) : ''}'
              : '    ServiceCallRuntime(final ServiceSettings settings) { this.settings = settings; }\n')
      .replaceAll(
          '@MESSAGE_SUPPORT@',
          messages
              ? _messageSupport
                  .replaceAll(
                      '@DIRECT_MESSAGE_GUARD@',
                      publications
                          ? ' || ServicePublication.subscription(linkId)'
                          : '')
                  .replaceAll(
                      '@DIRECT_MESSAGE_OFFER@',
                      '${kafkaMessages ? _kafkaMessageOffer : ''}'
                      '${publications ? 'offerMessage(linkId, binding, subject, copied, bounded, admitted);' : _messageOffer.replaceAll('\n', '\n    ')}')
                  .replaceAll('@PUBLICATION_SUPPORT@',
                      publications ? _publicationSupport.replaceFirst('@KAFKA_PUBLICATION_GUARD@',
                          kafkaPublications ? _kafkaPublicationGuard : '') : '')
                  .replaceAll('@MESSAGE_HANDLER@',
                      messagePorts ? messageHandler('target') : 'target == null ? null : target.business')
                  .replaceAll('@KAFKA_PUBLICATION_SUPPORT@', kafkaPublications ? _kafkaPublicationSupport : '')
                  .replaceAll('@MESSAGE_CONTEXT@', _localContext)
                  .replaceAll('@ONEWAY_SEND@', tracing ? 'sendObservedKafkaMessage(source, linkId, subject, copied, bounded)' : 'kafkaMessages.send(linkId, subject, copied, bounded)\n                        .thenApply(ignored -> new JsonObject())')
                  .replaceAll('@PUBLICATION_SEND@', tracing ? 'sendObservedKafkaMessage(source, link, subject, copied, bounded)' : 'kafkaMessages.send(link, subject, copied, bounded).thenApply(ignored -> new JsonObject())')
              : '')
      .replaceAll(
          '@MESSAGE_ROUTE@',
          messages
              ? '${kafkaPublications ? _kafkaPublicationRoute : ''}${publications ? _publicationRoute : ''}$_messageRoute'
              : '')
      .replaceAll(
          '@DEFER_RESOURCE_CLOSE@',
          local.isEmpty && !messages
              ? ''
              : _deferResourceClose.replaceAll(
                  '@DEFER_CHECK@',
                  messages
                      ? '!('
                          '${local.isEmpty ? '' : 'usesLocalEntry(id) || '}'
                          'ServiceMessageDispatch.targets(id))'
                      : '!usesLocalEntry(id)'))
      .replaceAll('@MESSAGE_PUBLISH@', messages ? _messagePublish : '')
      .replaceAll('@MESSAGE_ADMISSION_OVERLOAD@',
          messages ? _messageAdmissionOverload : '')
      .replaceAll('@MESSAGE_ADMIT@',
          messages ? ' if (admitted != null) admitted.complete(null);' : '')
      .replaceAll(
          '@MESSAGE_REJECT@',
          messages
              ? ' if (admitted != null) admitted.completeExceptionally(failure);'
              : '')
      .replaceAll('@WAIT_CONTEXT@', synchronous ? _waitContext : '')
      .replaceAll(
          '@EXECUTE_BUSINESS@',
          synchronous
              ? 'executeBusiness(slot, business, subject, request, context, schedule)'
              : 'business.executeAsync(subject, request, context)')
      .replaceAll(
          '@LOCAL_ENTRY@',
          local.isEmpty
              ? ''
              : _localEntry
                  .replaceAll('@LOCAL_IDS@', local.map(jsonEncode).join(', '))
                  .replaceAll('@LOCAL_OPERATION_GUARD@',
                      operationFiles ? _localOperationGuard : '')
                  .replaceAll(
                      '@LOCAL_MESSAGE_GUARD@',
                      messages
                          ? '        ServiceMessageDispatch.requireRequestResponse(copied);\n'
                          : ''))
      .replaceAll(
          '@SLOT_CAPACITY_KEY@',
          local.isEmpty
              ? 'id + ".runtime.network.maxInflight"'
              : 'budgetKey(id, "maxInflight")')
      .replaceAll(
          '@SLOT_DRAIN_KEY@',
          local.isEmpty
              ? 'slot.id + ".runtime.network.drainMillis"'
              : 'budgetKey(slot.id, "drainMillis")')
      .replaceAll('@OPERATION_START@',
          protocols ? 'long started = System.nanoTime();\n        ' : '')
      .replaceAll(
          '@EXTERNAL_OPERATION_GUARD@',
          protocols
              ? _operationEntry.replaceAll(
                  '@TRACE_ENTRY@', tracing ? ', "service.request"' : '')
              : messages
                  ? _messageEntry
                  : 'invoke(slot, subject, request, context, false@TRACE_ENTRY@)')
      .replaceAll(
          '@NETWORK_ENTRY@',
          plan.ingress.isEmpty
              ? ''
              : (_networkEntry + (moduleIngress ? _networkModulePorts : ''))
                  .replaceAll('@TRACE_ENTRY@', tracing ? ', "service.request"' : ''))
      .replaceAll(
          '@MESSAGE_RAW_GUARD@',
          messages
              ? '            ServiceMessageDispatch.requireRequestResponse(request);\n'
              : '')
      .replaceAll(
          '@NETWORK_INVOKE@',
          messages
              ? '''{
            ServiceMessageDispatch.requireRequestResponse(request);
            return invoke(slot, subject, request, context, false@TRACE_ENTRY@);
        }'''
              : 'invoke(slot, subject, request, context, false@TRACE_ENTRY@)')
      .replaceAll('@TRACE_MESSAGE@', tracing ? ', "service.message"' : '')
      .replaceAll(
          '@OPERATION_CALL@',
          protocols
              ? _operationCall
                  .replaceAll('@TYPED_OBSERVER_START@',
                      synchronous ? _modeAwareObserverStart : 'return ')
                  .replaceAll('@TYPED_REMAINING_CHECK@',
                      synchronous ? 'if (!wait) ' : '')
                  .replaceAll('@TYPED_OBSERVER_END@',
                      synchronous ? _modeAwareObserverEnd : _observerTimeout)
                  .replaceAll('@OPERATION_INVOKE@', typedState
                      ? 'ServiceTypedStateBindings.uses(linkId) ? callTypedState(${typedRemoteState ? 'source, ' : ''}link, subject, copied, bounded) : ($operationInvocation)'
                      : operationInvocation)
                  .replaceAll(
                      '@TRACE_LOCAL@', tracing ? ', "service.local"' : '')
              : '')
      .replaceAll('@TYPED_DIRECT_HELPER@',
          typedDirect ? _typedDirectHelper(tracing) : '')
      .replaceAll('@LOCAL_OPERATION_HELPER@', inProcessRequestPorts
          ? _localOperationHelper.replaceAll(
              '@TRACE_LOCAL@', tracing ? ', "service.local"' : '')
          : '')
      .replaceAll(
          '@TYPED_KAFKA_HELPER@', typedKafka ? _typedKafkaHelper(tracing) : '')
      .replaceAll('@RECEIVE_OPERATION@', typedReceive
          ? _receiveOperation.replaceFirst('ServiceOperationDispatch.binding(linkId)', typedRemoteState
              ? 'ServiceTypedStateBindings.uses(linkId) ? null : ServiceOperationDispatch.binding(linkId)'
              : 'ServiceOperationDispatch.binding(linkId)')
          : '')
      .replaceAll('@RECEIVED_OPERATION_REJECTED@', typedRemoteState
          ? _rejectTypedRemoteState
          : '!link.operations().contains(ServiceJson.string(copied, "operation"))')
      .replaceAll('@RECEIVED_STATE_INTENT@', typedRemoteState
          ? '\n        if (ServiceTypedStateBindings.uses(linkId)) ServiceStateProtocol.intent(subject, copied);'
          : '')
      .replaceAll('@LINKS@', definitions)
      .replaceAll('@TERMINAL_LINK_FIELD@', terminal ? ', boolean returnsDirectly' : '')
      .replaceAll('@RECEIVE_POLICY@', terminal ? _receivePolicy : '')
      .replaceAll('@LOCAL_CONTEXT@', terminal ? 'receiveContext(link, $_localContext)' : _localContext)
      .replaceAll('@DIRECT_LINK_FIELD@', direct ? ', String directTransport' : '')
      .replaceAll('@DIRECT_EXCLUDE@', direct ? ' && link.directTransport() == null' : '')
      .replaceAll('@RECEIVE_REMOTE@', direct ? '(value.remote() || value.directTransport() != null)' : 'value.remote()')
      .replaceAll('@DIRECT_FIELD@', direct ? '\n    private ServiceDirectRuntime direct;\n    void direct(final ServiceDirectRuntime runtime) { direct = java.util.Objects.requireNonNull(runtime); }' : '')
      .replaceAll(
          '@DIRECT_CALL@',
          typedDirect
              ? '\n        if (link.directTransport() != null) return callDirect(source, link, subject, copied, context);'
              : direct
                  ? _directCall(tracing)
                  : '')
      .replaceAll('@RETRY_LINK_FIELD@', readRetry ? ', boolean retryReadOnly' : '')
      .replaceAll('@DISCOVERY_LINK_FIELD@', discover ? ', boolean discoverTarget' : '')
      .replaceAll(
          '@STATE_BINDINGS@',
          state
              ? r'''
    /** 工厂完成后绑定所选域；任意ServiceBusiness不能冒充持久幂等变更。 */
    void stateBindings(final String id, final Map<String, ServiceState> states) {
        var slot = slots.get(id);
        for (var link : LINKS) if (link.target().equals(id) && link.stateDomainRef() != null) {
            var state = states.get(link.stateDomainRef());
            if (state == null) throw new IllegalStateException("state target is not assembled");
            slot.bound.put(link.id(), @STATE_BUSINESS@);
            slot.states.put(link.id(), state);
        }
    }
'''
              : '')
      .replaceAll('@STATE_BUSINESS@', typedState
          ? 'ServiceTypedStateBindings.uses(link.id()) ? state.typedBusiness() : state.requiredBusiness()'
          : 'state.requiredBusiness()')
      .replaceAll('@TYPED_STATE_HELPER@', typedState
          ? _typedStateCall
              .replaceAll('@STATE_SOURCE@', typedRemoteState ? 'final Slot source, ' : '')
              .replaceAll('@STATE_REMOTE_BRANCH@', typedRemoteState ? '$_typedStateIntent$_typedStateRemote' : '')
              .replaceAll('@STATE_LOCAL_INTENT@', typedRemoteState ? '' : _typedStateIntent)
              .replaceAll('@STATE_TRACE@', tracing ? '.withTrace(parent.trace())' : '')
          : '')
      .replaceAll('@STATE_SLOT@', state ? 'private final Map<String, ServiceState> states = new LinkedHashMap<>();' : '')
      .replaceAll(
          '@LOCAL_BOUND_CALL@',
          state
              ? r'''
        if (link.stateDomainRef() != null) {
            ServiceStateProtocol.intent(subject, copied);
            var target = slots.get(link.target());
            var state = target == null ? null : target.states.get(link.id());
            if (state == null) throw new IllegalStateException("bound state service not assembled");
            boolean write = "commit".equals(ServiceJson.string(copied, "operation"));
            if (write && !"idempotentWrite".equals(link.semantics())) throw new IllegalArgumentException("state commit requires persistent idempotency");
            // 新的域调用使用目标原快照，不能把来源域fence带入，也不能在执行器排队后重新取租约。
            var next = new ServiceCallContext(context::remainingNanos, null, context.traceId(), write ? state.fence() : null)@INHERIT_TRACE@;
            return invoke(target, target.bound.get(link.id()), subject, copied, next, true@TRACE_LOCAL@);
        }
'''
              : '')
      .replaceAll('@RECEIVE_BUSINESS@', '''var slot = slots.get(link.target());
        @OBSERVED_PARENT@
        ${requestPorts ? '''
        var business = slot == null ? null : ${state ? 'link.stateDomainRef() == null ? ' : ''}ServiceRequestPorts.handler(linkId, slot.requestPorts, slot.business)${state ? ' : slot.bound.get(link.id())' : ''};
        ''' : state ? '''
        var business = slot == null ? null : link.stateDomainRef() == null ? slot.business : slot.bound.get(link.id());
        ''' : ''}${typedReceive ? _receiveOperationResult.replaceFirst('@INVOKE@', receiveInvocation) : 'return $receiveInvocation;'}''')
      .replaceAll('@REQUEST_PORT_REGISTRATION@',
          requestPorts ? _requestPortRegistration : '')
      .replaceAll('@REQUEST_PORT_SLOT@',
          requestPorts ? 'private Map<String, ServiceBusiness> requestPorts = Map.of();\n        ' : '')
      .replaceAll(
          '@FENCED_RECEIVE@',
          state
              ? r'''
    /** 完整签名信封解析后调用；冻结租约随本次上下文进入业务，不能从业务JSON推导。 */
    CompletionStage<JsonObject> receive(final String linkId, final String subject, final JsonObject request,
            final java.util.function.LongSupplier remaining, final String traceId,
            final group.zn.zero.ownership.OwnershipLease fence@TRACE_HEADER_PARAMETER@) {
        return receive(linkId, subject, request, new ServiceCallContext(remaining, null, traceId,
                java.util.Objects.requireNonNull(fence))@TRACE_HEADER_ARG@);
    }
'''
              : '')
      .replaceAll(
          '@CHECK_FENCE@',
          state
              ? r'''
        var fence = context.stateFence();
        if (link.stateDomainRef() == null) {
            if (fence != null) throw new IllegalArgumentException("unbound service call must not carry a state fence");
        } else {
            var domain = ServiceStateRuntime.DOMAINS.stream().filter(value -> value.id().equals(link.stateDomainRef())
                    && value.owner().equals(link.target())).findFirst().orElseThrow();
            var expected = @EXPECTED_STATE_RESOURCE@;
            if (fence == null || !fence.resource().equals(expected)) {
                throw new IllegalArgumentException("state call requires its original bound resource fence");
            }
        }
'''
              : '')
      .replaceAll('@EXPECTED_STATE_RESOURCE@', plan.stateScopes.isNotEmpty
          ? 'domain.resource()'
          : 'new group.zn.zero.ownership.OwnershipResource("service-state", domain.id(), domain.generation())')
      .replaceAll('@REMOTE_FIELD@', remote ? 'private ServiceRemoteRuntime remote;\n    void remote(final ServiceRemoteRuntime runtime) { remote = java.util.Objects.requireNonNull(runtime); }' : '')
      .replaceAll(
          '@REMOTE_CALL@',
          typedKafka
              ? 'if (link.remote()) return callRemote(source, link, subject, copied, context);'
              : remote
                  ? (tracing ? _observedRemoteCall
                      : 'if (link.remote()) return remote.call(link, subject, copied, context);')
                  : '')
      .replaceAll('@TRACE_IMPORTS@', tracing ? _traceImports : '')
      .replaceAll('@TRACE_SUPPORT@', tracing ? _traceLifecycle : '')
      .replaceAll('@TRACE_BUDGET@', tracing ? ', traceBudgets.get(id)' : '')
      .replaceAll('@TRACE_SLOT_PARAMETER@', tracing ? ', final ServiceTracing.Budget traceBudget' : '')
      .replaceAll('@TRACE_SLOT_FIELD@', tracing ? 'private final ServiceTracing tracing;' : '')
      .replaceAll('@REGISTER_RESOURCES@', plan.otlpServices.isEmpty ? '没有取得额外资源' : '按需取得服务的追踪出口')
      .replaceAll('@TRACE_SLOT_INIT@', tracing ? 'tracing = traceBudget == null ? null : new ServiceTracing(${plan.otlpServices.isEmpty ? '' : 'id, '}traceBudget);' : '')
      .replaceAll('@INHERIT_TRACE@', tracing ? '.withTrace(context.trace())' : '')
      .replaceAll('@TRACE_HEADER_PARAMETER@', tracing ? ', final String traceParent' : '')
      .replaceAll('@TRACE_HEADER_ARG@', tracing ? ', traceParent' : '')
      .replaceAll('@OBSERVED_PARENT@', tracing ? _observedParent : '')
      .replaceAll('@RECEIVE_CONTEXT@', terminal ? 'receiveContext(link, $receiveContext)' : receiveContext)
      .replaceAll('@TRACE_OPERATION_PARAMETER@', tracing ? ', final String operation' : '')
      .replaceAll('@TRACE_OPERATION_ARG@', tracing ? ', operation' : '')
      .replaceAll('@TRACE_ENTRY@', tracing ? ', "service.request"' : '')
      .replaceAll('@TRACE_LOCAL@', tracing ? ', "service.local"' : '')
      .replaceAll('@TRACE_RECEIVE@', tracing ? ', "service.rpc.receive"' : '')
      .replaceAll('@OBSERVED_INVOKE@', tracing ? _observedInvoke
          .replaceAll('@TRACE_INBOUND_KIND@', kafkaMessages
              ? '("service.message.receive".equals(operation) ? TraceSpanKind.CONSUMER : TraceSpanKind.SERVER)'
              : 'TraceSpanKind.SERVER')
          .replaceAll('@ADMITTED_ARG@', messages ? ', admitted' : '')
          .replaceAll('@ADMITTED_PARAM@', messages ? ', final CompletableFuture<Void> admitted' : '') : '')
      .replaceAll('@TRACE_WRAP@', tracing ? 'context.propagate(' : '')
      .replaceAll('@TRACE_WORK_END@', tracing ? ')' : '')
      .replaceAll('@TRACE_COMPLETE_START@', tracing ? 'context.propagate(() -> ' : '')
      .replaceAll('@TRACE_COMPLETE_END@', tracing ? ').run()' : '')
      .replaceAll('@TRACE@', remote || direct || kafkaMessages ? '(parent.traceId().isEmpty() ? java.util.UUID.randomUUID().toString() : parent.traceId())' : 'parent.traceId()');
}

const _localContext =
    'new ServiceCallContext(context::remainingNanos, null, context.traceId())@INHERIT_TRACE@';

const _receivePolicy = r'''
    private static ServiceCallContext receiveContext(final Link link, final ServiceCallContext context) {
        return link.returnsDirectly() ? context.withoutOutboundCalls() : context;
    }
''';

String _directCall(bool tracing) => (tracing
    ? r'''
        if (link.directTransport() != null) {
            if (source.tracing == null) return direct.call(link, subject, copied, context, "");
            return source.tracing.observe("service." + link.directTransport() + ".call", TraceSpanKind.CLIENT, context,
                    observed -> direct.call(link, subject, copied, observed, observed.trace() == null ? ""
                            : group.zn.zero.log.TraceContextPropagator.inject(observed.trace())));
        }'''
    : r'''
        if (link.directTransport() != null) return direct.call(link, subject, copied, context, "");''');

String _typedDirectHelper(bool tracing) => '''
    private CompletionStage<JsonObject> callDirect(final Slot source, final Link link, final String subject,
            final JsonObject copied, final ServiceCallContext context) {
        ${tracing ? _directCallBody : 'return direct.call(link, subject, copied, context, "");'}
    }
''';

const _directCallBody =
    r'''if (source.tracing == null) return direct.call(link, subject, copied, context, "");
        return source.tracing.observe("service." + link.directTransport() + ".call", TraceSpanKind.CLIENT, context,
                observed -> direct.call(link, subject, copied, observed, observed.trace() == null ? ""
                        : group.zn.zero.log.TraceContextPropagator.inject(observed.trace())));''';

const _traceImports = '''import group.zn.zero.log.TraceSpanKind;
import group.zn.zero.runtime.bootstrap.CloseSequence;
''';

const _traceLifecycle = r'''
    private final Map<String, ServiceTracing.Budget> traceBudgets = new LinkedHashMap<>();
    private CloseSequence traceClosing;

    void prepareTracing(final List<ServiceSpec> selected) {
        for (var spec : selected) {
            var budget = ServiceTracing.prepare(spec.id(), settings);
            if (budget != null) traceBudgets.put(spec.id(), budget);
        }
    }

    java.util.Optional<ServiceTracing.Snapshot> traceSnapshot(final String id) {
        var slot = slots.get(id);
        return slot == null || slot.tracing == null ? java.util.Optional.empty() : java.util.Optional.of(slot.tracing.snapshot());
    }

    void closeTracing() {
        if (traceClosing == null) {
            var actions = new java.util.ArrayList<CloseSequence.Action>();
            for (var slot : new java.util.ArrayList<>(slots.values()).reversed()) {
                if (slot.tracing != null) actions.add(CloseSequence.repeatable(slot.tracing::close));
            }
            traceClosing = new CloseSequence(actions.toArray(CloseSequence.Action[]::new));
        }
        traceClosing.close();
    }
''';

const _observedRemoteCall = '''if (link.remote()) {
            $_observedRemoteBody
        }''';

const _observedRemoteBody =
    r'''if (source.tracing == null) return remote.call(link, subject, copied, context, null);
            return source.tracing.observe("service.rpc.call", TraceSpanKind.CLIENT, context,
                    observed -> remote.call(link, subject, copied, observed, source.tracing));''';

String _typedKafkaHelper(bool tracing) => '''
    private CompletionStage<JsonObject> callRemote(final Slot source, final Link link, final String subject,
            final JsonObject copied, final ServiceCallContext context) {
        ${tracing ? _observedRemoteBody.replaceAll('\n    ', '\n') : 'return remote.call(link, subject, copied, context);'}
    }
''';

const _observedParent =
    r'''var observed = slot != null && slot.tracing != null && slot.subjects.contains(subject)
                ? context.withTrace(slot.tracing.parent(context.traceId(), traceParent)) : context;''';

const _observedInvoke =
    r'''if (slot.tracing == null) return invokeActual(slot, business, subject, request, parent, schedule@ADMITTED_ARG@);
        return slot.tracing.observe(operation, schedule ? TraceSpanKind.INTERNAL : @TRACE_INBOUND_KIND@, parent,
                observed -> invokeActual(slot, business, subject, request, observed, schedule@ADMITTED_ARG@));
    }

    private CompletionStage<JsonObject> invokeActual(final Slot slot, final ServiceBusiness business,
            final String subject, final JsonObject request, final ServiceCallContext parent, final boolean schedule@ADMITTED_PARAM@) {''';

const _runtime = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
@TRACE_IMPORTS@import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Executor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** 所选进程的服务调用组合；固定目标/操作、共用实际业务预算，借用已有执行器。 @author zn */
final class ServiceCallRuntime {
    record Link(String id, String source, String target, Set<String> operations, boolean remote,
            String stateDomainRef, String semantics@RETRY_LINK_FIELD@@DISCOVERY_LINK_FIELD@@DIRECT_LINK_FIELD@@TERMINAL_LINK_FIELD@) { }
    private static final List<Link> LINKS = List.of(@LINKS@);
    static List<Link> links() { return LINKS; }
    @REMOTE_FIELD@@DIRECT_FIELD@
    private final Map<String, Slot> slots = new LinkedHashMap<>();
    private final ServiceSettings settings;
    private volatile boolean ready;
    private volatile boolean stopped;
@RUNTIME_CONSTRUCTOR@    @TRACE_SUPPORT@@LOCAL_ENTRY@@DEFER_RESOURCE_CLOSE@@WAIT_CONTEXT@

    /** 组合根启动时注册；此时没有并发调用，@REGISTER_RESOURCES@。 */
    ServiceBusiness register(final String id, final ServiceBusiness business, final Set<String> subjects) {
        if (ready || stopped || slots.containsKey(id)) throw new IllegalStateException("invalid call runtime registration");
        var slot = new Slot(id, business, subjects, settings.number(@SLOT_CAPACITY_KEY@)@TRACE_BUDGET@);
        slots.put(id, slot);
        return ServiceBusiness.asynchronous((subject, request, context) -> @EXTERNAL_OPERATION_GUARD@);
    }
@NETWORK_ENTRY@@REQUEST_PORT_REGISTRATION@    void executor(final String id, final Executor executor) {
        slots.get(id).executor = java.util.Objects.requireNonNull(executor);
    }
    void publish() {
        for (var slot : slots.values()) if (slot.executor == null) throw new IllegalStateException("call executor not assembled");
        for (var link : LINKS) if (!link.remote()@DIRECT_EXCLUDE@ && slots.containsKey(link.source()) != slots.containsKey(link.target())) {
            throw new IllegalStateException("in-process link escaped its selected process");
        }
@MESSAGE_PUBLISH@        ready = true;
    }
    private CompletionStage<JsonObject> call(final Slot source, final String subject,
            final ServiceCallContext context, final String linkId, final JsonObject request) {
        @MESSAGE_ROUTE@@OPERATION_START@var link = LINKS.stream().filter(value -> value.id().equals(linkId) && value.source().equals(source.id)).findFirst()
            .orElseThrow(() -> new IllegalArgumentException("service call not selected"));
        JsonObject copied = copy(request);
        if (!link.operations().contains(ServiceJson.string(copied, "operation"))) throw new IllegalArgumentException("service operation not allowed");
        if (!source.subjects.contains(subject)) throw new IllegalArgumentException("caller identity not allowed");
        @OPERATION_CALL@@REMOTE_CALL@@DIRECT_CALL@
        @LOCAL_BOUND_CALL@
        return invoke(slots.get(link.target()), subject, copied,
                @LOCAL_CONTEXT@, true@TRACE_LOCAL@);
    }
@MESSAGE_SUPPORT@@TYPED_DIRECT_HELPER@@TYPED_KAFKA_HELPER@@TYPED_STATE_HELPER@@LOCAL_OPERATION_HELPER@    @RECEIVE_POLICY@
    /** 由已验签/授权的固定远程绑定进入；仍共享目标实际业务slot，不开启旁路。 */
    CompletionStage<JsonObject> receive(final String linkId, final String subject, final JsonObject request,
            final java.util.function.LongSupplier remaining, final String traceId@TRACE_HEADER_PARAMETER@) {
        return receive(linkId, subject, request, new ServiceCallContext(remaining, null, traceId)@TRACE_HEADER_ARG@);
    }
    @FENCED_RECEIVE@
    private CompletionStage<JsonObject> receive(final String linkId, final String subject, final JsonObject request,
            final ServiceCallContext context@TRACE_HEADER_PARAMETER@) {
        var link = LINKS.stream().filter(value -> @RECEIVE_REMOTE@ && value.id().equals(linkId)).findFirst()
                .orElseThrow(() -> new IllegalArgumentException("remote service call not selected"));
        @CHECK_FENCE@
        JsonObject copied = copy(request);
        if (@RECEIVED_OPERATION_REJECTED@) throw new IllegalArgumentException("service operation not allowed");@RECEIVED_STATE_INTENT@
        @RECEIVE_OPERATION@@RECEIVE_BUSINESS@
    }
    @STATE_BINDINGS@
    private CompletionStage<JsonObject> invoke(final Slot slot, final String subject, final JsonObject request,
            final ServiceCallContext parent, final boolean schedule@TRACE_OPERATION_PARAMETER@) {
        return invoke(slot, slot == null ? null : slot.business, subject, request, parent, schedule@TRACE_OPERATION_ARG@);
    }
    private CompletionStage<JsonObject> invoke(final Slot slot, final ServiceBusiness business,
            final String subject, final JsonObject request, final ServiceCallContext parent, final boolean schedule@TRACE_OPERATION_PARAMETER@) {
@MESSAGE_ADMISSION_OVERLOAD@        parent.requireRemaining();
        if (!ready || stopped || slot == null || business == null) throw new IllegalStateException("service call runtime not accepting");
        if (!slot.subjects.contains(subject)) throw new IllegalArgumentException("target identity not allowed");
        @OBSERVED_INVOKE@
        slot.acquire();
        var result = new CompletableFuture<JsonObject>();
        var finished = new AtomicBoolean();
        String traceId = @TRACE@;
        var propagated = traceId.equals(parent.traceId()) ? parent : parent.forward(null, traceId);
        var context = parent.forward(
            (link, body) -> {
                if (finished.get()) throw new IllegalStateException("service request already completed");
                return call(slot, subject, propagated, link, body);
            }, traceId);
        Runnable work = @TRACE_WRAP@() -> {
            try {
                parent.requireRemaining();
                var actual = java.util.Objects.requireNonNull(@EXECUTE_BUSINESS@, "actual service work");
                actual.whenComplete((value, failure) -> @TRACE_COMPLETE_START@{
                    JsonObject response = null;
                    Throwable outcome = failure;
                    try {
                        if (failure == null) response = schedule ? copy(value) : value;
                    } catch (RuntimeException | Error invalid) { outcome = invalid; }
                    slot.release(finished);
                    // 先结束实际名额，再通知可能内联发起下一次调用的观察者。
                    if (outcome == null) result.complete(response); else result.completeExceptionally(outcome);
                }@TRACE_COMPLETE_END@);
            } catch (RuntimeException | Error failure) {
                slot.release(finished); result.completeExceptionally(failure);
            }
        }@TRACE_WORK_END@;
        try { if (schedule) slot.executor.execute(work); else work.run();@MESSAGE_ADMIT@ }
        catch (RuntimeException | Error failure) { slot.release(finished); result.completeExceptionally(failure);@MESSAGE_REJECT@ }
        // 外部取消/complete只能改变观察副本，不能结束内部实际阶段或归还slot。
        return result.minimalCompletionStage();
    }
    private static JsonObject copy(final JsonObject value) {
        if (value == null || ServiceJson.encodedBytes(value) > ServiceJson.TEXT_BYTES) throw new IllegalArgumentException("service call JSON out of bounds");
        return ServiceJson.parse(value.toString());
    }
    /** 所有服务同一起点的各自排空期限；供网络关闭复用，不按阶段续期。 */
    Map<String, Long> seal() {
        stopped = true;
        long start = System.nanoTime();
        var deadlines = new LinkedHashMap<String, Long>();
        for (var slot : slots.values()) {
            slot.stop(); deadlines.put(slot.id, start + TimeUnit.MILLISECONDS.toNanos(settings.number(@SLOT_DRAIN_KEY@)));
        }
        return Map.copyOf(deadlines);
    }
    void await(final String id, final long deadline) {
        try { slots.get(id).drained.get(Math.max(0, deadline - System.nanoTime()), TimeUnit.NANOSECONDS); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException("service call drain interrupted; result unknown", failure); }
        catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
            throw new IllegalStateException("service call drain failed; result unknown", failure);
        }
    }
    private static final class Slot {
        private final String id;
        private final ServiceBusiness business;
        @REQUEST_PORT_SLOT@private final Map<String, ServiceBusiness> bound = new LinkedHashMap<>();
        @STATE_SLOT@
        @TRACE_SLOT_FIELD@
        private final Set<String> subjects;
        private final int capacity;
        private final CompletableFuture<Void> drained = new CompletableFuture<>();
        private Executor executor;
        private boolean stopped;
        private int active;
        Slot(final String id, final ServiceBusiness business, final Set<String> subjects, final int capacity@TRACE_SLOT_PARAMETER@) {
            this.id = id; this.business = business; this.subjects = Set.copyOf(subjects); this.capacity = capacity;
            @TRACE_SLOT_INIT@
        }
        synchronized void acquire() {
            if (stopped || active >= capacity) throw new IllegalStateException("service actual work budget unavailable");
            active++;
        }
        void release(final AtomicBoolean finished) {
            if (!finished.compareAndSet(false, true)) return;
            boolean done;
            synchronized (this) { active--; done = stopped && active == 0; }
            if (done) drained.complete(null);
        }
        void stop() {
            boolean done;
            synchronized (this) { stopped = true; done = active == 0; }
            if (done) drained.complete(null);
        }
    }
}
''';

const _localEntry = r'''
    private static final Set<String> LOCAL_ENTRIES = Set.of(@LOCAL_IDS@);

    static boolean usesLocalEntry(final String id) { return LOCAL_ENTRIES.contains(id); }

    private static String budgetKey(final String id, final String name) {
        return id + (usesLocalEntry(id) ? ".runtime.localCall." : ".runtime.network.") + name;
    }

    CompletionStage<JsonObject> enterLocal(final String id, final JsonObject request) {
        if (!usesLocalEntry(id)) throw new IllegalArgumentException("local asynchronous entry not selected");
        long deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(settings.number(budgetKey(id, "requestTimeoutMillis")));
        var copied = copy(request);
@LOCAL_OPERATION_GUARD@@LOCAL_MESSAGE_GUARD@        var context = new ServiceCallContext(() -> deadline - System.nanoTime(), null);
        var actual = invoke(slots.get(id), "local", copied, context, true@TRACE_LOCAL@);
        return actual.thenApply(value -> {
            context.requireRemaining();
            return value;
        }).toCompletableFuture().orTimeout(context.remainingNanos(), TimeUnit.NANOSECONDS).minimalCompletionStage();
    }

''';

const _deferResourceClose =
    r'''    boolean deferLocalResourceClose(final ServiceResources owned) {
        String id = owned.spec().id();
        if (@DEFER_CHECK@) return false;
        var slot = slots.get(id);
        if (slot == null || slot.drained.isDone()) return false;
        slot.drained.thenRun(owned::close).exceptionally(failure -> {
            System.getLogger(ServiceCallRuntime.class.getName()).log(System.Logger.Level.WARNING,
                    "deferred local resource close failed");
            return null;
        });
        return true;
    }
''';

const _localOperationGuard =
    r'''        if (ServiceOperationDispatch.isBoundRequest(copied)) {
            throw new IllegalArgumentException("OPERATION_REQUIRES_BOUND_LINK");
        }
''';

const _messageRoute =
    r'''if (linkId != null && linkId.startsWith(ServiceMessageDispatch.SEND_PREFIX)) {
            return send(source, subject, context, linkId.substring(ServiceMessageDispatch.SEND_PREFIX.length()), request);
        }
        ''';

const _publicationRoute =
    r'''if (linkId != null && linkId.startsWith(ServicePublication.PREFIX)) {
            return publish(source, subject, context, linkId.substring(ServicePublication.PREFIX.length()), request);
        }
        ''';

const _messagePublish =
    r'''        for (var binding : ServiceMessageDispatch.bindings()) {
            if (slots.containsKey(binding.source()) != slots.containsKey(binding.target())) {
                throw new IllegalStateException("message link escaped its selected process");
            }
        }
''';

const _messageAdmissionOverload =
    r'''        return invoke(slot, business, subject, request, parent, schedule@TRACE_OPERATION_ARG@, null);
    }
    private CompletionStage<JsonObject> invoke(final Slot slot, final ServiceBusiness business,
            final String subject, final JsonObject request, final ServiceCallContext parent,
            final boolean schedule@TRACE_OPERATION_PARAMETER@, final CompletableFuture<Void> admitted) {
''';

const _messageRuntimeConstructor =
    r'''    private final java.util.function.LongSupplier messageClock;
    ServiceCallRuntime(final ServiceSettings settings) { this(settings, System::nanoTime); }
    ServiceCallRuntime(final ServiceSettings settings, final java.util.function.LongSupplier messageClock) {
        this.settings = settings;
        this.messageClock = java.util.Objects.requireNonNull(messageClock);
    }
''';

const _kafkaMessageSupport = r'''
    private ServiceKafkaMessageRuntime kafkaMessages;
    void kafkaMessages(final ServiceKafkaMessageRuntime runtime) { kafkaMessages = java.util.Objects.requireNonNull(runtime); }@KAFKA_TRACE_SUPPORT@

    CompletionStage<JsonObject> receiveKafkaMessage(final String linkId, final String subject, final JsonObject request,
            final ServiceCallContext context) {@KAFKA_TRACE_RECEIVE@
        var binding = ServiceMessageDispatch.binding(linkId);
        if (binding == null || !ServiceKafkaMessageRuntime.selected(linkId)) {
            throw new IllegalArgumentException("SERVICE_MESSAGE_LINK_NOT_SELECTED");
        }
        var copied = copy(request);
        binding.validate().accept(copied);
@MARK_SUBSCRIPTION@@KAFKA_OBSERVED_PARENT@        return @KAFKA_MESSAGE_INVOKE@;
    }
''';

const _observedKafkaMessageSupport = r'''

    private CompletionStage<JsonObject> sendObservedKafkaMessage(final Slot source, final String link,
            final String subject, final JsonObject copied, final ServiceCallContext context) {
        if (source.tracing == null) return kafkaMessages.send(link, subject, copied, context).thenApply(ignored -> new JsonObject());
        return source.tracing.observe("service.message.send", TraceSpanKind.PRODUCER, context,
                observed -> kafkaMessages.send(link, subject, copied, observed).thenApply(ignored -> new JsonObject()));
    }''';

const _observedKafkaMessageReceive = r'''
        return receiveKafkaMessage(linkId, subject, request, context, "");
    }

    CompletionStage<JsonObject> receiveKafkaMessage(final String linkId, final String subject, final JsonObject request,
            final ServiceCallContext context, final String traceParent) {''';

const _kafkaObservedParent = r'''        var slot = slots.get(binding.target());
        var observed = slot != null && slot.tracing != null && slot.subjects.contains(subject)
                ? context.withTrace(slot.tracing.parent(context.traceId(), traceParent)) : context;
''';

const _markKafkaSubscription = r'''        if (ServicePublication.subscription(linkId)) copied.addProperty(ServicePublication.SUBSCRIPTION, linkId);
''';

const _kafkaMessageOffer = r'''if (ServiceKafkaMessageRuntime.selected(linkId)) {
                return @ONEWAY_SEND@;
            }
            ''';

const _messageSupport =
    r'''    private CompletionStage<JsonObject> send(final Slot source, final String subject,
            final ServiceCallContext context, final String linkId, final JsonObject request) {
        var admitted = new CompletableFuture<Void>();
        try {
            long started = messageClock.getAsLong();
            var binding = ServiceMessageDispatch.binding(linkId);
            if (binding == null || !binding.source().equals(source.id) || !source.subjects.contains(subject)@DIRECT_MESSAGE_GUARD@) {
                throw new IllegalArgumentException("SERVICE_MESSAGE_LINK_NOT_SELECTED");
            }
            var bounded = @MESSAGE_CONTEXT@.limited(
                    started + TimeUnit.MILLISECONDS.toNanos(binding.deadlineMillis()), messageClock);
            bounded.requireRemaining();
            var copied = copy(request);
            binding.validate().accept(copied);
            @DIRECT_MESSAGE_OFFER@
        } catch (RuntimeException failure) {
            admitted.completeExceptionally(failure);
        }
        return admitted.thenApply(ignored -> new JsonObject()).minimalCompletionStage();
    }

@PUBLICATION_SUPPORT@@KAFKA_PUBLICATION_SUPPORT@    private static void observeMessage(final String id, final ServiceCallContext bounded,
            final CompletionStage<JsonObject> actual) {
        actual.handle((result, failure) -> {
            if (bounded.remainingNanos() == 0) return "SERVICE_MESSAGE_DEADLINE_EXCEEDED";
            if (failure != null) return "SERVICE_MESSAGE_HANDLER_FAILED";
            return ServiceMessageDispatch.isHandled(result) ? null : "SERVICE_MESSAGE_HANDLER_UNBOUND";
        }).toCompletableFuture().orTimeout(bounded.remainingNanos(), TimeUnit.NANOSECONDS)
                .whenComplete((outcome, timeout) -> {
                    if (timeout != null) outcome = "SERVICE_MESSAGE_DEADLINE_EXCEEDED";
                    if (outcome == null) return;
                    System.getLogger(ServiceCallRuntime.class.getName()).log(System.Logger.Level.WARNING,
                            outcome + " relation=" + id);
                });
    }

''';

const _messageOffer = r'''var target = slots.get(binding.target());
        var actual = invoke(target, @MESSAGE_HANDLER@,
                subject, copied, bounded, true@TRACE_MESSAGE@, admitted);
        if (!admitted.isCompletedExceptionally()) observeMessage(linkId, bounded, actual);''';

const _publicationSupport =
    '''    private CompletionStage<JsonObject> publish(final Slot source, final String subject,
            final ServiceCallContext context, final String port, final JsonObject request) {
        long started = messageClock.getAsLong();
        var relations = ServicePublication.relations(port);
        if (relations == null || !source.subjects.contains(subject)) {
            throw new IllegalArgumentException("SERVICE_PUBLICATION_PORT_NOT_SELECTED");
        }
@KAFKA_PUBLICATION_GUARD@        var first = ServiceMessageDispatch.binding(relations.getFirst());
        if (!first.source().equals(source.id)) throw new IllegalArgumentException("SERVICE_PUBLICATION_PORT_NOT_SELECTED");
        context.requireRemaining();
        var copied = copy(request);
        first.validate().accept(copied);
        var result = new JsonObject();
        for (String id : relations) {
            var admitted = new CompletableFuture<Void>();
            var binding = ServiceMessageDispatch.binding(id);
            try {
                var bounded = @MESSAGE_CONTEXT@.limited(
                        started + TimeUnit.MILLISECONDS.toNanos(binding.deadlineMillis()), messageClock);
                bounded.requireRemaining();
                var delivery = copied.deepCopy();
                delivery.addProperty(ServicePublication.SUBSCRIPTION, id);
                offerMessage(id, binding, subject, delivery, bounded, admitted);
            } catch (RuntimeException failure) {
                admitted.completeExceptionally(failure);
            }
            // Executor submission has settled admission before the loop advances.
            result.addProperty(id, !admitted.isCompletedExceptionally());
        }
        return CompletableFuture.completedStage(result);
    }

    private void offerMessage(final String linkId, final ServiceMessageDispatch.Binding binding,
            final String subject, final JsonObject copied, final ServiceCallContext bounded,
            final CompletableFuture<Void> admitted) {
        $_messageOffer
    }

''';

const _kafkaPublicationRoute = r'''if (linkId != null && linkId.startsWith(ServicePublication.KAFKA_PREFIX)) {
            return publishKafka(source, subject, context, linkId.substring(ServicePublication.KAFKA_PREFIX.length()), request);
        }
        ''';

const _kafkaPublicationGuard = r'''        if (ServiceKafkaMessageRuntime.selected(relations.getFirst())) {
            throw new IllegalArgumentException("SERVICE_PUBLICATION_REQUIRES_KAFKA_SEND");
        }
''';

const _kafkaPublicationSupport = r'''    private CompletionStage<JsonObject> publishKafka(final Slot source, final String subject,
            final ServiceCallContext context, final String port, final JsonObject request) {
        long started = messageClock.getAsLong();
        var relations = ServicePublication.relations(port);
        if (relations == null || !source.subjects.contains(subject) || !ServiceKafkaMessageRuntime.selected(relations.getFirst())) {
            throw new IllegalArgumentException("SERVICE_KAFKA_PUBLICATION_PORT_NOT_SELECTED");
        }
        String link = relations.getFirst();
        var binding = ServiceMessageDispatch.binding(link);
        if (!binding.source().equals(source.id)) throw new IllegalArgumentException("SERVICE_KAFKA_PUBLICATION_PORT_NOT_SELECTED");
        var bounded = @MESSAGE_CONTEXT@.limited(
                started + TimeUnit.MILLISECONDS.toNanos(binding.deadlineMillis()), messageClock);
        bounded.requireRemaining();
        var copied = copy(request);
        binding.validate().accept(copied);
        return @PUBLICATION_SEND@;
    }

''';

const _waitContext = r'''
    private static final ThreadLocal<ServiceCallContext> WAIT_CONTEXT = new ThreadLocal<>();

    static boolean ownsWaitContext(final ServiceCallContext context) {
        return Thread.currentThread().isVirtual() && WAIT_CONTEXT.get() == context;
    }

    private static CompletionStage<JsonObject> executeBusiness(final Slot slot, final ServiceBusiness business,
            final String subject, final JsonObject request, final ServiceCallContext context, final boolean scheduled) {
        if (!scheduled || !usesLocalEntry(slot.id) || !Thread.currentThread().isVirtual()) {
            return business.executeAsync(subject, request, context);
        }
        WAIT_CONTEXT.set(context);
        try {
            return business.executeAsync(subject, request, context);
        } finally {
            WAIT_CONTEXT.remove();
        }
    }
''';

const _operationCall =
    r'''var binding = ServiceOperationDispatch.binding(linkId);
        if (binding != null) {
            var bounded = @LOCAL_CONTEXT@.limited(started + TimeUnit.MILLISECONDS.toNanos(binding.deadlineMillis()));
            bounded.requireRemaining();
            binding.validateRequest().accept(copied);
            var actual = @OPERATION_INVOKE@;
            // The observer deadline does not complete or release the actual target work.
            @TYPED_OBSERVER_START@actual.thenApply(value -> {
                @TYPED_REMAINING_CHECK@bounded.requireRemaining();
                binding.validateResult().accept(value);
                return value;
            }).toCompletableFuture()@TYPED_OBSERVER_END@;
        }
        ''';

const _observerTimeout =
    '.orTimeout(bounded.remainingNanos(), TimeUnit.NANOSECONDS).minimalCompletionStage()';
const _modeAwareObserverStart =
    r'''boolean wait = ServiceOperationDispatch.waitsSynchronously(linkId);
            var observation = ''';
const _modeAwareObserverEnd = r''';
            // 同步调用的等待者直接计时，保留目标自行返回的 TimeoutException。
            return (wait ? observation : observation.orTimeout(bounded.remainingNanos(), TimeUnit.NANOSECONDS)).minimalCompletionStage()''';

const _receiveOperation =
    r'''var binding = ServiceOperationDispatch.binding(linkId);
        if (binding != null) binding.validateRequest().accept(copied);
        ''';

const _requestPortRegistration = r'''    void requestPorts(final String id, final Map<String, ServiceBusiness> handlers) {
        if (ready || stopped) throw new IllegalStateException("request port registration closed");
        slots.get(id).requestPorts = Map.copyOf(handlers);
    }

''';

const _localOperationHelper = r'''    private CompletionStage<JsonObject> invokeLocalOperation(final Link link, final String subject,
            final JsonObject request, final ServiceCallContext bounded) {
        var slot = slots.get(link.target());
        var handler = slot == null ? null : ServiceRequestPorts.handler(link.id(), slot.requestPorts, slot.business);
        return invoke(slot, handler, subject, request, bounded, true@TRACE_LOCAL@);
    }

''';

const _rejectTypedRemoteState = r'''ServiceTypedStateBindings.uses(linkId)
                ? !ServiceTypedStateBindings.allowsRemoteCommit(linkId, ServiceJson.string(copied, "operation"))
                : !link.operations().contains(ServiceJson.string(copied, "operation"))''';

const _typedStateIntent = r'''var raw = ServiceTypedStateBindings.intent(link.id(), request);
        ServiceStateProtocol.intent(subject, raw);
        ''';

const _typedStateRemote = r'''if (link.remote()) {
            return callRemote(source, link, subject, raw, parent).thenApply(ServiceTypedStateBindings::result);
        }
        ''';

const _typedStateCall = r'''
    private CompletionStage<JsonObject> callTypedState(@STATE_SOURCE@final Link link, final String subject,
            final JsonObject request, final ServiceCallContext parent) {
        @STATE_REMOTE_BRANCH@var target = slots.get(link.target());
        var state = target == null ? null : target.states.get(link.id());
        if (state == null) throw new IllegalStateException("bound typed state service not assembled");
        @STATE_LOCAL_INTENT@final group.zn.zero.ownership.OwnershipLease fence;
        try { fence = ServiceTypedStateBindings.writes(link.id()) ? state.fence() : null; }
        catch (group.zn.zero.ownership.OwnershipException failure) { throw group.zn.zero.core.error.ZeroException.of(failure.errorCode()); }
        var next = new ServiceCallContext(parent::remainingNanos, null, parent.traceId(), fence)@STATE_TRACE@;
        return invoke(target, target.bound.get(link.id()), subject, raw, next, true@TRACE_LOCAL@)
                .thenApply(ServiceTypedStateBindings::result);
    }
''';

const _receiveOperationResult = r'''var actual = @INVOKE@;
        return binding == null ? actual : actual.thenApply(value -> {
            binding.validateResult().accept(value);
            return value;
        });''';

const _operationEntry = r'''{
@MESSAGE_RAW_GUARD@            if (ServiceOperationDispatch.isBoundRequest(request)) {
                throw new IllegalArgumentException("OPERATION_REQUIRES_BOUND_LINK");
            }
            return invoke(slot, subject, request, context, false@TRACE_ENTRY@);
        }''';

const _messageEntry = r'''{
            ServiceMessageDispatch.requireRequestResponse(request);
            return invoke(slot, subject, request, context, false@TRACE_ENTRY@);
        }''';

const _networkEntry = r'''    /** 只交给认证并校验监听与选择器的 ServiceNetwork。 */
    ServiceBusiness networkEntry(final String id) {
        var slot = slots.get(id);
        return ServiceBusiness.asynchronous((subject, request, context) ->
                @NETWORK_INVOKE@);
    }

''';

const _networkModulePorts = r'''    /** 监听已经认证并解析出本职责的稳定提供端口。 */
    ServiceOperationDispatch.ModuleIngressHandler networkPorts(final String id) {
        var slot = slots.get(id);
        return (port, subject, request, context) -> invoke(slot,
                ServiceOperationDispatch.portHandler(slot.requestPorts, port),
                subject, request, context, false@TRACE_ENTRY@);
    }

''';
