import 'catalog.dart';

/// 每个目录选项的候选语义。
///
/// 这里要求显式登记，而不是按 ID 猜：新增选项如果没有登记，构建目录时会
/// 直接失败，避免又出现“流程节点”和“实现候选”共用同一套标签。
const catalogCandidateKinds = <String, CatalogCandidateKind>{
  // 01 登录流程
  'AUTH.SOURCE': CatalogCandidateKind.implementation,
  'AUTH.ACCOUNT': CatalogCandidateKind.strategy,
  'AUTH.STEP': CatalogCandidateKind.workflow,
  'AUTH.SERVER': CatalogCandidateKind.implementation,
  'AUTH.SESSION': CatalogCandidateKind.implementation,
  'AUTH.GATEWAY': CatalogCandidateKind.implementation,
  'AUTH.BALANCE': CatalogCandidateKind.strategy,
  'AUTH.BALANCE.SCOPE': CatalogCandidateKind.strategy,
  'AUTH.REPEAT': CatalogCandidateKind.strategy,
  'AUTH.REPEAT.LIMIT': CatalogCandidateKind.strategy,
  'AUTH.TICKET': CatalogCandidateKind.implementation,
  'AUTH.ADMISSION': CatalogCandidateKind.strategy,
  'AUTH.ADMISSION.CONTROL': CatalogCandidateKind.strategy,

  // 02 区服类型
  'REALM.MODEL': CatalogCandidateKind.strategy,
  'REALM.REGION': CatalogCandidateKind.strategy,
  'REALM.REGION.ISOLATION': CatalogCandidateKind.strategy,
  'REALM.CHANNEL': CatalogCandidateKind.strategy,
  'REALM.CHANNEL.PARTITION': CatalogCandidateKind.strategy,
  'REALM.MATCH': CatalogCandidateKind.strategy,
  'REALM.MATCH.INSTANCE': CatalogCandidateKind.strategy,
  'REALM.CATALOG': CatalogCandidateKind.implementation,
  'REALM.STATE': CatalogCandidateKind.strategy,
  'REALM.STATE.REPLICATION': CatalogCandidateKind.strategy,
  'REALM.ROUTE': CatalogCandidateKind.strategy,
  'REALM.LIFECYCLE': CatalogCandidateKind.workflow,
  'REALM.MERGE': CatalogCandidateKind.strategy,
  'REALM.CROSS': CatalogCandidateKind.strategy,

  // 03 服务器职责
  'ROLE.CORE': CatalogCandidateKind.capability,
  'ROLE.TOPOLOGY': CatalogCandidateKind.strategy,
  'ROLE.OWNER': CatalogCandidateKind.strategy,
  'ROLE.SCALE': CatalogCandidateKind.strategy,
  'ROLE.SCALE.DIMENSION': CatalogCandidateKind.strategy,
  'ROLE.COORDINATION': CatalogCandidateKind.strategy,
  'ROLE.DEPLOYMENT': CatalogCandidateKind.strategy,
  'ROLE.CAPABILITY': CatalogCandidateKind.capability,
  'ROLE.PLACEMENT': CatalogCandidateKind.strategy,
  'COMPONENT.CATALOG': CatalogCandidateKind.implementation,

  // 04 服务器间通信
  'COMM.SCHEMA': CatalogCandidateKind.implementation,
  'COMM.CALL': CatalogCandidateKind.implementation,
  'COMM.EVENT': CatalogCandidateKind.implementation,
  'COMM.SEMANTIC': CatalogCandidateKind.strategy,
  'COMM.DISCOVERY': CatalogCandidateKind.implementation,
  'COMM.GOVERNANCE': CatalogCandidateKind.strategy,
  'COMM.SECURITY': CatalogCandidateKind.implementation,
  'COMM.MESSAGE.SEMANTIC': CatalogCandidateKind.strategy,
  'COMM.MESSAGE.DELIVERY': CatalogCandidateKind.strategy,
  'COMM.MESSAGE.GOVERNANCE': CatalogCandidateKind.strategy,

  // 05 网络实现
  'NET.TRANSPORT': CatalogCandidateKind.implementation,
  'NET.FRAMEWORK': CatalogCandidateKind.implementation,
  'NET.IO': CatalogCandidateKind.implementation,
  'NET.ROLE': CatalogCandidateKind.dimension,
  'NET.SECURITY': CatalogCandidateKind.implementation,
  'NET.CODEC': CatalogCandidateKind.implementation,

  // 06 连接管理
  'CONN.SHAPE': CatalogCandidateKind.strategy,
  'CONN.LIFECYCLE': CatalogCandidateKind.workflow,
  'CONN.BINDING': CatalogCandidateKind.strategy,
  'CONN.HEARTBEAT': CatalogCandidateKind.implementation,
  'CONN.RECONNECT': CatalogCandidateKind.strategy,
  'CONN.FLOW': CatalogCandidateKind.strategy,
  'CONN.FLOW.OVERFLOW': CatalogCandidateKind.strategy,
  'CONN.STICKY': CatalogCandidateKind.strategy,
  'CONN.ABNORMAL': CatalogCandidateKind.dimension,

  // 07 协议
  'PROTO.SERIALIZATION': CatalogCandidateKind.implementation,
  'PROTO.MESSAGE': CatalogCandidateKind.strategy,
  'PROTO.SYNC': CatalogCandidateKind.strategy,
  'PROTO.VERSION': CatalogCandidateKind.strategy,
  'PROTO.GEN': CatalogCandidateKind.implementation,
  'PROTO.GEN.TARGET': CatalogCandidateKind.dimension,
  'PROTO.ERROR': CatalogCandidateKind.dimension,

  // 08 热更
  'HOT.SCOPE': CatalogCandidateKind.capability,
  'HOT.METHOD': CatalogCandidateKind.implementation,
  'HOT.APPLY': CatalogCandidateKind.strategy,
  'HOT.DISTRIBUTE': CatalogCandidateKind.strategy,
  'HOT.FAIL': CatalogCandidateKind.strategy,
  'HOT.AUDIT': CatalogCandidateKind.strategy,

  // 09 游戏业务配置
  'CFG.SOURCE': CatalogCandidateKind.implementation,
  'CFG.CSV': CatalogCandidateKind.strategy,
  'CFG.CSV.PARSER': CatalogCandidateKind.strategy,
  'CFG.MAPPING': CatalogCandidateKind.strategy,
  'CFG.LOAD': CatalogCandidateKind.strategy,
  'CFG.DISCOVERY': CatalogCandidateKind.implementation,
  'CFG.PUBLISH': CatalogCandidateKind.strategy,
  'CFG.CACHE': CatalogCandidateKind.implementation,

  // 10 缓存/数据库/持久化
  'DATA.DOMAIN': CatalogCandidateKind.capability,
  'DATA.STORE': CatalogCandidateKind.implementation,
  'DATA.ACCESS': CatalogCandidateKind.implementation,
  'DATA.DISTRIBUTION': CatalogCandidateKind.strategy,
  'DATA.CACHE': CatalogCandidateKind.strategy,
  'DATA.WRITE': CatalogCandidateKind.strategy,
  'DATA.CONSISTENCY': CatalogCandidateKind.strategy,
  'DATA.FAILURE': CatalogCandidateKind.strategy,
  'DATA.RECOVERY': CatalogCandidateKind.strategy,
  'DATA.BACKUP': CatalogCandidateKind.strategy,

  // 11 定时任务
  'SCHED.CLOCK': CatalogCandidateKind.implementation,
  'SCHED.LOCAL': CatalogCandidateKind.implementation,
  'SCHED.PERSIST': CatalogCandidateKind.implementation,
  'SCHED.DISTRIBUTED': CatalogCandidateKind.strategy,
  'SCHED.PRODUCT': CatalogCandidateKind.implementation,
  'SCHED.OVERLAP': CatalogCandidateKind.strategy,
  'SCHED.RETRY': CatalogCandidateKind.strategy,

  // 12 线程模型与线程池
  'EXEC.MODEL': CatalogCandidateKind.implementation,
  'EXEC.DOMAIN': CatalogCandidateKind.capability,
  'EXEC.BOUND': CatalogCandidateKind.strategy,
  'EXEC.POOL': CatalogCandidateKind.implementation,
  'EXEC.CALLBACK': CatalogCandidateKind.strategy,
  'EXEC.CANCEL': CatalogCandidateKind.strategy,
  'EXEC.BUDGET': CatalogCandidateKind.dimension,

  // 13 常见业务支撑
  'BIZ.IDENTITY': CatalogCandidateKind.capability,
  'BIZ.PROTECTION': CatalogCandidateKind.strategy,
  'BIZ.PROTECTION.RISK': CatalogCandidateKind.capability,
  'BIZ.RECONNECT': CatalogCandidateKind.capability,
  'BIZ.PLAYER': CatalogCandidateKind.capability,
  'BIZ.MATCH': CatalogCandidateKind.capability,
  'BIZ.ECONOMY': CatalogCandidateKind.capability,
  'BIZ.SOCIAL': CatalogCandidateKind.capability,
  'BIZ.GAMEPLAY': CatalogCandidateKind.capability,

  // 14 异常体系
  'ERR.REPRESENTATION': CatalogCandidateKind.implementation,
  'ERR.CLASS': CatalogCandidateKind.dimension,
  'ERR.BOUNDARY': CatalogCandidateKind.dimension,
  'ERR.ACTION': CatalogCandidateKind.strategy,
  'ERR.EXPOSURE': CatalogCandidateKind.strategy,
  'ERR.CODE': CatalogCandidateKind.dimension,

  // 15 日志与业务埋点
  'LOG.FACADE': CatalogCandidateKind.implementation,
  'LOG.BACKEND': CatalogCandidateKind.implementation,
  'LOG.EVENT': CatalogCandidateKind.dimension,
  'LOG.SINK': CatalogCandidateKind.implementation,
  'LOG.DURABILITY': CatalogCandidateKind.strategy,
  'LOG.CONTEXT': CatalogCandidateKind.dimension,
  'LOG.RETENTION': CatalogCandidateKind.strategy,
  'LOG.RETENTION.ACTION': CatalogCandidateKind.strategy,

  // 16 系统监控
  'OBS.METRIC': CatalogCandidateKind.implementation,
  'OBS.METRIC.SCOPE': CatalogCandidateKind.dimension,
  'OBS.TRACE': CatalogCandidateKind.implementation,
  'OBS.TRACE.EXPORT': CatalogCandidateKind.strategy,
  'OBS.HEALTH': CatalogCandidateKind.dimension,
  'OBS.HEALTH.OPERATIONAL': CatalogCandidateKind.dimension,
  'OBS.ALERT': CatalogCandidateKind.dimension,
  'OBS.ALERT.BEHAVIOR': CatalogCandidateKind.strategy,
  'OBS.DIAG': CatalogCandidateKind.implementation,
  'OBS.SLO': CatalogCandidateKind.dimension,
  'OBS.INCIDENT': CatalogCandidateKind.capability,

  // 17 对外第三方接口
  'EXT.GM': CatalogCandidateKind.implementation,
  'EXT.GM.CONTROL': CatalogCandidateKind.strategy,
  'ADMIN.ACCOUNT.CAPABILITY': CatalogCandidateKind.capability,
  'EXT.BI': CatalogCandidateKind.implementation,
  'EXT.PAY': CatalogCandidateKind.capability,
  'EXT.PLATFORM': CatalogCandidateKind.capability,
  'EXT.WEBHOOK': CatalogCandidateKind.strategy,
  'EXT.WEBHOOK.DELIVERY': CatalogCandidateKind.strategy,
  'EXT.SECRET': CatalogCandidateKind.implementation,
  'EXT.IDEMPOTENCY': CatalogCandidateKind.strategy,
  'DIST.CHANNEL': CatalogCandidateKind.strategy,
  'DIST.CHANNEL.VISIBILITY': CatalogCandidateKind.strategy,
  'DIST.CHANNEL.ACCOUNT': CatalogCandidateKind.strategy,

  // 18 默认参数
  'DEF.PROJECT': CatalogCandidateKind.value,
  'DEF.ENDPOINT': CatalogCandidateKind.value,
  'DEF.AUTH': CatalogCandidateKind.value,
  'DEF.FLOW': CatalogCandidateKind.value,
  'DEF.RPC': CatalogCandidateKind.value,
  'DEF.EXEC': CatalogCandidateKind.value,
  'DEF.DATA': CatalogCandidateKind.value,
  'DEF.SCHED': CatalogCandidateKind.value,
  'DEF.OBS': CatalogCandidateKind.value,
  'DEF.SECURITY': CatalogCandidateKind.value,

  // 19 项目构建组织
  'BUILD.SYSTEM': CatalogCandidateKind.implementation,
  'BUILD.REPRODUCIBILITY': CatalogCandidateKind.strategy,
  'BUILD.WEB': CatalogCandidateKind.implementation,
  'BUILD.CONTAINER': CatalogCandidateKind.implementation,
  'BUILD.MODULE': CatalogCandidateKind.strategy,
  'BUILD.DEPENDENCY': CatalogCandidateKind.strategy,
  'BUILD.PROCESS': CatalogCandidateKind.strategy,
  'BUILD.QUALITY': CatalogCandidateKind.implementation,
  'BUILD.OWNERSHIP': CatalogCandidateKind.strategy,
  'BUILD.CICD': CatalogCandidateKind.implementation,

  // 20 测试、模拟与开发支持
  'TEST.CLIENT': CatalogCandidateKind.implementation,
  'TEST.LEVEL': CatalogCandidateKind.dimension,
  'TEST.CONTRACT': CatalogCandidateKind.strategy,
  'TEST.DEPENDENCY': CatalogCandidateKind.implementation,
  'TEST.FAULT': CatalogCandidateKind.dimension,
  'TEST.PERF': CatalogCandidateKind.strategy,
  'TEST.PERF.METRIC': CatalogCandidateKind.dimension,
  'TEST.DETERMINISM': CatalogCandidateKind.strategy,
  'TEST.DELIVERY': CatalogCandidateKind.dimension,
  'TEST.CONSOLE': CatalogCandidateKind.implementation,

  // 21 补充候选
  'TOOL.PROJECT': CatalogCandidateKind.capability,
  'RESOURCE.SOURCE': CatalogCandidateKind.implementation,
  'RESOURCE.CATALOG': CatalogCandidateKind.strategy,
  'IDENTIFIER.SUBJECT': CatalogCandidateKind.dimension,
  'IDENTIFIER.MODE': CatalogCandidateKind.implementation,
  'IDENTIFIER.DETERMINISM': CatalogCandidateKind.capability,
  'SECRET.MODE': CatalogCandidateKind.implementation,
  'SECRET.GOVERNANCE': CatalogCandidateKind.capability,
  'DEPLOY.MODE': CatalogCandidateKind.implementation,
  'DEPLOY.STRATEGY': CatalogCandidateKind.strategy,
  'RECOVERY.MODE': CatalogCandidateKind.capability,
  'GEN.LIFECYCLE': CatalogCandidateKind.capability,
  'GAME.RULES': CatalogCandidateKind.implementation,
};

CatalogCandidateKind catalogCandidateKindFor(String id) {
  final kind = catalogCandidateKinds[id];
  if (kind == null) {
    throw StateError('选项 $id 没有登记候选语义（catalogCandidateKinds）。');
  }
  return kind;
}
