import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'module_editing.dart';
import 'project_generation.dart';
import 'service_assembly_plan.dart';
import 'service_call_editing.dart';
import 'service_design_editing.dart';
import 'service_state_editing.dart';

enum RuntimeStarterGroup {
  common('通用'),
  sessions('对局与会话'),
  worlds('世界与模拟'),
  asynchronous('异步与周边'),
  collaboration('协作与内容'),
  infrastructure('多服务');

  const RuntimeStarterGroup(this.label);
  final String label;
}

/// 场景只选择可运行的框架起点，业务规则由生成项目的扩展入口实现。
enum RuntimeStarter {
  custom(RuntimeStarterGroup.common, '自定义在线服务', '单进程 TCP 接入和业务扩展入口。'),
  browser(RuntimeStarterGroup.common, '网页 / 小游戏服务', 'WebSocket 接入，适合浏览器或轻客户端。',
      transports: ['websocket']),
  local(RuntimeStarterGroup.common, '离线工具 / 本地模拟', '本地运行入口，适合规则验证、回放和批处理。',
      transports: []),
  localCaches(RuntimeStarterGroup.common, '本地双缓存', '本地运行入口和两个可独立调节的内存缓存。',
      transports: []),
  turnBased(RuntimeStarterGroup.sessions, '棋牌 / 卡牌 / 战棋',
      'TCP 与 WebSocket 共用同一进程，便于接入不同客户端。',
      transports: ['tcp', 'websocket']),
  realtime(
      RuntimeStarterGroup.sessions, '竞技 / 射击 / 竞速', '接入与对局职责分开，共用进程并通过本地调用衔接。',
      worker: '对局服务'),
  cooperative(
      RuntimeStarterGroup.sessions, '组队副本 / 合作生存', '接入服务通过本地调用进入副本服务的业务扩展入口。',
      worker: '副本服务'),
  world(RuntimeStarterGroup.worlds, 'MMO / 开放世界 / 沙盒',
      '接入与世界职责分开，世界服务绑定 PostgreSQL 持久状态。',
      worker: '世界服务', persistent: true),
  simulation(
      RuntimeStarterGroup.worlds, '权威模拟 / 创作服务器', '接入与模拟职责分开，进程内调用适合先测量执行和通信成本。',
      worker: '模拟服务'),
  idle(RuntimeStarterGroup.asynchronous, '放置 / SLG / 异步回合',
      '服务端状态绑定 PostgreSQL，供异步命令和状态查询扩展。',
      persistent: true),
  companion(RuntimeStarterGroup.asynchronous, '单机联网辅助 / 云存档',
      'WebSocket 与用户数据接口，内存存储用于起步验证。',
      transports: ['websocket'], userData: true),
  social(RuntimeStarterGroup.asynchronous, '大厅 / 社交 / 排行周边',
      '双入口接入，按需在画板分配聊天、排行或推送模块。',
      transports: ['tcp', 'websocket']),
  workspace(RuntimeStarterGroup.collaboration, '浏览器协作 / 共享会话',
      'WebSocket 接入与协作服务在同一进程，通过本地调用分开处理客户端接入和会话请求。',
      transports: ['websocket'], worker: '协作服务'),
  sharedContent(RuntimeStarterGroup.collaboration, '跨端创作 / 共享内容',
      'TCP 和 WebSocket 共用接入服务，内容服务通过 PostgreSQL 保存持久状态。',
      transports: ['tcp', 'websocket'], worker: '内容服务', persistent: true),
  browserGateway(RuntimeStarterGroup.infrastructure, '网页网关 / 独立查询',
      'WebSocket 网关通过 Kafka 调用独立查询进程，预设只读请求和超时。',
      transports: ['websocket'], worker: '查询服务', kafka: true),
  distributed(RuntimeStarterGroup.infrastructure, '网关与独立业务进程',
      '两个独立进程通过 Kafka 执行有期限的只读 RPC。',
      worker: '业务服务', kafka: true);

  const RuntimeStarter(
    this.group,
    this.label,
    this.description, {
    this.transports = const ['tcp'],
    this.worker,
    this.persistent = false,
    this.userData = false,
    this.kafka = false,
  });

  final RuntimeStarterGroup group;
  final String label;
  final String description;
  final List<String> transports;
  final String? worker;
  final bool persistent;
  final bool userData;
  final bool kafka;

  static const fastCacheId = 'cache-fast';
  static const fastCacheDefaultCapacity = 128;
  static const referenceCacheId = 'cache-reference';

  /// 编辑尚未采用的起点。只调整示例自带的监听和显示名，不改变稳定引用。
  BlueprintDocument customize(BlueprintDocument preview, {
    required String entryName,
    String? workerName,
    required Set<String> listeners,
  }) {
    if (listeners.isEmpty != transports.isEmpty ||
        !const {'tcp', 'websocket'}.containsAll(listeners)) {
      throw const ProjectGenerationException('在线示例至少需要一个 TCP 或 WebSocket 入口。');
    }
    final roles = preview.architecture.roles;
    if (roles.length != (worker == null ? 1 : 2)) {
      throw const ProjectGenerationException('示例结构已变化，请重新选择起点。');
    }
    const editing = ServiceDesignEditing();
    var draft = preview;
    for (final role in roles) {
      final name = (role == roles.first ? entryName : workerName ?? role.name).trim();
      if (name == role.name) continue;
      final design = ServiceDesign.read(role.copyWith(name: name));
      if (design == null) throw const ProjectGenerationException('示例服务的运行位置尚未明确。');
      draft = editing.save(draft, design);
    }
    for (final transport in const ['tcp', 'websocket']) {
      final enabled = listeners.contains(transport);
      final id = 'endpoint.${roles.first.id}.$transport';
      final present = draft.architecture.endpoints.any((e) => e.id == id);
      if (enabled == present) continue;
      draft = editing.configureEndpoint(draft,
          roleId: roles.first.id, transport: transport, enabled: enabled, endpointId: present ? id : null,
          security: ServiceEndpointSecurity.plaintext);
    }
    _validate(draft);
    return draft;
  }

  /// 从当前项目信息创建独立设计，沿用空白画板的编辑与准入规则。
  BlueprintDocument create(BlueprintDocument source) {
    const editing = ServiceDesignEditing();
    final local = transports.isEmpty;
    final boundary = local
        ? RuntimeBoundary.offline()
        : RuntimeBoundary.serverOnly().copyWith(
            deployment: kafka ? ServerDeployment.singleMachine : null,
            onlineCapabilities: [if (userData) OnlineCapability.userData],
          );
    var draft = BlueprintDocument(
      // 参考用户数据仅由 v1 运行配方消费。
      schemaVersion: !userData
          ? ModuleInstanceSpec.schemaVersion
          : '1.2.0',
      project: source.project,
      catalogVersion: source.catalogVersion,
      requirements:
          RequirementGraph(rawDescription: source.requirements.rawDescription),
      extensions: {RuntimeBoundary.extensionKey: boundary.toJson()},
    );
    draft = _addService(
        draft,
        local
            ? '本地模块'
            : worker == null
                ? '业务服务'
                : '接入服务',
        local: local,
        userData: userData);
    final entry = draft.architecture.roles.single.id;
    if (this == localCaches) {
      const modules = ModuleEditing();
      for (final (id, name, capacity) in const [
        (fastCacheId, '快速缓存', fastCacheDefaultCapacity),
        (referenceCacheId, '参考缓存', 2048),
      ]) {
        draft = modules.apply(
            draft, AddCacheModule(id, ownerRef: entry, name: name),
            base: draft);
        draft = modules.apply(
            draft,
            ConfigureModule(id,
                {'${serviceLocalCacheParameterPrefix}maxEntries': capacity}),
            base: draft);
      }
    }
    if (!local) {
      draft = editing.placeInProcess(draft,
          roleId: entry, processId: 'process.main');
      for (final transport in transports) {
        draft = editing.configureEndpoint(draft,
            roleId: entry,
            transport: transport,
            enabled: true,
            security: ServiceEndpointSecurity.plaintext);
      }
    }
    var owner = entry;
    if (worker case final name?) {
      draft = _addService(draft, name);
      owner = draft.architecture.roles.last.id;
      draft = editing.placeInProcess(draft,
          roleId: owner, processId: kafka ? 'process.worker' : 'process.main');
      draft = const ServiceCallEditing().add(draft,
          source: entry,
          target: owner,
          operations: const ['inspect'],
          transport: kafka
              ? ServiceCallTransport.kafka
              : ServiceCallTransport.inProcess,
          semantics: ServiceOperationSemantics.readOnly);
    }
    if (persistent) {
      draft =
          const ServiceStateEditing().add(draft, owner: owner, name: '持久状态');
    }
    _validate(draft);
    return draft;
  }

  static void _validate(BlueprintDocument draft) {
    final plan = ServiceAssemblyPlan.resolve(draft);
    if (!plan.valid) {
      throw ProjectGenerationException(
        plan.diagnostics.firstWhere((issue) => issue.blocking).explanation,
      );
    }
  }

  static BlueprintDocument _addService(BlueprintDocument draft, String name,
      {bool local = false, bool userData = false}) {
    const editing = ServiceDesignEditing();
    final location =
        local ? ServiceRuntimeLocation.local : ServiceRuntimeLocation.server;
    final added = editing.add(draft, location);
    final role = added.architecture.roles.last.copyWith(name: name);
    final named = editing.save(
        added,
        ServiceDesign(
            role: role,
            location: location,
            features: [if (userData) OnlineCapability.userData]));
    return userData ? editing.addDefaultDataDomain(named, role.id) : named;
  }
}
