import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceLeaseProtocolJava(List<LeaseDirectoryPlan> directories) {
  final replicas = directories.any((directory) => directory.replica != null);
  final specs = [
    for (final directory in directories)
      'new Spec(${jsonEncode(directory.id)}, ${jsonEncode(directory.call.id)}, '
          '${jsonEncode(directory.call.source)}, ${jsonEncode(directory.call.target)}, '
          '${jsonEncode(directory.receiverProcess)}, ${directory.target.port}, '
          '${directory.target.leaseMillis}, ${directory.target.heartbeatMillis}, '
          '${directory.target.requestTimeoutMillis}, '
          '${directory.target.watchCapacity ?? 0}, '
          '${directory.target.minRefreshMillis ?? 0}'
          '${directory.replica == null ? '' : _replicaArguments(directory.replica!)})',
  ].join(',\n            ');
  return _protocol.replaceAll('@SPECS@', specs)
      .replaceAll('@MEMBER_FIELDS@', replicas ? ', String memberKey, List<String> members' : '')
      .replaceAll('@MEMBER_METHODS@', replicas ? _memberMethods : '')
      .replaceAll('@BODY_LIMIT@', replicas ? '8192' : '4096');
}

String _replicaArguments(StatelessReplicaAssembly assembly) =>
    ', ${jsonEncode(assembly.memberKey)}, '
    'List.of(${assembly.group.members.map(jsonEncode).join(', ')})';

const _memberMethods = r'''
        Spec(final String node, final String link, final String caller, final String receiver,
                final String process, final int port, final int leaseMillis, final int heartbeatMillis,
                final int timeoutMillis, final int watchCapacity, final int minRefreshMillis) {
            this(node, link, caller, receiver, process, port, leaseMillis, heartbeatMillis, timeoutMillis,
                    watchCapacity, minRefreshMillis, "", List.of());
        }

        boolean replicated() { return !members.isEmpty(); }

        String validateMember(final String member) {
            if (!members.contains(member)) throw new IllegalArgumentException("unknown lease replica member");
            return member;
        }

        String member(final ServiceSettings settings) {
            return replicated() ? validateMember(settings.text(memberKey)) : "";
        }

        static String receiverIdentity(final String service, final ServiceProcesses.Startup startup,
                final ServiceSettings settings) {
            var selected = SPECS.stream().filter(spec -> spec.receiver().equals(service) && spec.replicated()).findFirst();
            return selected.map(spec -> spec.member(settings) + ":" + startup.incarnationId())
                    .orElse(startup.incarnationId());
        }
''';

const _protocol = r'''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.rpc.error.RpcErrorCode;
import group.zn.zero.runtime.bootstrap.CloseSequence;
import group.zn.zero.runtime.bootstrap.ZeroRuntimeExecutors;
import java.io.ByteArrayOutputStream;
import java.net.ProxySelector;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.ByteBuffer;
import java.time.Duration;
import java.util.List;
import java.util.Set;
import java.util.UUID;
import java.util.concurrent.CancellationException;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Flow;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.LongSupplier;

/** Wire contract shared by the directory and its selected clients. @author zn */
final class ServiceLeaseProtocol {
    static final int BODY_BYTES = @BODY_LIMIT@;
    static final String PATH = "/lease/v1";
    static final List<Spec> SPECS = List.of(
            @SPECS@);

    record Spec(String node, String link, String caller, String receiver, String process, int port,
            int leaseMillis, int heartbeatMillis, int timeoutMillis, int watchCapacity, int minRefreshMillis@MEMBER_FIELDS@) {@MEMBER_METHODS@
        String clientKey(final String role) { return role + ".leaseDirectory.credentialsFile"; }
        String serverKey(final String role) { return node + ".leaseDirectory." + role + ".credentialsFile"; }
        int maximumWatchMillis() { return timeoutMillis - 100; }
        ServiceDirectRuntime.Route route(final String role, final String action) {
            return new ServiceDirectRuntime.Route("lease." + node + "." + role, role, node, "lease-directory",
                    "POST", PATH, port, timeoutMillis, action, "", "");
        }
        boolean permits(final String role, final String action) {
            return switch (action) {
                case "lookup" -> caller.equals(role);
                case "watch" -> watchCapacity > 0 && caller.equals(role);
                case "register", "renew", "withdraw" -> receiver.equals(role);
                default -> false;
            };
        }
    }

    private ServiceLeaseProtocol() { }

    static String identity() { return UUID.randomUUID().toString().replace("-", ""); }

    static String token(final JsonObject body, final String field) {
        String value = ServiceJson.string(body, field);
        if (!value.matches("[0-9a-f]{32}")) throw new IllegalArgumentException("invalid directory identity");
        return value;
    }

    static JsonObject request(final String role, final String action) {
        var body = new JsonObject();
        body.addProperty("role", role);
        body.addProperty("action", action);
        return body;
    }

    static JsonObject result(final String status) {
        var body = new JsonObject();
        body.addProperty("status", status);
        return body;
    }

    static void fields(final JsonObject body, final String... fields) {
        ServiceJson.keys(body, Set.of(fields));
    }

    static final class Client implements AutoCloseable {
        record Exchange(CompletionStage<JsonObject> completion, Runnable cancel) { }

        private final Spec spec;
        private final String role;
        private final ServiceDirectProof proof;
        private final ZeroRuntimeExecutors execution;
        private final HttpClient client;
        private final CloseSequence closing;

        Client(final Spec spec, final String role, final ServiceDirectProof proof, final ZeroRuntimeExecutors execution) {
            this.spec = spec;
            this.role = role;
            this.proof = proof;
            this.execution = execution;
            client = HttpClient.newBuilder().executor(execution.remoteIoExecutor())
                    .proxy(ProxySelector.of(null)).followRedirects(HttpClient.Redirect.NEVER)
                    .connectTimeout(Duration.ofMillis(spec.timeoutMillis()))
                    .version(HttpClient.Version.HTTP_1_1).build();
            closing = new CloseSequence(CloseSequence.once(() -> {
                client.shutdownNow();
                try {
                    if (!client.awaitTermination(Duration.ofMillis(spec.timeoutMillis()))) {
                        throw new IllegalStateException("directory client did not close");
                    }
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    throw new IllegalStateException("directory client close interrupted", interrupted);
                }
            }));
        }

        CompletionStage<JsonObject> exchange(final JsonObject body, final LongSupplier parent) {
            return begin(body, parent).completion();
        }

        Exchange begin(final JsonObject body, final LongSupplier parent) {
            long started = System.nanoTime();
            long cap = TimeUnit.MILLISECONDS.toNanos(spec.timeoutMillis());
            LongSupplier remaining = () -> Math.min(parent.getAsLong(), cap - (System.nanoTime() - started));
            var route = spec.route(role, ServiceJson.string(body, "action"));
            var message = ServiceDirectProof.request(route, body, remaining, "", "");
            var request = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + spec.port() + PATH))
                    .header("Content-Type", "application/json")
                    .header(ServiceDirectProof.HEADER, proof.sign(route, false, role, message))
                    .timeout(Duration.ofNanos(Math.max(1, remaining.getAsLong())))
                    .POST(HttpRequest.BodyPublishers.ofByteArray(message.body())).build();
            var wire = client.sendAsync(request, ignored -> new BoundedBody());
            final java.util.concurrent.ScheduledFuture<?> timeout;
            try {
                timeout = execution.scheduledExecutor("lease-wire").schedule(
                        () -> wire.cancel(true), Math.max(0, remaining.getAsLong()), TimeUnit.NANOSECONDS);
            } catch (RuntimeException | Error failure) {
                wire.cancel(true);
                throw failure;
            }
            var cancelled = new AtomicBoolean();
            var completion = wire.handle((reply, failure) -> {
                timeout.cancel(false);
                if (failure != null && cancelled.get()) throw new CancellationException("directory wait cancelled");
                ServiceDirectProof.requireRemaining(remaining, message.deadline());
                if (failure != null) throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
                if (reply.statusCode() == 408) throw ZeroException.of(RpcErrorCode.REQUEST_TIMEOUT);
                if (reply.statusCode() >= 500) throw ZeroException.of(RpcErrorCode.TRANSPORT_UNAVAILABLE);
                if (reply.statusCode() != 200) {
                    throw ZeroException.of(RpcErrorCode.INVALID_REQUEST, "directory rejected HTTP " + reply.statusCode(), null);
                }
                return reply;
            }).thenCompose(reply -> proof.verifiedResult(route, role, message, reply.body(),
                    reply.headers().firstValue(ServiceDirectProof.HEADER).orElse(null), remaining));
            return new Exchange(completion, () -> {
                cancelled.set(true);
                wire.cancel(true);
            });
        }

        @Override public void close() { closing.close(); }
    }

    private static final class BoundedBody implements HttpResponse.BodySubscriber<byte[]> {
        private final ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        private final CompletableFuture<byte[]> body = new CompletableFuture<>();
        private Flow.Subscription subscription;

        @Override public CompletionStage<byte[]> getBody() { return body; }
        @Override public void onSubscribe(final Flow.Subscription next) { subscription = next; next.request(1); }
        @Override public void onNext(final List<ByteBuffer> buffers) {
            for (var buffer : buffers) {
                if (buffer.remaining() > BODY_BYTES - bytes.size()) {
                    subscription.cancel();
                    body.completeExceptionally(ZeroException.of(RpcErrorCode.INVALID_REQUEST));
                    return;
                }
                byte[] chunk = new byte[buffer.remaining()];
                buffer.get(chunk);
                bytes.writeBytes(chunk);
            }
            subscription.request(1);
        }
        @Override public void onError(final Throwable failure) { body.completeExceptionally(failure); }
        @Override public void onComplete() { body.complete(bytes.toByteArray()); }
    }
}
''';
