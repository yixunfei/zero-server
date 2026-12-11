/// 双进程网络入口与统一受管资源；只在生成工程组合根创建线程。
const accountEndpointTemplate = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.node.ObjectNode;
import io.netty.bootstrap.ServerBootstrap;
import io.netty.channel.Channel;
import io.netty.channel.ChannelHandlerContext;
import io.netty.channel.ChannelInitializer;
import io.netty.channel.EventLoopGroup;
import io.netty.channel.SimpleChannelInboundHandler;
import io.netty.channel.nio.NioEventLoopGroup;
import io.netty.channel.socket.SocketChannel;
import io.netty.channel.socket.nio.NioServerSocketChannel;
import io.netty.handler.codec.http.HttpObjectAggregator;
import io.netty.handler.codec.http.HttpServerCodec;
import io.netty.handler.codec.http.websocketx.TextWebSocketFrame;
import io.netty.handler.codec.http.websocketx.WebSocketServerProtocolHandler;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.Semaphore;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.BiFunction;

/** 有界 WebSocket JSON 接入；网络线程只解析消息与提交异步业务。 @author zn */
public final class ServerEndpoint implements AutoCloseable {
  /** JSON codec；启动后只读。 */
  private static final ObjectMapper JSON = new ObjectMapper();
  /** 网络资源仅由组合根关闭。 */
  private final EventLoopGroup boss = new NioEventLoopGroup(1);
  /** 有界 IO event loops。 */
  private final EventLoopGroup workers = new NioEventLoopGroup(2);
  /** 活跃连接预算。 */
  private final Semaphore connections = new Semaphore(1024);
  /** 已绑定监听 channel。 */
  private Channel listener;

  /** 绑定本机入口；启动阶段调用。 @param port 端口。 @param handler 异步业务入口。 */
  public void start(int port, BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler) throws Exception {
    listener = new ServerBootstrap().group(boss, workers).channel(NioServerSocketChannel.class)
        .childHandler(new ChannelInitializer<SocketChannel>() {
          /** 安装有限帧长的管线；Netty 独占调用。 */
          @Override protected void initChannel(SocketChannel channel) {
            if (!connections.tryAcquire()) { channel.close(); return; }
            channel.closeFuture().addListener(ignored -> connections.release());
            channel.pipeline().addLast(new HttpServerCodec(), new HttpObjectAggregator(8192),
                new WebSocketServerProtocolHandler("/ws", null, true, 8192), new Frames(handler));
          }
        }).bind("127.0.0.1", port).sync().channel();
  }

  /** 停止入口及网络线程；组合根独占调用。 */
  @Override public void close() {
    if (listener != null) listener.close().syncUninterruptibly();
    workers.shutdownGracefully(0, 3, java.util.concurrent.TimeUnit.SECONDS).syncUninterruptibly();
    boss.shutdownGracefully(0, 3, java.util.concurrent.TimeUnit.SECONDS).syncUninterruptibly();
  }

  /** 每条连接最多一个在途请求，避免无限排队与连接内乱序。 */
  private static final class Frames extends SimpleChannelInboundHandler<TextWebSocketFrame> {
    /** 本连接请求准入标志。 */
    private final AtomicBoolean busy = new AtomicBoolean();
    /** 异步业务函数。 */
    private final BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler;
    private Frames(BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler) { this.handler = handler; }

    /** 解析和提交；不执行阻塞业务。 */
    @Override protected void channelRead0(ChannelHandlerContext context, TextWebSocketFrame frame) {
      JsonNode request;
      try { request = JSON.readTree(frame.text()); }
      catch (Exception error) { send(context, Protocol.error("INVALID_COMMAND", "invalid JSON")); return; }
      String requestId = Protocol.text(request, "requestId");
      if (request == null || !request.isObject() || requestId == null || requestId.length() > 128
          || requestId.isBlank() || !request.path("protocolVersion").isIntegralNumber()
          || request.path("protocolVersion").asInt() != 1) {
        send(context, Protocol.error("INVALID_COMMAND", "protocolVersion=1 and requestId required")); return;
      }
      if (!busy.compareAndSet(false, true)) {
        ObjectNode rejected = Protocol.error("SERVER_BUSY", "one in-flight request per connection");
        rejected.put("requestId", requestId); send(context, rejected); return;
      }
      CompletionStage<ObjectNode> stage;
      try { stage = handler.apply(request, context.channel()); }
      catch (RuntimeException error) { stage = CompletableFuture.failedFuture(error); }
      stage.whenComplete((response, error) -> {
        ObjectNode result = error == null ? response : AuthResponses.failure(error);
        result.put("requestId", requestId);
        busy.set(false);
        send(context, result);
      });
    }

    private void send(ChannelHandlerContext context, ObjectNode value) {
      context.writeAndFlush(new TextWebSocketFrame(value.toString()));
    }

    /** 网络异常终止连接，不回传堆栈或请求。 */
    @Override public void exceptionCaught(ChannelHandlerContext context, Throwable cause) { context.close(); }
  }
}
''';

const accountRuntimeTemplate = r'''package group.zn.zero.prototype;

import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/** 生成工程受管执行域工厂，业务模块只接收执行器。 @author zn */
public final class RuntimeResources {
  private RuntimeResources() { }
  /** 创建固定并发和排队上限的执行域；组合根拥有。 @param name 线程前缀。 @param count 并发。
   * @return 必须关闭的执行器，拒绝时抛 RejectedExecutionException。 */
  public static ThreadPoolExecutor pool(String name, int count) {
    AtomicInteger sequence = new AtomicInteger();
    return new ThreadPoolExecutor(count, count, 0, TimeUnit.MILLISECONDS, new ArrayBlockingQueue<>(128),
        task -> new Thread(task, name + "-" + sequence.incrementAndGet()), new ThreadPoolExecutor.AbortPolicy());
  }
  /** 有界排空并关闭；组合根调用。 @param pool 受管池。 */
  public static void close(ThreadPoolExecutor pool) {
    pool.shutdown();
    try {
      if (!pool.awaitTermination(15, TimeUnit.SECONDS)) {
        pool.shutdownNow();
        if (!pool.awaitTermination(5, TimeUnit.SECONDS)) {
          throw new IllegalStateException("runtime termination failed; in-flight result unknown");
        }
      }
    } catch (InterruptedException error) {
      pool.shutdownNow();
      Thread.currentThread().interrupt();
      throw new IllegalStateException("runtime drain interrupted; in-flight result unknown", error);
    }
  }

}
''';

const accountResponsesTemplate = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.auth.AuthErrorCode;
import group.zn.zero.core.error.ZeroException;
import java.util.concurrent.CompletionException;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.RejectedExecutionException;

/** 错误出站边界；不泄漏数据库、密码、token 和异常消息。 @author zn */
public final class AuthResponses {
  private AuthResponses() { }
  /** 将内部异常映射到稳定码；纯函数、线程安全。 @param error 异常。 @return JSON 错误。 */
  public static ObjectNode failure(Throwable error) {
    while ((error instanceof CompletionException || error instanceof ExecutionException) && error.getCause() != null) {
      error = error.getCause();
    }
    String code = "AUTH_BACKEND_UNAVAILABLE";
    if (error instanceof ZeroException failure) {
      code = failure.errorCode().code();
    } else if (error instanceof IllegalArgumentException) { code = "INVALID_COMMAND"; }
      else if (error instanceof RejectedExecutionException) { code = "SERVER_BUSY"; }
    return Protocol.error(code, code);
  }
  /** 环境配置强制存在；不回显值。 @param key 环境变量名。 @return 配置。
   * @throws IllegalArgumentException 缺失配置。 */
  public static String environment(String key) {
    String value = System.getenv(key);
    if (value == null || value.isBlank()) throw new IllegalArgumentException("Missing environment: " + key);
    return value;
  }
}
''';

const accountLoginTemplate = r'''package group.zn.zero.prototype;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.node.ObjectNode;
import group.zn.zero.auth.Account;
import group.zn.zero.auth.AccountCodec;
import group.zn.zero.auth.AccountService;
import group.zn.zero.auth.redis.RedisTokenStore;
import group.zn.zero.data.envelope.EnvelopeRepositoryFactory;
import group.zn.zero.data.postgresql.PostgresqlDataAdapter;
import group.zn.zero.data.postgresql.PostgresqlDriverSettings;
import group.zn.zero.data.redis.RedisDriverSettings;
import group.zn.zero.data.repository.RepositoryDefinition;
import io.netty.channel.Channel;
import java.net.InetSocketAddress;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CompletionStage;
import java.util.concurrent.ThreadPoolExecutor;

/** 登录进程组合根；唯一拥有 PostgreSQL 凭据与 token 写口。 @author zn */
public final class LoginServer implements AutoCloseable {
  /** 认证 CPU/Redis IO 执行域。 */
  private final ThreadPoolExecutor authentication = RuntimeResources.pool("login-auth", 4);
  /** 数据库 IO 域，与认证隔离。 */
  private final ThreadPoolExecutor database = RuntimeResources.pool("login-data", 4);
  /** 网络入口。 */
  private final ServerEndpoint endpoint = new ServerEndpoint();
  /** 应用数据库工厂。 */
  private EnvelopeRepositoryFactory repositories;
  /** token 写口。 */
  private RedisTokenStore tokens;
  /** 无网络知识的业务服务。 */
  private AccountService accounts;

  /** 初始化依赖后监听；只在组合根调用。 @param port 本机端口。 */
  public void start(int port) throws Exception {
    repositories = new PostgresqlDataAdapter().repositoryFactory(PostgresqlDriverSettings.fromSystemProperties(), database);
    tokens = new RedisTokenStore(new RedisDriverSettings(AuthResponses.environment("ZERO_LOGIN_REDIS_URI")),
        "@NAMESPACE@", @TTL@L);
    accounts = new AccountService(repositories.create(
        RepositoryDefinition.of("accounts", String.class, Account.class, new AccountCodec(), 1)), tokens, authentication);
    endpoint.start(port, this::dispatch);
  }

  private CompletionStage<ObjectNode> dispatch(JsonNode command, Channel channel) {
    String type = Protocol.text(command, "type");
    String address = ((InetSocketAddress) channel.remoteAddress()).getAddress().getHostAddress();
    if ("account.register".equals(type)) {
      return accounts.register(Protocol.text(command, "username"), Protocol.text(command, "password"), address)
          .thenApply(player -> { ObjectNode result = Protocol.ok(type, null); result.put("playerId", player); return result; });
    }
    if ("account.login".equals(type)) {
      return accounts.login(Protocol.text(command, "username"), Protocol.text(command, "password"), address)
          .thenApply(grant -> {
            ObjectNode result = Protocol.ok(type, null);
            result.put("playerId", grant.identity().playerId());
            result.put("sessionToken", grant.token());
            result.put("expiresAtEpochMillis", grant.identity().expiresAtEpochMillis());
            return result;
          });
    }
    if ("session.revoke".equals(type)) {
      return CompletableFuture.supplyAsync(() -> {
        tokens.limit("ip:" + address, 60, 60000);
        tokens.revoke(Protocol.text(command, "sessionToken"));
        return Protocol.ok(type, null);
      }, authentication);
    }
    return CompletableFuture.completedFuture(Protocol.error("UNKNOWN_TYPE", "login commands only"));
  }

  /** 停止网络、排空 IO 并关闭存储；组合根独占。 */
  @Override public void close() {
    endpoint.close();
    RuntimeResources.close(authentication);
    RuntimeResources.close(database);
    if (repositories != null) repositories.close();
    if (tokens != null) tokens.close();
  }

  /** 启动登录进程；环境传入凭据，参数仅端口。 @param args 可选端口。 */
  public static void main(String[] args) throws Exception {
    LoginServer server = new LoginServer();
    Runtime.getRuntime().addShutdownHook(new Thread(server::close, "login-shutdown"));
    try { server.start(args.length == 0 ? 18081 : Integer.parseInt(args[0])); }
    catch (Exception error) { server.close(); throw error; }
    System.out.println("LOGIN_SERVER_READY");
  }
}
''';

const accountGameTemplate = r'''package group.zn.zero.prototype;

import group.zn.zero.auth.redis.RedisTokenStore;
import group.zn.zero.data.redis.RedisDriverSettings;
import java.util.concurrent.ThreadPoolExecutor;

/** 游戏进程组合根；仅 Redis 只读凭据，无账号仓库。 @author zn */
public final class PrototypeServer implements AutoCloseable {
  /** token IO 执行域，不能使用 room owner。 */
  private final ThreadPoolExecutor authentication = RuntimeResources.pool("game-auth", 4);
  /** 房间串行执行域。 */
  private final ThreadPoolExecutor owner = RuntimeResources.pool("game-owner", 1);
  /** 网络入口。 */
  private final ServerEndpoint endpoint = new ServerEndpoint();
  /** 权威 token 读取器，其凭据必须为 Redis GET-only 用户。 */
  private RedisTokenStore tokens;
  /** MongoDB 游戏主数据组合根。 */
  private MongoGamePersistence persistence;
  /** 房间服务。 */
  private RoomService rooms;

  /** 初始化只读身份口后监听。 @param port 本机端口。 */
  public void start(int port) throws Exception {
    tokens = new RedisTokenStore(new RedisDriverSettings(AuthResponses.environment("ZERO_GAME_REDIS_URI")),
        "@NAMESPACE@", @TTL@L);
    persistence = MongoGamePersistence.open(authentication);
    rooms = new RoomService(owner, authentication, tokens, persistence);
    endpoint.start(port, rooms::dispatch);
  }

  /** 停止入口并排空执行域；组合根独占。 */
  @Override public void close() {
    endpoint.close();
    RuntimeResources.close(authentication);
    if (rooms != null) rooms.close();
    RuntimeResources.close(owner);
    if (tokens != null) tokens.close();
    if (persistence != null) persistence.close();
  }

  /** 启动逻辑游戏进程；不读取 PostgreSQL 配置。 @param args 可选端口。 */
  public static void main(String[] args) throws Exception {
    PrototypeServer server = new PrototypeServer();
    Runtime.getRuntime().addShutdownHook(new Thread(server::close, "game-shutdown"));
    try { server.start(args.length == 0 ? 18080 : Integer.parseInt(args[0])); }
    catch (Exception error) { server.close(); throw error; }
    System.out.println("GAME_SERVER_READY");
  }
}
''';

/// 游戏进程唯一拥有 MongoDB client；Repository IO 仍由 RoomService 注入的执行域承载。
const mongoGamePersistenceTemplate = r'''package group.zn.zero.prototype;

import com.mongodb.client.MongoClient;
import com.mongodb.client.MongoClients;
import group.zn.zero.data.envelope.EnvelopeRepositoryFactory;
import group.zn.zero.data.mongo.MongoDataAdapter;
import group.zn.zero.data.mongo.MongoDriverSettings;
import group.zn.zero.game.persistence.GameRepositories;
import group.zn.zero.game.persistence.PersistentPlayerIds;
import group.zn.zero.game.persistence.PersistentProfiles;
import group.zn.zero.game.persistence.PersistentSettlements;
import group.zn.zero.game.persistence.PersistentRooms;
import group.zn.zero.player.PlayerProfileRepository;
import java.util.Objects;
import java.util.concurrent.Executor;

/** MongoDB 游戏数据组合根；不暴露 client 给业务层。 @author zn */
public final class MongoGamePersistence implements AutoCloseable {
  private final MongoClient client;
  private final EnvelopeRepositoryFactory repositories;
  private final PersistentProfiles profiles;
  private final PersistentSettlements settlements;
  /** 与其他游戏数据共享作用域和受管 IO，不持有独立线程。 */
  private final PersistentRooms rooms;

  private MongoGamePersistence(MongoClient client, EnvelopeRepositoryFactory repositories,
      PersistentProfiles profiles, PersistentSettlements settlements, PersistentRooms rooms) {
    this.client = client; this.repositories = repositories;
    this.profiles = profiles; this.settlements = settlements; this.rooms = rooms;
  }

  /** 从 ZERO_MONGO_URI/ZERO_MONGO_DATABASE 创建游戏数据；同步连接初始化不在房间 owner 执行。 */
  public static MongoGamePersistence open(Executor executor) {
    MongoDriverSettings settings = MongoDriverSettings.fromSystemProperties();
    MongoClient client = MongoClients.create(settings.connectionString());
    EnvelopeRepositoryFactory factory = new MongoDataAdapter().repositoryFactory(
        client, settings.databaseName(), executor);
    try {
    var identities = factory.create(GameRepositories.IDENTITIES);
    var reservations = factory.create(GameRepositories.RESERVATIONS);
    var profiles = factory.create(PlayerProfileRepository.DEFINITION);
    var settlements = factory.create(GameRepositories.SETTLEMENTS);
    var ids = new PersistentPlayerIds(identities, reservations);
    return new MongoGamePersistence(client, factory, new PersistentProfiles(ids, profiles),
        new PersistentSettlements(settlements), new PersistentRooms(factory.create(GameRepositories.ROOMS)));
    } catch (RuntimeException failure) {
      factory.close(); client.close(); throw failure;
    }
  }

  /** 返回档案服务；调用方必须在独立受管 IO 执行域调用。 */
  public PersistentProfiles profiles() { return profiles; }
  /** 返回结算服务；调用方必须在独立受管 IO 执行域调用。 */
  public PersistentSettlements settlements() { return settlements; }
  /** 返回房间检查点服务；线程安全，异步 IO 仍由注入执行器承担。 */
  public PersistentRooms rooms() { return rooms; }
  /** 先关闭 Repository scope，再关闭 Mongo client；组合根独占调用。 */
  @Override public void close() { repositories.close(); client.close(); }
}
''';
