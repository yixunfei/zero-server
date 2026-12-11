import 'package:prototype_application/prototype_application.dart';

import 'account_server_templates.dart';
import 'account_process_lifecycle.dart';

/// 模板适配只能匹配一个锚点，避免基线漂移时静默生成不完整代码。
String _replace(String source, String anchor, String replacement) {
  if (anchor.allMatches(source).length != 1) {
    throw ProjectGenerationException('组合生命周期模板锚点不唯一：' + anchor);
  }
  return source.replaceFirst(anchor, replacement);
}

/// 仅对两个组合修正登录进程的部分启动回收及关闭聚合。
String accountRoomLoginLifecycleTemplate() {
  var source = _replace(
      accountLoginTemplate,
      '  private AccountService accounts;',
      '''  private AccountService accounts;
  /** 组合根生命周期标记；start/close 在同一实例锁下串行。 */
  private boolean started;
  /** 永久关闭标记，失败启动后也不能复用此实例。 */
  private boolean closed;''');
  source = _replace(source, '  public void start(int port) throws Exception {',
      '''  public synchronized void start(int port) throws Exception {
    if (started || closed) throw new IllegalStateException("login lifecycle is not new");
    started = true;
    try {''');
  source = _replace(source, '    endpoint.start(port, this::dispatch);',
      '''    endpoint.start(port, this::dispatch);
    } catch (Exception | Error failure) {
      try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }
      throw failure;
    }''');
  source = _replace(source, '''  @Override public void close() {
    endpoint.close();
    RuntimeResources.close(authentication);
    RuntimeResources.close(database);
    if (repositories != null) repositories.close();
    if (tokens != null) tokens.close();
  }''', '''  @Override public synchronized void close() {
    if (closed) return;
    closed = true;
    ShutdownActions.run(endpoint::close,
        () -> RuntimeResources.close(authentication),
        () -> RuntimeResources.close(database),
        () -> { if (repositories != null) repositories.close(); },
        () -> { if (tokens != null) tokens.close(); });
  }''');
  source = _replace(
      source,
      '  /** 启动登录进程；',
      '  /** 实际绑定端口；关闭后保留最后值用于释放核查。 */\n'
          '  public int port() { return endpoint.port(); }\n\n  /** 启动登录进程；');
  return withAccountProcessMain(source, login: true);
}

/// 接入层逐一回收 listener/workers/boss，前一资源失败不跳过其余资源。
String accountRoomEndpointLifecycleTemplate() {
  var source = _replace(accountEndpointTemplate, '  private Channel listener;',
      "  private Channel listener;\n  /** 最后成功绑定的实际端口。 */\n  private int boundPort = -1;\n  /** 永久关闭标记；与启动共享实例锁。 */\n  private boolean closed;");
  source = _replace(
      source,
      '  public void start(int port, BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler) throws Exception {',
      '  public synchronized void start(int port, BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler) throws Exception {\n'
          '    if (closed || listener != null) throw new IllegalStateException("endpoint lifecycle is not new");');
  source = _replace(source, '  @Override public void close() {',
      '  @Override public synchronized void close() {\n    if (closed) return;\n    closed = true;');
  source = _replace(
      source,
      '''    if (listener != null) listener.close().syncUninterruptibly();
    workers.shutdownGracefully(0, 3, java.util.concurrent.TimeUnit.SECONDS).syncUninterruptibly();
    boss.shutdownGracefully(0, 3, java.util.concurrent.TimeUnit.SECONDS).syncUninterruptibly();''',
      '''    ShutdownActions.run(
        () -> { if (listener != null) listener.close().syncUninterruptibly(); },
        () -> workers.shutdownGracefully(0, 3, java.util.concurrent.TimeUnit.SECONDS).syncUninterruptibly(),
        () -> boss.shutdownGracefully(0, 3, java.util.concurrent.TimeUnit.SECONDS).syncUninterruptibly());''');
  source = _replace(
      source,
      '        }).bind("127.0.0.1", port).sync().channel();',
      '        }).bind("127.0.0.1", port).sync().channel();\n'
          '    boundPort = ((java.net.InetSocketAddress) listener.localAddress()).getPort();');
  return _replace(
      source,
      '  /** 每条连接最多一个在途请求，',
      '  /** 实际绑定端口；尚未启动为-1，关闭后保留最后值。 */\n'
          '  public synchronized int port() { return boundPort; }\n\n'
          '  /** 每条连接最多一个在途请求，');
}

/// 既有账号/钱包游戏根复用同一幂等/启动回滚边界，不复制协议或provider接线。
String accountLegacyGameLifecycleTemplate({bool wallet = false}) {
  var source = _replace(
      accountGameTemplate,
      '  private RoomService rooms;',
      '  private RoomService rooms;\n'
          '  private boolean started;\n  private boolean closed;');
  source = _replace(
      source,
      '  public void start(int port) throws Exception {',
      '  public synchronized void start(int port) throws Exception {\n'
          '    if (started || closed) throw new IllegalStateException("game lifecycle is not new");\n'
          '    started = true;\n    try {');
  source = _replace(
      source,
      '    endpoint.start(port, rooms::dispatch);',
      '    endpoint.start(port, rooms::dispatch);\n'
          '    } catch (Exception | Error failure) {\n'
          '      try { close(); } catch (RuntimeException | Error cleanup) { failure.addSuppressed(cleanup); }\n'
          '      throw failure;\n    }');
  source = _replace(source, '''  @Override public void close() {
    endpoint.close();
    RuntimeResources.close(authentication);
    if (rooms != null) rooms.close();
    RuntimeResources.close(owner);
    if (tokens != null) tokens.close();
    if (persistence != null) persistence.close();
  }''', '''  @Override public synchronized void close() {
    if (closed) return;
    closed = true;
    ShutdownActions.run(endpoint::close,
        () -> RuntimeResources.close(authentication),
        () -> { if (rooms != null) rooms.close(); },
        () -> RuntimeResources.close(owner),
        () -> { if (tokens != null) tokens.close(); },
        () -> { if (persistence != null) persistence.close(); });
  }

  /** 实际业务端口；关闭后保留最后值。 */
  public int port() { return endpoint.port(); }''');
  source = _replace(source, '  /** 启动逻辑游戏进程；',
      '${accountBorrowedGameServices(wallet: wallet)}  /** 启动逻辑游戏进程；');
  return withAccountProcessMain(source, login: false);
}

/// 生成工程内部关闭步骤执行器；保留首个失败及后续 suppressed，不成为公共 SPI。
const accountRoomShutdownTemplate = r'''package group.zn.zero.prototype;

/** 按组合根声明顺序回收所有资源，不吞掉关闭失败。 @author zn */
final class ShutdownActions {
  private ShutdownActions() { }

  /** 执行全部步骤并重新抛出首个失败；纯局部状态，由组合根串行调用。
   * @param actions 有序关闭动作；不能为空。
   * @throws RuntimeException 第一个运行异常，后续不同异常附于 suppressed。
   * @throws Error 第一个严重错误，仍尝试执行其余回收步骤。 */
  static void run(Runnable... actions) {
    Throwable first = null;
    for (Runnable action : actions) {
      try { action.run(); }
      catch (RuntimeException | Error failure) {
        if (first == null) first = failure;
        else if (first != failure) first.addSuppressed(failure);
      }
    }
    if (first instanceof RuntimeException failure) throw failure;
    if (first instanceof Error failure) throw failure;
  }
}
''';

/// 验收进程真实调用组合根 close，再自然退出；不把 Windows 强杀当成优雅关闭。
const accountRoomProcessProbeTemplate = r'''package group.zn.zero.prototype;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;

/** 独立进程验收入口；只在测试类路径存在，不提供新的服务端命令。 @author zn */
public final class CompositionProcessProbe {
  private CompositionProcessProbe() { }

  /** 启动真实组合根，收到 stdin 的 stop 后关闭并自然退出。
   * @param args LoginServer/PrototypeServer 与业务端口。
   * @throws Exception 启动、输入或关闭失败向验收器传播。 */
  public static void main(String[] args) throws Exception {
    if (args.length != 2) throw new IllegalArgumentException("class and port required");
    int port = Integer.parseInt(args[1]);
    if ("LoginServer".equals(args[0])) {
      try (LoginServer server = new LoginServer()) {
        server.start(port);
        System.out.println("LOGIN_SERVER_READY");
        awaitStop();
      }
    } else if ("PrototypeServer".equals(args[0])) {
      try (PrototypeServer server = new PrototypeServer()) {
        server.start(port, 0);
        System.out.println("GAME_SERVER_READY");
        awaitStop();
      }
    } else { throw new IllegalArgumentException("unsupported process"); }
    System.out.println("COMPOSITION_STOPPED");
  }

  private static void awaitStop() throws Exception {
    BufferedReader input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
    if (!"stop".equals(input.readLine())) throw new IllegalStateException("expected stop");
  }
}
''';
