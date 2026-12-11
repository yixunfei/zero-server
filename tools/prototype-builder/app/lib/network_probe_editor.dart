import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

/// 明确的诊断生成入口；选择不清空用户原有需求。
class NetworkProbeEditor extends StatefulWidget {
  /// 当前设计，用于恢复显式选择。
  final BlueprintDocument blueprint;

  /// 用户确认选择后的回调；不清空其他需求。
  final ValueChanged<List<String>> onApply;

  /// 显式创建TCP/WS业务与监控组合；不会转换混合设计。
  final ValueChanged<List<String>>? onMonitor;

  /// 显式创建有界内存文档组合，不转换其他设计。
  final ValueChanged<List<String>>? onMemoryData;

  /// 显式创建PostgreSQL文档组合，凭据仅在运行环境提供。
  final ValueChanged<List<String>>? onPostgresqlData;

  /// 显式Mongo文档组合；连接和身份只由运行环境提供。
  final ValueChanged<List<String>>? onMongoData;

  /// 显式持久文档业务与监控组合。
  final ValueChanged<List<String>>? onPostgresqlMonitor;

  /// 显式业务网络到认证只读RPC查询。
  final ValueChanged<List<String>>? onRpcQuery;
  const NetworkProbeEditor({
    super.key,
    required this.blueprint,
    required this.onApply,
    this.onMonitor,
    this.onMemoryData,
    this.onRpcQuery,
    this.onPostgresqlData,
    this.onMongoData,
    this.onPostgresqlMonitor,
  });

  @override
  State<NetworkProbeEditor> createState() => _NetworkProbeEditorState();
}

class _NetworkProbeEditorState extends State<NetworkProbeEditor> {
  /// 尚未应用的 TCP 选择。
  bool tcp = true;

  /// 尚未应用的 WebSocket 选择。
  bool websocket = true;

  /// UDP 必须显式选择，不因新版本默认打开。
  bool udp = false;

  /// KCP 需要外部 TLS/服务身份材料，默认关闭。
  bool kcp = false;

  @override
  void initState() {
    super.initState();
    _readSelection();
  }

  @override
  void didUpdateWidget(covariant NetworkProbeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blueprint != widget.blueprint) _readSelection();
  }

  void _readSelection() {
    if (!usesNetworkProbe(widget.blueprint) &&
        !usesNetworkMonitor(widget.blueprint) &&
        !usesNetworkMemoryData(widget.blueprint) &&
        !usesNetworkRpcQuery(widget.blueprint) &&
        !usesNetworkPostgresqlData(widget.blueprint) &&
        !usesNetworkMongoData(widget.blueprint) &&
        !usesNetworkPostgresqlMonitor(widget.blueprint)) {
      return;
    }
    final selected = usesNetworkRpcQuery(widget.blueprint)
        ? NetworkRpcQueryPlan.resolve(widget.blueprint).transports
        : usesNetworkPostgresqlMonitor(widget.blueprint)
        ? NetworkPostgresqlMonitorPlan.resolve(widget.blueprint).transports
        : usesNetworkMongoData(widget.blueprint)
        ? NetworkMongoDataPlan.resolve(widget.blueprint).transports
        : usesNetworkPostgresqlData(widget.blueprint)
        ? NetworkPostgresqlDataPlan.resolve(widget.blueprint).transports
        : usesNetworkMemoryData(widget.blueprint)
        ? NetworkMemoryDataPlan.resolve(widget.blueprint).transports
        : usesNetworkMonitor(widget.blueprint)
        ? NetworkMonitorPlan.resolve(widget.blueprint).transports
        : NetworkProbePlan.resolve(widget.blueprint).transports;
    tcp = selected.contains('tcp');
    websocket = selected.contains('websocket');
    udp = selected.contains('udp');
    kcp = selected.contains('kcp');
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('本机网络诊断', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        const Text('生成 ping/echo 服务和 Java 测试客户端。仅本机运行，不访问玩家或数据域；请在独立空白工程中使用。'),
        if (udp) const Text('UDP 每报文最多 1200 字节；只发送一次，可能丢失、重复或乱序，3 秒超时不代表未执行。'),
        if (kcp)
          const Text(
            'KCP 需要外部 TLS 证书、信任及服务 token 文件；票据仅经认证控制面下发，3 秒总期限，不自动重连或回退。',
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('TCP'),
              selected: tcp,
              onSelected: (value) => setState(() => tcp = value),
            ),
            FilterChip(
              label: const Text('WebSocket'),
              selected: websocket,
              onSelected: (value) => setState(() => websocket = value),
            ),
            FilterChip(
              label: const Text('UDP'),
              selected: udp,
              onSelected: (value) => setState(() => udp = value),
            ),
            FilterChip(
              label: const Text('KCP'),
              selected: kcp,
              onSelected: (value) => setState(() => kcp = value),
            ),
            OutlinedButton(
              onPressed: tcp || websocket || udp || kcp
                  ? () => widget.onApply([
                      if (tcp) 'tcp',
                      if (websocket) 'websocket',
                      if (udp) 'udp',
                      if (kcp) 'kcp',
                    ])
                  : null,
              child: Text(
                usesNetworkProbe(widget.blueprint) ? '更新诊断需求' : '添加诊断需求',
              ),
            ),
          ],
        ),
        if (widget.onPostgresqlMonitor != null) ...[
          const Text('持久文档业务与认证JVM监控同进程运行；监控ready只表示JVM采样新鲜，不代表数据库可用。'),
          OutlinedButton(
            onPressed: (tcp || websocket) && !udp && !kcp
                ? () => widget.onPostgresqlMonitor!([
                    if (tcp) 'tcp',
                    if (websocket) 'websocket',
                  ])
                : null,
            child: const Text('添加PostgreSQL业务与JVM监控组合'),
          ),
        ],
        if (widget.onMongoData != null) ...[
          const Text(
            'MongoDB文档组合复用TCP/WebSocket选择；运行时提供数据库配置，唯一client与受管IO，持久CAS与最后一次操作回放。',
          ),
          OutlinedButton(
            onPressed: (tcp || websocket) && !udp && !kcp
                ? () => widget.onMongoData!([
                    if (tcp) 'tcp',
                    if (websocket) 'websocket',
                  ])
                : null,
            child: const Text('添加TCP/WebSocket业务与MongoDB文档组合'),
          ),
        ],
        if (widget.onPostgresqlData != null) ...[
          const Text(
            'PostgreSQL文档组合复用TCP/WebSocket选择；运行时提供数据库配置，单池受管IO，持久CAS与最后一次操作回放。',
          ),
          OutlinedButton(
            onPressed: (tcp || websocket) && !udp && !kcp
                ? () => widget.onPostgresqlData!([
                    if (tcp) 'tcp',
                    if (websocket) 'websocket',
                  ])
                : null,
            child: const Text('添加TCP/WebSocket业务与PostgreSQL文档组合'),
          ),
        ],
        if (widget.onRpcQuery != null) ...[
          const Text('网络入口借用部署caller身份，异步调用认证Kafka只读查询；凭据只从运行环境读取。'),
          OutlinedButton(
            onPressed: (tcp || websocket) && !udp && !kcp
                ? () => widget.onRpcQuery!([
                    if (tcp) 'tcp',
                    if (websocket) 'websocket',
                  ])
                : null,
            child: const Text('添加TCP/WebSocket业务与认证RPC查询组合'),
          ),
        ],
        if (widget.onMemoryData != null) ...[
          const Text('业务文档组合复用上方TCP/WebSocket选择；单域有界内存，重启丢失，CAS与最后一次操作回放。'),
          OutlinedButton(
            onPressed: (tcp || websocket) && !udp && !kcp
                ? () => widget.onMemoryData!([
                    if (tcp) 'tcp',
                    if (websocket) 'websocket',
                  ])
                : null,
            child: const Text('添加TCP/WebSocket业务与内存文档组合'),
          ),
        ],
        if (widget.onMonitor != null) ...[
          const Text(
            '业务接入与JVM监控组合支持上方TCP/WebSocket选择；监控需外部凭据，ready仅表示JVM样本新鲜。',
          ),
          OutlinedButton(
            onPressed: (tcp || websocket) && !udp && !kcp
                ? () => widget.onMonitor!([
                    if (tcp) 'tcp',
                    if (websocket) 'websocket',
                  ])
                : null,
            child: const Text('添加TCP/WebSocket业务与JVM监控组合'),
          ),
        ],
        if (!tcp && !websocket && !udp && !kcp) const Text('至少选择一种传输。'),
      ],
    ),
  );
}
