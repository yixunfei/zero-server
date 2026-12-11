import 'catalog.dart';
import 'catalog_candidate_kinds.dart';
import 'catalog_option_presentations.dart';
import 'catalog_configuration_fields.dart';
import 'catalog_document_policies.dart';
import 'catalog_document_rows.dart';
import 'catalog_policies.dart';
import 'catalog_sources.dart';
import 'catalog_vertical_capabilities.dart';
import 'catalog_scenarios.dart';
import 'package:prototype_domain/prototype_domain.dart';

CatalogSnapshot builtInCatalog() {
  const categories = <CatalogCategory>[
    CatalogCategory(
      id: 'topic.01',
      number: '01',
      title: '登录流程',
      optionIds: [
        'AUTH.SOURCE',
        'AUTH.ACCOUNT',
        'AUTH.STEP',
        'AUTH.SERVER',
        'AUTH.SESSION',
        'AUTH.GATEWAY',
        'AUTH.BALANCE',
        'AUTH.BALANCE.SCOPE',
        'AUTH.REPEAT',
        'AUTH.REPEAT.LIMIT',
        'AUTH.TICKET',
        'AUTH.ADMISSION',
        'AUTH.ADMISSION.CONTROL',
      ],
    ),
    CatalogCategory(
      id: 'topic.02',
      number: '02',
      title: '区服类型',
      optionIds: [
        'REALM.MODEL',
        'REALM.REGION',
        'REALM.REGION.ISOLATION',
        'REALM.CHANNEL',
        'REALM.CHANNEL.PARTITION',
        'REALM.MATCH',
        'REALM.MATCH.INSTANCE',
        'REALM.CATALOG',
        'REALM.STATE',
        'REALM.STATE.REPLICATION',
        'REALM.ROUTE',
        'REALM.LIFECYCLE',
        'REALM.MERGE',
        'REALM.CROSS',
      ],
    ),
    CatalogCategory(
      id: 'topic.03',
      number: '03',
      title: '服务器职责',
      optionIds: [
        'ROLE.CORE',
        'ROLE.TOPOLOGY',
        'ROLE.OWNER',
        'ROLE.SCALE',
        'ROLE.SCALE.DIMENSION',
        'ROLE.COORDINATION',
        'ROLE.DEPLOYMENT',
        'ROLE.CAPABILITY',
        'ROLE.PLACEMENT',
        'COMPONENT.CATALOG',
      ],
    ),
    CatalogCategory(
      id: 'topic.04',
      number: '04',
      title: '服务器间通信',
      optionIds: [
        'COMM.CALL',
        'COMM.EVENT',
        'COMM.SCHEMA',
        'COMM.SEMANTIC',
        'COMM.DISCOVERY',
        'COMM.GOVERNANCE',
        'COMM.SECURITY',
        'COMM.MESSAGE.SEMANTIC',
        'COMM.MESSAGE.DELIVERY',
        'COMM.MESSAGE.GOVERNANCE',
      ],
    ),
    CatalogCategory(
      id: 'topic.05',
      number: '05',
      title: '网络实现',
      optionIds: [
        'NET.TRANSPORT',
        'NET.FRAMEWORK',
        'NET.IO',
        'NET.ROLE',
        'NET.SECURITY',
        'NET.CODEC',
      ],
    ),
    CatalogCategory(
      id: 'topic.06',
      number: '06',
      title: '连接管理',
      optionIds: [
        'CONN.SHAPE',
        'CONN.LIFECYCLE',
        'CONN.BINDING',
        'CONN.HEARTBEAT',
        'CONN.RECONNECT',
        'CONN.FLOW',
        'CONN.FLOW.OVERFLOW',
        'CONN.STICKY',
        'CONN.ABNORMAL',
      ],
    ),
    CatalogCategory(
      id: 'topic.07',
      number: '07',
      title: '协议',
      optionIds: [
        'PROTO.SERIALIZATION',
        'PROTO.MESSAGE',
        'PROTO.SYNC',
        'PROTO.VERSION',
        'PROTO.GEN',
        'PROTO.GEN.TARGET',
        'PROTO.ERROR',
      ],
    ),
    CatalogCategory(
      id: 'topic.08',
      number: '08',
      title: '热更',
      optionIds: [
        'HOT.SCOPE',
        'HOT.METHOD',
        'HOT.APPLY',
        'HOT.DISTRIBUTE',
        'HOT.FAIL',
        'HOT.AUDIT',
      ],
    ),
    CatalogCategory(
      id: 'topic.09',
      number: '09',
      title: '游戏业务配置',
      optionIds: [
        'CFG.SOURCE',
        'CFG.CSV',
        'CFG.CSV.PARSER',
        'CFG.MAPPING',
        'CFG.LOAD',
        'CFG.DISCOVERY',
        'CFG.PUBLISH',
        'CFG.CACHE',
      ],
    ),
    CatalogCategory(
      id: 'topic.10',
      number: '10',
      title: '缓存/数据库/持久化',
      optionIds: [
        'DATA.DOMAIN',
        'DATA.STORE',
        'DATA.ACCESS',
        'DATA.DISTRIBUTION',
        'DATA.CACHE',
        'DATA.WRITE',
        'DATA.CONSISTENCY',
        'DATA.FAILURE',
        'DATA.RECOVERY',
        'DATA.BACKUP',
      ],
    ),
    CatalogCategory(
      id: 'topic.11',
      number: '11',
      title: '定时任务',
      optionIds: [
        'SCHED.CLOCK',
        'SCHED.LOCAL',
        'SCHED.PERSIST',
        'SCHED.DISTRIBUTED',
        'SCHED.PRODUCT',
        'SCHED.OVERLAP',
        'SCHED.RETRY',
      ],
    ),
    CatalogCategory(
      id: 'topic.12',
      number: '12',
      title: '线程模型与线程池',
      optionIds: [
        'EXEC.MODEL',
        'EXEC.DOMAIN',
        'EXEC.BOUND',
        'EXEC.POOL',
        'EXEC.CALLBACK',
        'EXEC.CANCEL',
        'EXEC.BUDGET',
      ],
    ),
    CatalogCategory(
      id: 'topic.13',
      number: '13',
      title: '常见业务支撑',
      optionIds: [
        'BIZ.IDENTITY',
        'BIZ.PROTECTION',
        'BIZ.PROTECTION.RISK',
        'BIZ.RECONNECT',
        'BIZ.PLAYER',
        'BIZ.MATCH',
        'BIZ.ECONOMY',
        'BIZ.SOCIAL',
        'BIZ.GAMEPLAY',
      ],
    ),
    CatalogCategory(
      id: 'topic.14',
      number: '14',
      title: '异常体系',
      optionIds: [
        'ERR.REPRESENTATION',
        'ERR.CLASS',
        'ERR.BOUNDARY',
        'ERR.ACTION',
        'ERR.EXPOSURE',
        'ERR.CODE',
      ],
    ),
    CatalogCategory(
      id: 'topic.15',
      number: '15',
      title: '日志与业务埋点',
      optionIds: [
        'LOG.FACADE',
        'LOG.BACKEND',
        'LOG.EVENT',
        'LOG.SINK',
        'LOG.DURABILITY',
        'LOG.CONTEXT',
        'LOG.RETENTION',
        'LOG.RETENTION.ACTION',
      ],
    ),
    CatalogCategory(
      id: 'topic.16',
      number: '16',
      title: '系统监控',
      optionIds: [
        'OBS.METRIC',
        'OBS.METRIC.SCOPE',
        'OBS.TRACE',
        'OBS.TRACE.EXPORT',
        'OBS.HEALTH',
        'OBS.HEALTH.OPERATIONAL',
        'OBS.ALERT',
        'OBS.ALERT.BEHAVIOR',
        'OBS.DIAG',
        'OBS.SLO',
        'OBS.INCIDENT',
      ],
    ),
    CatalogCategory(
      id: 'topic.17',
      number: '17',
      title: '对外第三方接口',
      optionIds: [
        'EXT.GM',
        'EXT.GM.CONTROL',
        'ADMIN.ACCOUNT.CAPABILITY',
        'EXT.BI',
        'EXT.PAY',
        'EXT.PLATFORM',
        'EXT.WEBHOOK',
        'EXT.WEBHOOK.DELIVERY',
        'EXT.SECRET',
        'EXT.IDEMPOTENCY',
        'DIST.CHANNEL',
        'DIST.CHANNEL.VISIBILITY',
        'DIST.CHANNEL.ACCOUNT',
      ],
    ),
    CatalogCategory(
      id: 'topic.18',
      number: '18',
      title: '默认参数',
      optionIds: [
        'DEF.PROJECT',
        'DEF.ENDPOINT',
        'DEF.AUTH',
        'DEF.FLOW',
        'DEF.RPC',
        'DEF.EXEC',
        'DEF.DATA',
        'DEF.SCHED',
        'DEF.OBS',
        'DEF.SECURITY',
      ],
    ),
    CatalogCategory(
      id: 'topic.19',
      number: '19',
      title: '项目构建结构',
      optionIds: [
        'BUILD.SYSTEM',
        'BUILD.REPRODUCIBILITY',
        'BUILD.WEB',
        'BUILD.CONTAINER',
        'BUILD.MODULE',
        'BUILD.DEPENDENCY',
        'BUILD.PROCESS',
        'BUILD.QUALITY',
        'BUILD.OWNERSHIP',
        'BUILD.CICD',
      ],
    ),
    CatalogCategory(
      id: 'topic.20',
      number: '20',
      title: '测试、模拟与开发支持',
      optionIds: [
        'TEST.CLIENT',
        'TEST.LEVEL',
        'TEST.CONTRACT',
        'TEST.DEPENDENCY',
        'TEST.FAULT',
        'TEST.PERF',
        'TEST.PERF.METRIC',
        'TEST.DETERMINISM',
        'TEST.DELIVERY',
        'TEST.CONSOLE',
      ],
    ),
    CatalogCategory(
      id: 'topic.21',
      number: '21',
      title: '补充候选',
      optionIds: [
        'TOOL.PROJECT',
        'RESOURCE.SOURCE',
        'RESOURCE.CATALOG',
        'IDENTIFIER.SUBJECT',
        'IDENTIFIER.MODE',
        'IDENTIFIER.DETERMINISM',
        'SECRET.MODE',
        'SECRET.GOVERNANCE',
        'DEPLOY.MODE',
        'DEPLOY.STRATEGY',
        'RECOVERY.MODE',
        'GEN.LIFECYCLE',
        'GAME.RULES',
      ],
    ),
    CatalogCategory(
      id: 'topic.22',
      number: '22',
      title: '未命名扩展槽',
      optionIds: const [],
      extensionSlot: true,
    ),
  ];
  final options = <CatalogOption>[];
  for (final category in categories.where(
    (category) => !category.extensionSlot,
  )) {
    for (final id in category.optionIds) {
      final presentation = catalogOptionPresentation(id);
      options.add(
        CatalogOption(
          id: id,
          categoryId: category.id,
          title: presentation.title,
          description: presentation.purpose,
          relation: _relationFor(id),
          candidateKind: catalogCandidateKindFor(id),
          scope: _scopeFor(id),
          candidates: _candidateLabels(id),
          relationSpecification: documentedCatalogRows[id]?.relation ?? '',
          candidateSpecification: documentedCatalogRows[id]?.candidates,
          scenarioSpecification: documentedCatalogRows[id]?.scenarios,
          source: documentedCatalogRows[id] == null
              ? 'builtin'
              : 'docs/prototype/options/catalog-complete.zh-CN.md',
          configPaths: documentedCatalogRows[id]?.configPaths.isNotEmpty == true
              ? documentedCatalogRows[id]!.configPaths
              : ['${id.toLowerCase()}.settings'],
          policyIds: documentedPoliciesByCategory[category.number] != null
              ? documentedPoliciesByCategory[category.number]!
              : ['${id.split('.').first}-P01'],
          scenarioTags: const ['offline', 'room', 'realtime', 'mmo'],
        ),
      );
    }
  }
  return CatalogSnapshot(
    version: '2026.10.23.1',
    categories: categories,
    options: options,
    policyIds: {
      ..._policyIds(),
      ...documentedPoliciesByCategory.values.expand((ids) => ids),
    }.toList()
      ..sort(),
    configurationPaths:
        builtInConfigurationFields.map((field) => field.path).toSet().toList()
          ..sort(),
    policies: builtInPolicies,
    configurationFields: builtInConfigurationFields,
    sources: builtInCatalogSources,
    verticalCapabilities: builtInVerticalCapabilities,
    scenarios: builtInScenarios,
    recipeIds: List<String>.generate(
      22,
      (index) => 'RECIPE-${(index + 1).toString().padLeft(2, '0')}',
    ),
    recipes: [
      CatalogRecipe(
          id: "RECIPE-01",
          scenario: "单人联网、离线成长、跨设备存档",
          architecture: "认证+无状态HTTPS API；请求池/虚拟线程+事务；同进程或按需函数",
          failureFocus: "可信时间、离线收益封顶、存档冲突、幂等领取；配置、支付可独立增加"),
      CatalogRecipe(
          id: "RECIPE-02",
          scenario: "异步回合、邮件棋、异步对战",
          architecture: "HTTP命令+可选推送；无常驻房间线程；持久回合状态+任务",
          failureFocus: "数小时/天的deadline、重复提交、断线长时间恢复、对局存档"),
      CatalogRecipe(
          id: "RECIPE-03",
          scenario: "实时回合卡牌、棋牌、战棋",
          architecture: "大厅/匹配/房间；TCP/WS；房间串行lane/Actor；回合定时",
          failureFocus: "席位保留、超时托管、结算幂等、重连快照；公平性/审计按规则要求"),
      CatalogRecipe(
          id: "RECIPE-04",
          scenario: "休闲派对、小队合作、小型竞技",
          architecture: "WS/TCP/KCP可选；服务端房间权威；固定Tick或事件驱动",
          failureFocus: "可合并状态、慢客户端隔离、断线重进；玩家主机模式另选RECIPE-08"),
      CatalogRecipe(
          id: "RECIPE-05",
          scenario: "MOBA、动作竞技、竞速",
          architecture: "认证/匹配控制面+专用对局实例；UDP/KCP；服务端Tick",
          failureFocus: "输入验证、状态快照/预测校正、区域延迟、结果耐久；客户端预测为配套任务"),
      CatalogRecipe(
          id: "RECIPE-06",
          scenario: "FPS、大逃杀、高人数实时对局",
          architecture: "专用权威模拟服务；UDP/QUIC评估、兴趣过滤；按局分配和容量上限",
          failureFocus: "历史状态/延迟补偿、信息泄露边界、反作弊接口、观战；不默认提高人数即水平扩单局"),
      CatalogRecipe(
          id: "RECIPE-07",
          scenario: "确定性RTS/锁步、格斗回滚",
          architecture: "服务端转发/验证或权威裁决；输入帧+回放；锁步或rollback分支",
          failureFocus: "固定种子/时钟、跨端确定性、迟到输入、回滚窗口；转发端不等于完整权威模拟"),
      CatalogRecipe(
          id: "RECIPE-08",
          scenario: "玩家主机、P2P合作、局域网房间",
          architecture: "服务端信令/凭据/匹配，可选STUN/TURN/relay和结果验证；客户端托管模拟",
          failureFocus: "主机可信度、迁移、中继费用、作弊容忍；LAN无账号与互联网认证分别配置"),
      CatalogRecipe(
          id: "RECIPE-09",
          scenario: "dedicated server社区、私服、邀请制世界",
          architecture: "服务目录+独立主机进程、社区管理、私有接入；可选中央账号",
          failureFocus: "主机认证、版本分池、存档导入导出、封禁/白名单；社区状态不默认可信写官方经济"),
      CatalogRecipe(
          id: "RECIPE-10",
          scenario: "MMO/RPG、常驻世界+副本",
          architecture: "网关、玩家、场景、社交、匹配；owner路由、RPC/事件、AOI、实体串行",
          failureFocus: "热点、场景迁移、重连、检查点；大区/分线/副本可同时存在"),
      CatalogRecipe(
          id: "RECIPE-11",
          scenario: "无缝开放世界、空间分区",
          architecture: "区域/网格owner、边界订阅、跨区传送/交接；控制与实体同步分层",
          failureFocus: "单实体写入归属、边界可见性、迁移冻结、负载偏斜；需专门空间模拟契约"),
      CatalogRecipe(
          id: "RECIPE-12",
          scenario: "SLG、城建、行军、持续赛季世界",
          architecture: "玩家/世界分片/联盟；长时持久任务、异步推送、领域事务/补偿",
          failureFocus: "离线推进、行军重算、跨实体战斗、合服/赛季迁移；时间与日历策略显式"),
      CatalogRecipe(
          id: "RECIPE-13",
          scenario: "社交大厅+多个玩法共享资产",
          architecture: "统一账号/社交/经济；多玩法独立房间池；每链路自选协议",
          failureFocus: "共享资产写入归属、跨玩法结果幂等、功能版本；不能各玩法直接双写余额"),
      CatalogRecipe(
          id: "RECIPE-14",
          scenario: "沙盒、生存、UGC持续世界",
          architecture: "常驻或玩家托管世界、实体分区、脚本/内容配置、快照+变更记录",
          failureFocus: "世界保存体积、UGC权限/配额、脚本隔离、备份/恢复；完整编辑器不属自动交付"),
      CatalogRecipe(
          id: "RECIPE-15",
          scenario: "全球运营、多地区/平台/渠道",
          architecture: "区域接入、区域对局池、公共身份映射、指定数据主区域",
          failureFocus: "延迟、数据驻留、跨区一致性、配额/支付渠道、区域故障；不默认全球多主强一致"),
      CatalogRecipe(
          id: "RECIPE-16",
          scenario: "浏览器/H5/小游戏平台",
          architecture:
              "HTTPS/WS；平台凭据/OIDC/guest；BFF Cookie或Token；WebTransport/WebRTC条件选",
          failureFocus: "浏览器Origin、平台SDK限制、弱网/后台恢复；不能直接原生TCP/KCP"),
      CatalogRecipe(
          id: "RECIPE-17",
          scenario: "移动弱网、间歇联网",
          architecture: "连接恢复或短请求；幂等命令、消息序列、有界补发、离线队列输入",
          failureFocus: "手机休眠、NAT变化、重复提交、恢复过期；客户端离线结果是否可信逐类验证"),
      CatalogRecipe(
          id: "RECIPE-18",
          scenario: "赛事、锦标赛、直播观战",
          architecture: "赛事调度、专用对局、裁判接口、延迟观战、回放分发",
          failureFocus: "权限、结果封存、重赛/取消规则、审计、隐藏信息与观战延迟"),
      CatalogRecipe(
          id: "RECIPE-19",
          scenario: "服务端模拟、机器人训练、玩法验证",
          architecture: "单进程或多worker模拟；无玩家外网端点；假时钟/固定随机/批场景",
          failureFocus: "可复现、不变量、快照比较、吞吐；未认证本地模拟不复用于公开入口"),
      CatalogRecipe(
          id: "RECIPE-20",
          scenario: "GM、BI、对账、离线批处理",
          architecture: "独立管理面、只读副本/事件流、持久工作流、审批和审计",
          failureFocus: "权限、批量部分失败、断点续跑、补偿；不是玩家认证/网络栈的直接复制"),
      CatalogRecipe(
          id: "RECIPE-21",
          scenario: "极低流量、按需唤醒、serverless后端",
          architecture: "无状态API/函数、托管身份/数据、消息worker；实时房间使用外部常驻实例",
          failureFocus: "冷启动、时限、连接维持、定时限制、成本上限；需确认Java输出运行平台"),
      CatalogRecipe(
          id: "RECIPE-22",
          scenario: "与现成引擎headless服务器协作",
          architecture: "Java控制面/账号/经济，外部引擎负责物理和对局权威；RPC/消息桥",
          failureFocus: "输出工程声明外部二进制/协议/许可；工具不能宣称自动生成引擎模拟代码"),
    ],
  );
}

SelectionRelation _relationFor(String id) {
  final documented = documentedCatalogRows[id]?.relation;
  if (documented != null) {
    final token = documented.split('/').first.replaceAll('`', '').trim();
    return switch (token) {
      'S' => SelectionRelation.single,
      'M' => SelectionRelation.multi,
      'R(S)' => SelectionRelation.repeatSingle,
      'R(M)' => SelectionRelation.repeatMulti,
      'G' => SelectionRelation.graph,
      'V' => SelectionRelation.value,
      'D' => SelectionRelation.derived,
      _ => _fallbackRelationFor(id),
    };
  }
  return _fallbackRelationFor(id);
}

SelectionRelation _fallbackRelationFor(String id) {
  if (id.contains('TOPOLOGY') ||
      id.contains('STEP') ||
      id.contains('ROUTE') ||
      id.contains('LIFECYCLE') ||
      id.contains('SYNC') ||
      id.contains('VERSION') ||
      id.contains('LOAD') ||
      id.contains('PUBLISH') ||
      id.contains('WRITE') ||
      id.contains('FAILURE') ||
      id.contains('RECOVERY') ||
      id.contains('LOCAL') ||
      id.contains('RETRY') ||
      id.contains('ACTION') ||
      id.contains('DURABILITY') ||
      id.contains('HEALTH') ||
      id.contains('DELIVERY') ||
      id.contains('CODEC') ||
      id.contains('RULES') ||
      id.contains('LIFECYCLE')) return SelectionRelation.graph;
  if (id.contains('ACCOUNT') ||
      id.contains('ERROR') ||
      id.contains('BUDGET') ||
      id.contains('PROJECT') ||
      id.contains('MODE') ||
      id.contains('CLASS') ||
      id.contains('EXPOSURE') ||
      id.contains('RETENTION') ||
      id.contains('SLO') ||
      id.contains('IDENTIFIER') ||
      id.contains('SECRET')) return SelectionRelation.value;
  if (id.contains('CORE') ||
      id.contains('SERVER') ||
      id.contains('SESSION') ||
      id.contains('STORE') ||
      id.contains('TRANSPORT') ||
      id.contains('FRAMEWORK') ||
      id.contains('IO') ||
      id.contains('SERIALIZATION') ||
      id.contains('BACKEND') ||
      id.contains('CONTAINER') ||
      id.contains('SYSTEM')) return SelectionRelation.repeatSingle;
  if (id.contains('DOMAIN') ||
      id.contains('EVENT') ||
      id.contains('SECURITY') ||
      id.contains('ROLE') ||
      id.contains('SINK') ||
      id.contains('METRIC') ||
      id.contains('TRACE') ||
      id.contains('FAULT') ||
      id.contains('QUALITY')) return SelectionRelation.repeatMulti;
  return SelectionRelation.multi;
}

ScopeKind _scopeFor(String id) {
  final documented = documentedCatalogRows[id]?.relation;
  if (documented != null && documented.contains('/')) {
    final scope = documented.split('/').last.replaceAll('`', '').trim();
    return switch (scope) {
      'P' => ScopeKind.project,
      'RL' => ScopeKind.realm,
      'RO' => ScopeKind.role,
      'DU' => ScopeKind.deployment,
      'EP' => ScopeKind.endpoint,
      'LK' => ScopeKind.link,
      'DA' => ScopeKind.dataDomain,
      'TK' => ScopeKind.task,
      'ENV' => ScopeKind.environment,
      'PL' => ScopeKind.placement,
      'MSG' => ScopeKind.message,
      'CP' => ScopeKind.component,
      _ => _fallbackScopeFor(id),
    };
  }
  return _fallbackScopeFor(id);
}

ScopeKind _fallbackScopeFor(String id) {
  if (id.startsWith('AUTH.') ||
      id.startsWith('REALM.') ||
      id.startsWith('ROLE.')) return ScopeKind.project;
  if (id.startsWith('PROTO.')) return ScopeKind.link;
  if (id.startsWith('NET.') || id.startsWith('CONN.')) {
    return ScopeKind.endpoint;
  }
  if (id.startsWith('COMM.')) return ScopeKind.link;
  if (id.startsWith('DATA.') || id.startsWith('CFG.'))
    return ScopeKind.dataDomain;
  if (id.startsWith('EXEC.') || id.startsWith('SCHED.'))
    return ScopeKind.executionDomain;
  if (id.startsWith('COMPONENT.')) return ScopeKind.component;
  if (id.startsWith('EXT.')) return ScopeKind.link;
  if (id.startsWith('DEF.') ||
      id.startsWith('DEPLOY.') ||
      id.startsWith('SECRET.')) return ScopeKind.environment;
  return ScopeKind.project;
}

List<String> _candidateLabels(String id) {
  final specification = documentedCatalogRows[id]?.candidates;
  if (specification != null && specification.isNotEmpty) {
    // `；` starts an applicability note, not another choice. Rows that need
    // multiple choices separate them with `、`; notes live in `scenarios`.
    return specification
        .split(RegExp(r'、'))
        .map((candidate) => candidate.trim())
        .where((candidate) => candidate.isNotEmpty)
        .toSet()
        .toList(growable: false);
  }
  final prefix = id.split('.').first;
  const common = ['inMemory', 'local', 'declared', 'custom', 'deferred'];
  if (prefix == 'PROTO')
    return ['json', 'protobuf', 'customBinary', 'messagePack', 'deferred'];
  if (prefix == 'DATA')
    return [
      'memory',
      'sqlite',
      'postgresql',
      'mongodb',
      'redis',
      'objectStore',
      'deferred',
    ];
  if (prefix == 'NET')
    return ['tcp', 'udp', 'websocket', 'http', 'kcp', 'quic', 'deferred'];
  if (prefix == 'EXEC')
    return [
      'single',
      'lane',
      'actor',
      'shared',
      'virtual',
      'compute',
      'deferred',
    ];
  if (prefix == 'COMM')
    return ['local', 'http', 'grpc', 'kafka', 'rabbitmq', 'custom', 'deferred'];
  return common;
}

List<String> _policyIds() => const [
      'AUTH-P01',
      'AUTH-P02',
      'AUTH-P03',
      'AUTH-P04',
      'AUTH-P05',
      'AUTH-P06',
      'AUTH-P07',
      'AUTH-P08',
      'AUTH-P09',
      'AUTH-P10',
      'RULE-01',
      'RULE-02',
      'RULE-03',
      'RULE-04',
      'RULE-05',
      'RULE-06',
      'RULE-07',
      'RULE-08',
      'RULE-09',
      'RULE-10',
      'RULE-11',
      'RULE-12',
      'RULE-13',
      'RULE-14',
      'RULE-15',
      'RULE-16',
      'RULE-17',
      'RULE-18',
    ];
