/// 只在选择 gRPC 直连时生成。Protobuf BytesValue 封装已有的有界 UTF-8 JSON。
String serviceGrpcEndpointJava(bool encrypted) => _endpoint
    .replaceAll('@SSL_IMPORTS@', encrypted ? _tlsImports : '')
    .replaceAll('@SERVER_TLS@', encrypted ? _serverTls : '')
    .replaceAll('@CHANNEL_SECURITY@',
        encrypted ? _channelTls : 'builder.usePlaintext();')
    .replaceAll('@CLIENT_TLS_HELPER@', encrypted ? _clientTlsHelper : '');

const _endpoint = r'''package group.zn.zero.prototype;

import com.google.common.util.concurrent.FutureCallback;
import com.google.common.util.concurrent.Futures;
import com.google.common.util.concurrent.MoreExecutors;
import com.google.gson.JsonObject;
import com.google.protobuf.ByteString;
import com.google.protobuf.BytesValue;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpRequestHandler;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import io.grpc.CallOptions;
import io.grpc.ClientInterceptors;
import io.grpc.Context;
import io.grpc.ForwardingServerCall;
import io.grpc.ForwardingServerCallListener;
import io.grpc.ManagedChannel;
import io.grpc.Metadata;
import io.grpc.MethodDescriptor;
import io.grpc.Server;
import io.grpc.ServerCall;
import io.grpc.ServerCallHandler;
import io.grpc.ServerInterceptor;
import io.grpc.ServerServiceDefinition;
import io.grpc.Status;
import io.grpc.netty.shaded.io.grpc.netty.NettyChannelBuilder;
import io.grpc.netty.shaded.io.grpc.netty.NettyServerBuilder;
import io.grpc.netty.shaded.io.netty.channel.Channel;
import io.grpc.netty.shaded.io.netty.channel.ChannelOption;
import io.grpc.netty.shaded.io.netty.channel.nio.NioEventLoopGroup;
import io.grpc.netty.shaded.io.netty.channel.socket.nio.NioServerSocketChannel;
import io.grpc.netty.shaded.io.netty.channel.socket.nio.NioSocketChannel;
import io.grpc.netty.shaded.io.netty.util.concurrent.DefaultThreadFactory;
import io.grpc.protobuf.ProtoUtils;
import io.grpc.stub.ClientCalls;
import io.grpc.stub.MetadataUtils;
import io.grpc.stub.ServerCallStreamObserver;
import io.grpc.stub.ServerCalls;
import io.grpc.stub.StreamObserver;
@SSL_IMPORTS@
import java.io.IOException;
import java.net.InetSocketAddress;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.LongSupplier;

/** h2c 或 TLS 一元传输。每个服务只为选中的方向取得监听或客户端。 @author zn */
final class ServiceGrpcEndpoint implements ServiceDirectEndpoint {
    static final Metadata.Key<String> ASSERTION =
            Metadata.Key.of("x-zero-direct-assertion", Metadata.ASCII_STRING_MARSHALLER);
    private static final Metadata.Key<String> TRACE = Metadata.Key.of("traceparent", Metadata.ASCII_STRING_MARSHALLER);
    static final String NATIVE_DEADLINE = "x-zero-local-deadline";
    private static final int MESSAGE_BYTES = ServiceJson.TEXT_BYTES + 16;
    private static final int METADATA_BYTES = 8192;
    private final ServiceDirectRuntime.Prepared config;
    private final ZeroRuntimeExecutors execution;
    private final Map<String, ManagedChannel> clients = new LinkedHashMap<>();
    private final Map<String, MethodDescriptor<BytesValue, BytesValue>> outgoing = new LinkedHashMap<>();
    private final StreamDrain streams = new StreamDrain();
    private NioEventLoopGroup boss;
    private NioEventLoopGroup workers;
    private Server server;
    private final CloseSequence closing = new CloseSequence(
            CloseSequence.once(this::closeServer), CloseSequence.once(this::closeClients),
            CloseSequence.once(() -> closeGroup(workers)), CloseSequence.once(() -> closeGroup(boss)));

    ServiceGrpcEndpoint(final ServiceDirectRuntime.Prepared config, final ZeroRuntimeExecutors execution) {
        this.config = config;
        this.execution = execution;
    }
    @Override public void start(final HttpRequestHandler handler) {
        workers = new NioEventLoopGroup(2, new DefaultThreadFactory("service-grpc-io", true));
        for (var binding : config.outbound().values()) {
            var route = binding.route();
            outgoing.put(route.id(), descriptor(route.path()));
            clients.computeIfAbsent(route.target(), ignored -> channel(route));
        }
        if (config.inbound().isEmpty()) return;
        boss = new NioEventLoopGroup(1, new DefaultThreadFactory("service-grpc-accept", true));
        var services = new LinkedHashMap<String, ServerServiceDefinition.Builder>();
        for (var binding : config.inbound().values()) {
            var route = binding.route();
            var method = descriptor(route.path());
            services.computeIfAbsent(method.getServiceName(), ServerServiceDefinition::builder)
                    .addMethod(method, unary(route, handler));
        }
        var listener = config.inbound().values().iterator().next().route();
        var builder = NettyServerBuilder.forAddress(new InetSocketAddress(listener.listenAddress(), listener.port()))
                .channelFactory(() -> new BoundedListener(config.maxConnections()))
                .bossEventLoopGroup(boss).workerEventLoopGroup(workers)
                .intercept(streams)
                .executor(execution.remoteIoExecutor()).maxInboundMessageSize(MESSAGE_BYTES)
                .maxInboundMetadataSize(METADATA_BYTES).maxConcurrentCallsPerConnection(Math.min(64, config.maxWork()))
                .maxConnectionIdle(config.requestMillis(), TimeUnit.MILLISECONDS)
                .withOption(ChannelOption.SO_BACKLOG, Math.min(128, config.maxConnections()))
                .neverIndexMetadataKey(ASSERTION);
        for (var service : services.values()) builder.addService(service.build());
        try {
            @SERVER_TLS@
            server = builder.build();
            server.start();
        } catch (IOException failure) {
            throw new IllegalStateException(ServiceEndpoints.listenerStartMessage(listener.endpointPrefix(),
                    listener.encrypted() ? ".listenAddress" : null, listener.listenAddress(), listener.port()), failure);
        }
    }

    private ManagedChannel channel(final ServiceDirectRuntime.Route route) {
        var builder = NettyChannelBuilder.forAddress(route.destination(), route.port()).disableRetry()
                .channelType(NioSocketChannel.class).eventLoopGroup(workers)
                .executor(execution.remoteIoExecutor()).proxyDetector(ignored -> null)
                .maxInboundMessageSize(MESSAGE_BYTES).maxInboundMetadataSize(METADATA_BYTES)
                .neverIndexMetadataKey(ASSERTION);
        @CHANNEL_SECURITY@
        return builder.build();
    }
    @CLIENT_TLS_HELPER@
    static MethodDescriptor<BytesValue, BytesValue> descriptor(final String path) {
        var codec = ProtoUtils.marshaller(BytesValue.getDefaultInstance());
        return MethodDescriptor.<BytesValue, BytesValue>newBuilder().setType(MethodDescriptor.MethodType.UNARY)
                .setFullMethodName(path.substring(1)).setRequestMarshaller(codec).setResponseMarshaller(codec).build();
    }

    private static ServerCallHandler<BytesValue, BytesValue> unary(final ServiceDirectRuntime.Route route,
            final HttpRequestHandler handler) {
        return (call, headers) -> {
            var replyProof = new AtomicReference<String>();
            var forwarded = new ForwardingServerCall.SimpleForwardingServerCall<BytesValue, BytesValue>(call) {
                @Override public void sendHeaders(final Metadata response) {
                    if (replyProof.get() != null) response.put(ASSERTION, replyProof.get());
                    super.sendHeaders(response);
                }
            };
            var metadata = new LinkedHashMap<String, String>();
            metadata.put("content-type", "application/json");
            String assertion = single(headers, ASSERTION);
            String trace = single(headers, TRACE);
            if (assertion != null) metadata.put(ServiceDirectProof.HEADER, assertion);
            if (trace != null) metadata.put("traceparent", trace);
            return ServerCalls.asyncUnaryCall((BytesValue body, StreamObserver<BytesValue> observer) -> {
                var deadline = Context.current().getDeadline();
                if (deadline != null) {
                    long left = Math.max(0, Math.min(TimeUnit.MINUTES.toNanos(5), deadline.timeRemaining(TimeUnit.NANOSECONDS)));
                    metadata.put(NATIVE_DEADLINE, Long.toString(System.nanoTime() + left));
                }
                handler.handle(new HttpRequest(route.method(), route.path(), metadata, body.getValue().toByteArray()))
                        .whenComplete((response, failure) -> {
                            if (((ServerCallStreamObserver<BytesValue>) observer).isCancelled()) return;
                            if (failure != null) observer.onError(Status.INTERNAL.asRuntimeException());
                            else if (response.status() != 200) observer.onError(status(response.status()).asRuntimeException());
                            else {
                                replyProof.set(ServiceDirectProof.header(response.headers(), ServiceDirectProof.HEADER));
                                observer.onNext(BytesValue.of(ByteString.copyFrom(response.body())));
                                observer.onCompleted();
                            }
                        });
            }).startCall(forwarded, headers);
        };
    }

    private static Status status(final int code) {
        return switch (code) {
            case 400 -> Status.INVALID_ARGUMENT;
            case 401 -> Status.UNAUTHENTICATED;
            case 403 -> Status.PERMISSION_DENIED;
            case 404 -> Status.UNIMPLEMENTED;
            case 408 -> Status.DEADLINE_EXCEEDED;
            case 409 -> Status.ALREADY_EXISTS;
            case 503 -> Status.RESOURCE_EXHAUSTED;
            default -> Status.INTERNAL;
        };
    }

    @Override public CompletionStage<JsonObject> send(final ServiceDirectRuntime.Route route, final ServiceDirectProof proof,
            final String subject, final JsonObject body, final LongSupplier remaining, final String traceId,
            final String traceParent) {
        var message = ServiceDirectProof.request(route, body, remaining, traceId, traceParent);
        var outgoingHeaders = new Metadata();
        outgoingHeaders.put(ASSERTION, proof.sign(route, false, subject, message));
        if (!traceParent.isEmpty()) outgoingHeaders.put(TRACE, traceParent);
        var incomingHeaders = new AtomicReference<Metadata>();
        var channel = ClientInterceptors.intercept(clients.get(route.target()),
                MetadataUtils.newAttachHeadersInterceptor(outgoingHeaders),
                MetadataUtils.newCaptureMetadataInterceptor(incomingHeaders, new AtomicReference<>()));
        ServiceDirectProof.requireRemaining(remaining, message.deadline());
        var call = channel.newCall(outgoing.get(route.id()),
                CallOptions.DEFAULT.withDeadlineAfter(Math.max(0, remaining.getAsLong()), TimeUnit.NANOSECONDS));
        var result = new CompletableFuture<BytesValue>();
        Futures.addCallback(ClientCalls.futureUnaryCall(call, BytesValue.of(ByteString.copyFrom(message.body()))),
                new FutureCallback<BytesValue>() {
                    @Override public void onSuccess(final BytesValue value) { result.complete(value); }
                    @Override public void onFailure(final Throwable failure) { result.completeExceptionally(failure); }
                }, MoreExecutors.directExecutor());
        return result.handle((value, failure) -> {
            ServiceDirectProof.requireRemaining(remaining, message.deadline());
            if (failure != null) throw ZeroException.of(error(failure));
            return value;
        }).thenCompose(response -> {
            String assertion = single(incomingHeaders.get(), ASSERTION);
            if (assertion == null) throw ZeroException.of(RpcErrorCode.INVALID_REQUEST);
            return proof.verifiedResult(route, subject, message, response.getValue().toByteArray(), assertion, remaining);
        });
    }

    private static RpcErrorCode error(final Throwable failure) {
        return switch (Status.fromThrowable(failure).getCode()) {
            case DEADLINE_EXCEEDED -> RpcErrorCode.REQUEST_TIMEOUT;
            case UNAUTHENTICATED, PERMISSION_DENIED, INVALID_ARGUMENT, ALREADY_EXISTS -> RpcErrorCode.INVALID_REQUEST;
            case RESOURCE_EXHAUSTED -> RpcErrorCode.OVERLOADED;
            case UNIMPLEMENTED -> RpcErrorCode.SERVICE_NOT_FOUND;
            case CANCELLED, UNAVAILABLE -> RpcErrorCode.TRANSPORT_UNAVAILABLE;
            default -> RpcErrorCode.HANDLER_FAILED;
        };
    }
    private static String single(final Metadata metadata, final Metadata.Key<String> key) {
        if (metadata == null) return null;
        var values = metadata.getAll(key);
        if (values == null) return null;
        var items = values.iterator();
        String value = items.next();
        return items.hasNext() ? null : value;
    }

    @Override public int port() { return server == null ? -1 : server.getPort(); }
    @Override public CompletionStage<Void> stop() {
        if (server == null) return CompletableFuture.completedStage(null);
        var drained = streams.stop();
        server.shutdown();
        return drained;
    }
    @Override public void close() { closing.close(); }
    private void closeServer() throws InterruptedException {
        if (server == null) return;
        server.shutdownNow();
        if (!server.awaitTermination(config.closeMillis(), TimeUnit.MILLISECONDS)) {
            throw new IllegalStateException("gRPC server did not terminate");
        }
    }
    private void closeClients() {
        var actions = clients.values().stream().map(client -> CloseSequence.once(() -> {
            client.shutdownNow();
            if (!client.awaitTermination(config.closeMillis(), TimeUnit.MILLISECONDS)) {
                throw new IllegalStateException("gRPC client did not terminate");
            }
        })).toArray(CloseSequence.Action[]::new);
        new CloseSequence(actions).close();
    }
    private void closeGroup(final NioEventLoopGroup group) throws InterruptedException {
        if (group == null) return;
        var closed = group.shutdownGracefully(0, config.closeMillis(), TimeUnit.MILLISECONDS);
        if (!closed.await(config.closeMillis(), TimeUnit.MILLISECONDS) || !closed.isSuccess()) {
            throw new IllegalStateException("gRPC IO did not terminate", closed.cause());
        }
    }

    /** 等待已接入的 RPC 流。连接的 GOAWAY 握手及最终回收由服务关闭负责。 */
    private static final class StreamDrain implements ServerInterceptor {
        private final CompletableFuture<Void> drained = new CompletableFuture<>();
        private int active;
        private boolean stopped;

        @Override public <ReqT, RespT> ServerCall.Listener<ReqT> interceptCall(final ServerCall<ReqT, RespT> call,
                final Metadata headers, final ServerCallHandler<ReqT, RespT> handler) {
            if (!admit()) {
                call.close(Status.RESOURCE_EXHAUSTED, new Metadata());
                return new ServerCall.Listener<>() { };
            }
            try {
                var listener = handler.startCall(call, headers);
                return new ForwardingServerCallListener.SimpleForwardingServerCallListener<>(listener) {
                    @Override public void onComplete() {
                        try { super.onComplete(); } finally { finished(); }
                    }
                    @Override public void onCancel() {
                        try { super.onCancel(); } finally { finished(); }
                    }
                };
            } catch (RuntimeException | Error failure) {
                finished();
                throw failure;
            }
        }

        private synchronized boolean admit() {
            if (stopped) return false;
            active++;
            return true;
        }

        private void finished() {
            boolean empty;
            synchronized (this) { empty = --active == 0 && stopped; }
            if (empty) drained.complete(null);
        }

        CompletionStage<Void> stop() {
            boolean empty;
            synchronized (this) { stopped = true; empty = active == 0; }
            if (empty) drained.complete(null);
            return drained.minimalCompletionStage();
        }
    }

    /** 在 child 注册、HTTP/2 握手和业务分派前约束已接受连接。 */
    private static final class BoundedListener extends NioServerSocketChannel {
        private final AtomicInteger children = new AtomicInteger();
        private final int maximum;
        BoundedListener(final int maximum) { this.maximum = maximum; }
        @Override protected int doReadMessages(final List<Object> messages) throws Exception {
            int accepted = super.doReadMessages(messages);
            if (accepted <= 0) return accepted;
            var child = (Channel) messages.getLast();
            if (children.get() >= maximum) {
                messages.removeLast();
                child.unsafe().closeForcibly();
                return 0;
            }
            children.incrementAndGet();
            child.closeFuture().addListener(ignored -> children.decrementAndGet());
            return accepted;
        }
    }
}
''';

const _tlsImports = '''
import io.grpc.netty.shaded.io.grpc.netty.GrpcSslContexts;
import io.grpc.netty.shaded.io.netty.handler.ssl.SslContext;
import io.grpc.netty.shaded.io.netty.handler.ssl.SslContextBuilder;
import io.grpc.netty.shaded.io.netty.handler.ssl.SslProvider;
import javax.net.ssl.TrustManagerFactory;
''';

const _serverTls = '''
if (listener.encrypted()) {
                builder.sslContext(GrpcSslContexts.configure(SslContextBuilder.forServer(config.tls().identity()), SslProvider.JDK)
                        .protocols("TLSv1.3", "TLSv1.2").build())
                        .handshakeTimeout(config.tls().handshakeMillis(), TimeUnit.MILLISECONDS);
            }''';

const _channelTls = '''
if (route.encrypted()) {
            builder.sslContext(clientTls(config.tls().clients().get(route.target())));
        } else {
            builder.usePlaintext();
        }''';

const _clientTlsHelper = '''
static SslContext clientTls(final TrustManagerFactory trust) {
        try {
            return GrpcSslContexts.configure(SslContextBuilder.forClient(), SslProvider.JDK)
                    .trustManager(trust).protocols("TLSv1.3", "TLSv1.2").build();
        } catch (javax.net.ssl.SSLException failure) {
            throw new IllegalStateException("gRPC direct trust could not start");
        }
    }
''';
