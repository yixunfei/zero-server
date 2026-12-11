/// 房间与guest复用同一网络资源owner；只替换身份组件创建，不复制生命周期。
String roomServerJava({required bool identity}) => _template
    .replaceAll('@SESSION_LOCAL@',
        identity ? '    var sessions = new SessionService();\n' : '')
    .replaceAll(
        '@ROOM_SERVICE@',
        identity
            ? 'new RoomService(executor, sessions, roomAdmission)'
            : 'new RoomService(executor, roomAdmission)')
    .replaceAll('@SESSION_ROLLBACK@',
        identity ? '      else cleanup.run(sessions::close);\n' : '')
    .replaceAll(
        '@OWNER_NAME@', identity ? 'identity-room-owner' : 'room-owner');

const _template = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import io.netty.bootstrap.ServerBootstrap;
import io.netty.channel.Channel;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.ChannelOption;
import io.netty.channel.EventLoopGroup;
import io.netty.channel.SimpleChannelInboundHandler;
import io.netty.channel.group.ChannelGroup;
import io.netty.channel.group.DefaultChannelGroup;
import io.netty.channel.nio.NioEventLoopGroup;
import io.netty.channel.socket.SocketChannel;
import io.netty.channel.socket.nio.NioServerSocketChannel;
import io.netty.handler.codec.http.HttpObjectAggregator;
import io.netty.handler.codec.http.HttpServerCodec;
import io.netty.handler.codec.http.websocketx.TextWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketServerProtocolHandler;
import java.net.InetSocketAddress;
import java.util.Objects;
import java.util.function.Predicate;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

/** 本机房间入口，构造/start/close由非IO、非owner生命周期线程串行调用。 @author zn */
public final class PrototypeServer implements AutoCloseable {
  /** 唯一接入、工作IO及有界串行owner，均由本实例释放。 */
  private final EventLoopGroup boss;
  private final EventLoopGroup workers;
  private final ThreadPoolExecutor ownerExecutor;
  private final RoomService rooms;
  /** 使用本实例IO executor；不借全局后台线程，关闭后新增连接也立即关闭。 */
  private final ChannelGroup clients;
  private final AtomicBoolean accepting = new AtomicBoolean();
  private Channel channel;
  private int boundPort = -1;
  private boolean started;
  private boolean closed;

  /** 默认允许合法房间创建，保留原协议与资源预算。 */
  public PrototypeServer() { this(roomId -> true); }

  /** 注入纯创建准入规则；不转移资源所有权。
   * 规则在原串行owner内、输入和身份验证后执行；必须快速返回，不阻塞或执行IO。
   * false或RuntimeException均明确拒绝且不创建房间；幂等重放不再次执行规则。
   * @param roomAdmission 非null规则，输入为已校验的非空roomId
   * @throws NullPointerException 规则为null，在任何身份/IO/owner资源前拒绝
   */
  public PrototypeServer(Predicate<String> roomAdmission) {
    Objects.requireNonNull(roomAdmission, "roomAdmission");
@SESSION_LOCAL@    EventLoopGroup createdBoss = null, createdWorkers = null;
    ThreadPoolExecutor executor = null;
    RoomService createdRooms = null;
    try {
      createdBoss = new NioEventLoopGroup(1);
      createdWorkers = new NioEventLoopGroup();
      executor = new ThreadPoolExecutor(1, 1, 0L, TimeUnit.MILLISECONDS,
          new ArrayBlockingQueue<>(1024), runnable -> new Thread(runnable, "@OWNER_NAME@"),
          new ThreadPoolExecutor.AbortPolicy());
      createdRooms = @ROOM_SERVICE@;
      boss = createdBoss; workers = createdWorkers; ownerExecutor = executor; rooms = createdRooms;
      clients = new DefaultChannelGroup("prototype-clients", workers.next(), true);
    } catch (RuntimeException | Error failure) {
      var cleanup = new Shutdown(failure);
      final ThreadPoolExecutor failedOwner = executor;
      final RoomService failedRooms = createdRooms;
      final EventLoopGroup failedWorkers = createdWorkers, failedBoss = createdBoss;
      if (failedOwner != null) cleanup.run(() -> failedOwner.shutdownNow());
      if (failedRooms != null) cleanup.run(failedRooms::close);
@SESSION_ROLLBACK@      cleanup.run(() -> stopGroup(failedWorkers));
      cleanup.run(() -> stopGroup(failedBoss));
      cleanup.finish(false);
      throw failure;
    }
  }

  /** 启动一次；port=0分配临时端口，成功绑定后才开放业务；失败实例关闭且不可重启。
   * @param port 0..65535的本机端口
   * @throws InterruptedException 启动等待被中断；资源回滚并恢复中断标志
   */
  public synchronized void start(int port) throws InterruptedException {
    if (started || closed) throw new IllegalStateException("server already started or closed");
    started = true;
    try {
      if (port < 0 || port > 65535) throw new IllegalArgumentException("invalid port");
      var bootstrap = new ServerBootstrap();
      bootstrap.group(boss, workers).channel(NioServerSocketChannel.class)
          .childOption(ChannelOption.TCP_NODELAY, true)
          .childHandler(new ChannelInitializer<SocketChannel>() {
            @Override protected void initChannel(SocketChannel socket) {
              clients.add(socket);
              socket.pipeline().addLast(new HttpServerCodec());
              socket.pipeline().addLast(new HttpObjectAggregator(65536));
              socket.pipeline().addLast(new WebSocketServerProtocolHandler("/ws", null, true));
              socket.pipeline().addLast(new JsonFrameHandler(rooms, accepting));
            }
          });
      var binding = bootstrap.bind("127.0.0.1", port);
      channel = binding.channel();
      if (!binding.await(5, TimeUnit.SECONDS)) throw new IllegalStateException("bind timed out");
      if (!binding.isSuccess()) throw new IllegalStateException("bind failed", binding.cause());
      boundPort = ((InetSocketAddress) channel.localAddress()).getPort();
      accepting.set(true);
    } catch (InterruptedException | RuntimeException | Error failure) {
      if (failure instanceof InterruptedException) Thread.currentThread().interrupt();
      try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
      throw failure;
    }
  }

  /** @return 实际绑定端口，未成功启动为-1；关闭后保留最后端口供释放核查。 */
  public synchronized int port() { return boundPort; }

  /** 先封准入/监听，排空原owner，再关闭状态/连接/IO；幂等、失败聚合、保留中断。
   * 每阶段有界；超时/取消不证明命令未执行，不保证不合作用户任务的进程硬退出。
   */
  @Override public synchronized void close() {
    if (closed) return;
    closed = true;
    accepting.set(false);
    var cleanup = new Shutdown(null);
    cleanup.run(rooms::stopAdmission);
    cleanup.run(() -> { if (channel != null) awaitClosed(channel.close()); });
    cleanup.run(() -> {
      ownerExecutor.shutdown();
      boolean drained = false;
      try { drained = ownerExecutor.awaitTermination(5, TimeUnit.SECONDS); }
      finally { if (!drained) ownerExecutor.shutdownNow(); }
      if (!drained) throw new IllegalStateException("owner drain exceeded budget; result unknown");
    });
    cleanup.run(() -> {
      if (!ownerExecutor.awaitTermination(5, TimeUnit.SECONDS)) throw new IllegalStateException("owner did not terminate");
    });
    // 身份/房间状态只能在已接收owner工作结束后清理；超时保留状态并报告失败。
    if (ownerExecutor.isTerminated()) cleanup.run(rooms::close);
    cleanup.run(() -> awaitClosed(clients.close()));
    cleanup.run(() -> stopGroup(workers));
    cleanup.run(() -> stopGroup(boss));
    cleanup.finish(true);
  }

  private static void stopGroup(EventLoopGroup group) {
    if (group != null) awaitClosed(group.shutdownGracefully(0, 5, TimeUnit.SECONDS));
  }
  private static void awaitClosed(io.netty.util.concurrent.Future<?> completion) {
    if (!completion.awaitUninterruptibly(5, TimeUnit.SECONDS) || !completion.isSuccess()) {
      throw new IllegalStateException("resource close failed or timed out", completion.cause());
    }
  }

  /** stdin回车/EOF或JVM hook关闭；只在成功绑定后报告实际端口，不打印异常原文。 */
  public static void main(String[] args) {
    int result = execute(args);
    if (result != 0) System.exit(result);
  }
  static int execute(String[] args) {
    try {
      if (args.length > 1) throw new IllegalArgumentException("port only");
      int port = args.length == 0 ? 18080 : Integer.parseInt(args[0]);
      if (port < 0 || port > 65535) throw new IllegalArgumentException("invalid port");
      try (var server = new PrototypeServer()) {
        var hook = new Thread(() -> {
          try { server.close(); }
          catch (RuntimeException | Error failure) { System.err.println("PROTOTYPE_SERVER_ERROR ZERO-PROTOTYPE-CLOSE-FAILED"); }
        }, "prototype-server-shutdown");
        Runtime.getRuntime().addShutdownHook(hook);
        try {
          server.start(port);
          System.out.println("READY port=" + server.port()); System.out.flush();
          System.in.read();
        } finally {
          try { Runtime.getRuntime().removeShutdownHook(hook); }
          catch (IllegalStateException stopping) { server.close(); }
        }
      }
      System.out.println("PROTOTYPE_SERVER_CLOSED");
      return 0;
    } catch (Exception failure) {
      if (failure instanceof InterruptedException) Thread.currentThread().interrupt();
      System.err.println("PROTOTYPE_SERVER_ERROR ZERO-PROTOTYPE-START-OR-RUN-FAILED");
      return 1;
    }
  }

  @FunctionalInterface private interface CloseAction { void run() throws Exception; }
  /** 继续清理全部资源；错误只作为因果链返回，不写秘密或吞掉中断。 */
  private static final class Shutdown {
    private Throwable failure;
    private boolean interrupted = Thread.interrupted();
    Shutdown(Throwable initial) {
      failure = initial;
      if (interrupted) add(new InterruptedException("lifecycle interrupted"));
    }
    void run(CloseAction action) {
      try { action.run(); }
      catch (Exception | Error error) {
        if (error instanceof InterruptedException) interrupted = true;
        add(error);
      }
    }
    private void add(Throwable error) {
      if (failure == null) failure = error;
      else if (failure != error) failure.addSuppressed(error);
    }
    void finish(boolean propagate) {
      if (interrupted) Thread.currentThread().interrupt();
      if (propagate && failure instanceof Error fatal) throw fatal;
      if (propagate && failure != null) throw new IllegalStateException("ZERO-PROTOTYPE-CLOSE-FAILED", failure);
    }
  }

  private static final class JsonFrameHandler extends SimpleChannelInboundHandler<TextWebSocketFrame> {
    private final RoomService rooms;
    private final AtomicBoolean accepting;
    private final ObjectMapper mapper = new ObjectMapper();
    private JsonFrameHandler(RoomService rooms, AtomicBoolean accepting) { this.rooms = rooms; this.accepting = accepting; }
    @Override protected void channelRead0(ChannelHandlerContext context, TextWebSocketFrame frame) {
      if (!accepting.get()) { context.close(); return; }
      final JsonNode command;
      try { command = mapper.readTree(frame.text()); }
      catch (Exception error) {
        context.writeAndFlush(new TextWebSocketFrame(Protocol.error("INVALID_JSON", "invalid JSON").toString()));
        return;
      }
      rooms.dispatch(command, context.channel()).whenComplete((response, error) -> {
        if (error != null) context.writeAndFlush(new TextWebSocketFrame(Protocol.error("INTERNAL_ERROR", "request failed").toString()));
        else context.writeAndFlush(new TextWebSocketFrame(response.toString())).addListener(write -> {
          if (write.isSuccess()) rooms.publishCommitted(command, response);
        });
      });
    }
    @Override public void channelInactive(ChannelHandlerContext context) throws Exception {
      rooms.disconnected(context.channel()); super.channelInactive(context);
    }
  }
}
''';

/// 两个内存房间profile复用同一普通用户文件开发说明。
const roomAdmissionReadme = r'''## 普通业务规则接入

默认 `new PrototypeServer()` 保持原有房间协议。创建准入可由普通用户 Service 提供，无需管理线程池、网络或身份客户端。在新的 `src/main/java/example/RoomAdmissionService.java` 中编写：

```java
package example;
public final class RoomAdmissionService {
  public boolean allows(String roomId) { return roomId.startsWith("game-"); }
}
```

在新的 `src/main/java/example/Main.java` 中接入同一个资源 owner：

```java
package example;
import group.zn.zero.prototype.PrototypeServer;
public final class Main {
  public static void main(String[] args) throws Exception {
    var service = new RoomAdmissionService();
    try (var server = new PrototypeServer(service::allows)) {
      server.start(18080);
      System.out.println("READY port=" + server.port());
      System.in.read();
    }
  }
}
```

构建后以 `-Dexec.mainClass=example.Main exec:java` 运行，用户 JUnit 测试可放在新的 `src/test/java/example/` 文件中。用户 Main 负责以 try-with-resources 正常关闭该实例；直接调用 `start(0)` 可取得实际临时端口。不要从 IO 或 room owner 线程调用生命周期方法。

规则只处理创建准入：输入是已验证的非空 roomId，在原有单一串行 room owner 内执行，guest 身份验证和幂等检查先于规则。规则必须是快速、无 IO、无阻塞、无外部资源的纯函数；任意用户函数不支持硬中断。返回 false 或抛出 RuntimeException 均返回 `ROOM_ADMISSION_REJECTED`，不泄漏异常原文，不创建房间，不重试；该明确拒绝按原 commandId 缓存，重放不重复调用。null 规则在取得身份、IO 或 owner 资源前拒绝。双玩家容量、身份、状态机、队列/幂等预算及关闭规则保持原约束。调用方超时仍是未知结果，应按原 commandStatus 查询。

以上新用户 Service/Main/JUnit 不在受管文件清单内，同一蓝图再生成会保留它们。生成的 `Room.java`、`RoomService.java`、`PrototypeServer.java` 及 guest `SessionService.java` 仍为受管文件；可以在独立工程中修改并验证，但再生成会明确拒绝受管漂移，不能以此代替普通用户扩展入口。

''';
