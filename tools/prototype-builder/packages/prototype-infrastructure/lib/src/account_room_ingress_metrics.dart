import 'package:prototype_application/prototype_application.dart';

/// 只为已确认的账号/房间组合安装指标；锚点漂移则停止生成。
String accountRoomIngressEndpoint(String source) {
  String replace(String input, String anchor, String output) {
    if (anchor.allMatches(input).length != 1) {
      throw ProjectGenerationException('游戏指标接入锚点不唯一：' + anchor);
    }
    return input.replaceFirst(anchor, output);
  }

  source = replace(source, 'import io.netty.bootstrap.ServerBootstrap;',
      'import group.zn.zero.prototype.monitor.GameIngressMetrics;\nimport io.netty.bootstrap.ServerBootstrap;');
  source = replace(
      source, '  private Channel listener;', '''  private Channel listener;
  /** 只写入当前入口的计数；游戏组合根同时把它传给监控。 */
  private final GameIngressMetrics metrics;

  /** 默认入口不发布指标；用于登录进程，线程安全。 */
  public ServerEndpoint() { this(GameIngressMetrics.disabled()); }

  /** 显式连接游戏指标；不启动资源。 @param metrics 进程内固定计数，不可为空。 */
  public ServerEndpoint(GameIngressMetrics metrics) {
    this.metrics = java.util.Objects.requireNonNull(metrics, "metrics");
  }''');
  source = replace(
      source,
      '            channel.closeFuture().addListener(ignored -> connections.release());',
      '''            metrics.connectionOpened();
            channel.closeFuture().addListener(ignored -> {
              metrics.connectionClosed();
              connections.release();
            });''');
  source =
      replace(source, 'new Frames(handler)', 'new Frames(handler, metrics)');
  source = replace(
      source,
      '    private Frames(BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler) { this.handler = handler; }',
      '''    /** 当前游戏进程的固定计数。 */
    private final GameIngressMetrics metrics;
    private Frames(BiFunction<JsonNode, Channel, CompletionStage<ObjectNode>> handler, GameIngressMetrics metrics) {
      this.handler = handler;
      this.metrics = metrics;
    }''');
  source = replace(
      source,
      'catch (Exception error) { send(context, Protocol.error("INVALID_COMMAND", "invalid JSON")); return; }',
      'catch (Exception error) { metrics.invalid(); send(context, Protocol.error("INVALID_COMMAND", "invalid JSON")); return; }');
  source = replace(
      source,
      '        send(context, Protocol.error("INVALID_COMMAND", "protocolVersion=1 and requestId required")); return;',
      '        metrics.invalid();\n        send(context, Protocol.error("INVALID_COMMAND", "protocolVersion=1 and requestId required")); return;');
  source = replace(source, '      if (!busy.compareAndSet(false, true)) {',
      '      if (!busy.compareAndSet(false, true)) {\n        metrics.busy();');
  source = replace(source, '''      CompletionStage<ObjectNode> stage;
      try { stage = handler.apply(request, context.channel()); }
      catch (RuntimeException error) { stage = CompletableFuture.failedFuture(error); }
      stage.whenComplete((response, error) -> {
        ObjectNode result = error == null ? response : AuthResponses.failure(error);
        result.put("requestId", requestId);
        busy.set(false);
        send(context, result);
      });''', '''      metrics.requestStarted();
      AtomicBoolean completed = new AtomicBoolean();
      try {
        CompletionStage<ObjectNode> stage = java.util.Objects.requireNonNull(
            handler.apply(request, context.channel()), "handler stage");
        stage.whenComplete((response, error) -> complete(context, requestId, completed, response, error));
      } catch (RuntimeException error) {
        complete(context, requestId, completed, null, error);
      }''');
  source = replace(
      source,
      '    private void send(ChannelHandlerContext context, ObjectNode value) {',
      '''    private void complete(ChannelHandlerContext context, String requestId, AtomicBoolean completed,
        ObjectNode response, Throwable error) {
      if (!completed.compareAndSet(false, true)) return;
      ObjectNode result = error != null ? AuthResponses.failure(error)
          : response == null ? AuthResponses.failure(new IllegalStateException("null handler response")) : response;
      result.put("requestId", requestId);
      metrics.requestFinished(result.path("ok").asBoolean(false));
      busy.set(false);
      send(context, result);
    }

    private void send(ChannelHandlerContext context, ObjectNode value) {''');
  return source.replaceFirst(
      'import java.util.concurrent.CompletableFuture;\n', '');
}

/// 六条固定序列；短临界区内更新和复制，不读业务状态、不保留样本历史。
const accountRoomIngressMetricsTemplate =
    r'''package group.zn.zero.prototype.monitor;

import group.zn.zero.monitor.MetricDefinition;
import group.zn.zero.monitor.MetricSample;
import group.zn.zero.monitor.MetricType;
import java.time.Instant;
import java.util.List;
import java.util.Map;

/** 游戏入口的有界计数；所有更新与快照线程安全，不创建线程、不执行 IO。 @author zn */
public final class GameIngressMetrics {
  /** 三个固定 family，只有 outcome 标签且仅四个常量值。 */
  public static final List<MetricDefinition> DEFINITIONS = List.of(
      new MetricDefinition("zero_game_connections", "Admitted game TCP connections", "count", List.of()),
      new MetricDefinition("zero_game_requests_in_flight", "Accepted requests awaiting handler completion", "count", List.of()),
      new MetricDefinition("zero_game_requests_total", "Decoded game request outcomes", "count", List.of("outcome"), MetricType.COUNTER));
  /** 登录入口使用禁用实例，无额外采样或导出。 */
  private final boolean enabled;
  /** 已获准连接数；关闭 future 只减少一次。 */
  private long connections;
  /** 已准入但未完成的请求；断连不代替业务完成。 */
  private long inFlight;
  /** 成功响应数。 */
  private long success;
  /** 错误响应或处理异常数。 */
  private long error;
  /** 每连接单在途拒绝数。 */
  private long busy;
  /** JSON 或信封非法数。 */
  private long invalid;

  /** 创建游戏计数；初始为零，不启动资源。 */
  public GameIngressMetrics() { this(true); }
  private GameIngressMetrics(boolean enabled) { this.enabled = enabled; }

  /** 返回不计数的独立入口实例；线程安全，无共享可变状态。 @return 非空禁用实例。 */
  public static GameIngressMetrics disabled() { return new GameIngressMetrics(false); }

  /** 返回固定有序定义；不可变、线程安全，禁用实例返回空列表。 @return 定义列表。 */
  public List<MetricDefinition> definitions() { return enabled ? DEFINITIONS : List.of(); }

  /** 获得连接许可后调用一次；线程安全、只修改内存。 */
  public synchronized void connectionOpened() { if (enabled) connections++; }
  /** 连接关闭 future 调用一次；线程安全、只修改内存。 */
  public synchronized void connectionClosed() { if (enabled) connections--; }
  /** 信封及单在途准入通过后调用一次；线程安全、只修改内存。 */
  public synchronized void requestStarted() { if (enabled) inFlight++; }
  /** 完成一次已准入请求；线程安全、只修改内存。 @param ok 响应 ok=true 表示成功。 */
  public synchronized void requestFinished(boolean ok) {
    if (!enabled) return;
    inFlight--;
    if (ok) success++; else error++;
  }
  /** 增加单在途拒绝一次；线程安全、只修改内存。 */
  public synchronized void busy() { if (enabled) busy++; }
  /** 增加 JSON/信封拒绝一次；线程安全、只修改内存。 */
  public synchronized void invalid() { if (enabled) invalid++; }

  /** 只读当前计数，不执行 IO；线程安全且六个值来自同一临界区。
   * @return 不可变、有序、非空的六条样本；不含动态身份标签；禁用实例返回空列表。 */
  public synchronized List<MetricSample> snapshot() {
    if (!enabled) return List.of();
    Instant now = Instant.now();
    return List.of(new MetricSample("zero_game_connections", connections, Map.of(), now),
        new MetricSample("zero_game_requests_in_flight", inFlight, Map.of(), now),
        outcome("success", success, now), outcome("error", error, now),
        outcome("busy", busy, now), outcome("invalid", invalid, now));
  }

  private static MetricSample outcome(String outcome, long count, Instant time) {
    return new MetricSample("zero_game_requests_total", count, Map.of("outcome", outcome), time);
  }
}
''';
