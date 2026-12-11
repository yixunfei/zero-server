import 'account_access_example.dart';
import 'account_room_features.dart';
import 'config_csv_generation.dart';
import 'config_monitor_generation.dart';
import 'config_operations_generation.dart';
import 'data_domain_generation.dart';
import 'gm_generation.dart';
import 'identity_access_example.dart';
import 'monitor_generation.dart';
import 'network_config_generation.dart';
import 'network_memory_data_generation.dart';
import 'network_mongo_data_generation.dart';
import 'network_monitor_generation.dart';
import 'network_postgresql_config_generation.dart';
import 'network_postgresql_config_monitor_generation.dart';
import 'network_postgresql_data_generation.dart';
import 'network_postgresql_monitor_generation.dart';
import 'network_probe_generation.dart';
import 'network_rpc_config_generation.dart';
import 'network_rpc_config_monitor_generation.dart';
import 'network_rpc_monitor_generation.dart';
import 'network_rpc_query_generation.dart';
import 'operations_generation.dart';
import 'owner_state_generation.dart';
import 'room_lifecycle_example.dart';
import 'rpc_monitor_generation.dart';
import 'rpc_query_generation.dart';
import 'wallet_ledger_example.dart';
import 'service_assembly_plan.dart';

/// 已注册输出器的展示元数据；查到说明不等于准入、来源或场景验收通过。
class GenerationProfileDetails {
  final String label;
  final String description;
  const GenerationProfileDetails(this.label, this.description);
}

/// 不认识的profile返回null，不回退到房间或宣称已支持。
GenerationProfileDetails? generationProfileDetails(String? id) => _profiles[id];

/// 仅用于展示覆盖核对；不是生成器注册表，不参与准入判断。
Set<String> get describedGenerationProfileIds =>
    Set.unmodifiable(_profiles.keys);

GenerationProfileDetails _accountRoom(String id, String label) {
  final features = AccountRoomFeatures.fromProfile(id);
  final room = features.config ? '房间 + 启动 CSV 容量与重连窗口' : '双人房间';
  final monitor = features.monitoring ? ' + 本机 JVM 监控，' : '（监控未启用，无需监控凭据），';
  return GenerationProfileDetails(
      label,
      '生成方案：账号登录 + Redis token + $room$monitor'
      '带质量门禁（-Pquality：LINE ≥ 60%、BRANCH ≥ 50%）。'
      '房间状态在进程内存，重启不可恢复。');
}

final _profiles = <String, GenerationProfileDetails>{
  serviceAssemblyProfileId: const GenerationProfileDetails(
      '按服务职责装配',
      '按当前服务职责、运行位置和能力生成独立工程。只创建选中的资源；'
          '内存能力的数据在进程退出后丢失；明确选择的持久服务状态由外部PostgreSQL保存，'
          '需数据库与凭据，业务通过纯状态变更接口接入。在线入口需外部身份材料；明文仅限本机回环，'
          '跨机器接入请选择TLS并提供外部证书与密码文件。'
          '构建、真实运行和业务扩展以本次验收证据为准。'),
  roomLifecycleProfileId: const GenerationProfileDetails(
      '双玩家房间', '生成方案：双玩家房间。WebSocket 文本帧 + JSON v1，状态保存在进程内存，重启后不可恢复。'),
  identityRoomProfileId: const GenerationProfileDetails('guest/session + 房间',
      '生成方案：本地 guest/session + 双玩家房间。WebSocket 文本帧 + JSON v1，状态保存在进程内存，重启后不可恢复。'),
  accountRoomProfileId: const GenerationProfileDetails('账号登录与房间',
      '生成方案：独立登录服、PostgreSQL账号、Redis token与游戏房间；账号持久化，房间状态仍在内存，重启不恢复房间。'),
  walletLedgerProfileId: const GenerationProfileDetails('Mongo货币账本',
      '生成方案：PostgreSQL账号、Redis token与Mongo副本集货币账本；显式事务/CAS与幂等，客户端不能直接授予资产。需要外部服务与运行凭据。'),
  walletOutboxDeliveryProfileId: const GenerationProfileDetails('钱包Outbox投递',
      '生成方案：Mongo副本集货币账本、Kafka outbox投递与幂等观察消费者；复用账号前置，独立dispatcher/consumer与持久重放，不表示自动HA。'),
  accountRoomCoreProfileId: _accountRoom(accountRoomCoreProfileId, '账号与房间'),
  accountRoomConfigProfileId:
      _accountRoom(accountRoomConfigProfileId, '账号房间与CSV'),
  accountRoomMonitorProfileId:
      _accountRoom(accountRoomMonitorProfileId, '账号房间与监控'),
  accountRoomConfigMonitorProfileId:
      _accountRoom(accountRoomConfigMonitorProfileId, '账号房间与配置监控'),
  genericJsonDataProfileId: const GenerationProfileDetails('内存JSON文档',
      '生成方案：进程内有界JSON文档CRUD、CAS、最后操作回放与墓碑；重启丢失。业务通过JsonDocumentApi接入。'),
  genericPostgresqlDataProfileId: const GenerationProfileDetails('PostgreSQL文档',
      '生成方案：PostgreSQL信封JSON文档CRUD、CAS、最后操作回放与墓碑；外部数据库与凭据按配置接入，重启后可读取持久数据。'),
  genericMongoDataProfileId: const GenerationProfileDetails('MongoDB文档',
      '生成方案：通用MongoDB信封JSON文档CRUD、CAS、最后操作回放与墓碑；外部URI和库名必填，不引入钱包依赖。带quality门禁。'),
  genericRedisDataProfileId: const GenerationProfileDetails('Redis文档',
      '生成方案：Redis JSON文档CRUD、无TTL、CAS、最后操作回放与墓碑；外部Redis按配置接入，不隐式选择其他provider。'),
  configCsvProfileId: const GenerationProfileDetails('CSV启动配置',
      '生成方案：显式CSV表schema、完整启动校验与强类型不可变GameConfig；所有表及引用校验后才发布，修改CSV后重启生效，无在线重载。'),
  configMonitorProfileId: const GenerationProfileDetails(
      'CSV配置与JVM监控', '生成方案：CSV启动快照与认证JVM监控，无GM；ready表示配置已加载且样本新鲜。带quality门禁。'),
  monitorProfileId: const GenerationProfileDetails('本机JVM监控',
      '生成方案：本机 JVM 监控、三个认证只读端点与 Prometheus/Grafana 资产。监控当前 JVM；业务指标、远程暴露和部署延后。'),
  gmMaintenanceProfileId: const GenerationProfileDetails(
      '本机维护开关', '生成方案：本机维护开关、双人审批、预演、审计与接入探针。状态与审批仅限单次进程，生产持久化和部署延后。'),
  localOperationsProfileId: const GenerationProfileDetails('本机运维',
      '生成方案：同一 JVM 的维护开关、双人审批、审计和 JVM 监控，带质量门禁（-Pquality：LINE ≥ 60%、BRANCH ≥ 50%）。'),
  configOperationsProfileId: const GenerationProfileDetails('配置在线运维',
      '生成方案：完整 CSV 候选、双人审批、维护期间原子发布及 JVM 监控，带质量门禁（-Pquality：LINE ≥ 60%、BRANCH ≥ 50%）。重启重新加载磁盘，集合版本从 1 开始。'),
  networkProbeProfileId: const GenerationProfileDetails('本机网络诊断',
      '生成方案：本机网络诊断与Java客户端，按选择使用TCP/WebSocket/UDP/KCP；含TCP/WS时另有受管业务handler。未选择的传输不监听，KCP需外部安全材料。'),
  networkConfigProfileId: const GenerationProfileDetails('网络业务与CSV',
      '生成方案：TCP/WebSocket业务与CSV启动快照，完整校验后监听；业务直接读取同一不可变配置。带quality门禁。'),
  networkMonitorProfileId: const GenerationProfileDetails('网络业务与JVM监控',
      '生成方案：TCP/WebSocket业务与JVM监控，共享IO和64在途预算；监控ready仅表示JVM样本新鲜。带quality门禁。'),
  networkMemoryDataProfileId: const GenerationProfileDetails('网络业务与内存文档',
      '生成方案：TCP/WebSocket业务与有界内存JSON文档，复用CAS/幂等/墓碑；重启丢失，带quality门禁。'),
  networkMongoDataProfileId: const GenerationProfileDetails('网络业务与Mongo文档',
      '生成方案：TCP/WebSocket业务与MongoDB文档，唯一client与受管IO，CAS/幂等/墓碑；真实探测成功后监听，带quality门禁。'),
  networkPostgresqlDataProfileId: const GenerationProfileDetails('网络业务与PG文档',
      '生成方案：TCP/WebSocket业务与PostgreSQL文档，单池受管IO，CAS/幂等/墓碑；初始化成功后监听，带quality门禁。'),
  networkPostgresqlMonitorProfileId: const GenerationProfileDetails(
      '持久业务与JVM监控',
      '生成方案：持久文档业务与认证JVM监控，复用单池和受管IO；监控ready不代表数据库可用。带quality门禁。'),
  networkPostgresqlConfigProfileId: const GenerationProfileDetails('CSV与持久文档业务',
      '生成方案：强类型CSV快照与持久文档业务；配置校验后才创建数据/工厂/监听。复用单池受管IO，无监控监听。带quality门禁。'),
  networkPostgresqlConfigMonitorProfileId: const GenerationProfileDetails(
      'CSV、持久业务与监控',
      '生成方案：CSV配置、持久数据业务与认证JVM监控；完整配置先于资源，单池受管IO，ready仅JVM新鲜。带quality门禁。'),
  networkRpcQueryProfileId: const GenerationProfileDetails('网络业务与认证RPC',
      '生成方案：业务网络与认证Kafka只读RPC查询；异步共享64在途，先排空网络再关RPC，远端超时不自动重试。带quality门禁。'),
  networkRpcMonitorProfileId: const GenerationProfileDetails('网络RPC与JVM监控',
      '生成方案：异步网络RPC与认证JVM监控；唯一RPC/网络，先排空并关闭RPC再关监控，ready不表示broker可用。带quality门禁。'),
  networkRpcConfigProfileId: const GenerationProfileDetails('网络RPC与CSV',
      '生成方案：异步网络RPC与CSV启动配置；双端快照先于会话，caller共享唯一网络RPC，provider无业务监听。带quality门禁。'),
  networkRpcConfigMonitorProfileId: const GenerationProfileDetails(
      'CSV、RPC与JVM监控',
      '生成方案：CSV配置、异步网络RPC与认证JVM监控；配置先于资源，唯一角色会话，先RPC后监控关闭，ready仅JVM新鲜。带quality门禁。'),
  rpcQueryProfileId: const GenerationProfileDetails('Kafka只读RPC',
      '生成方案：认证Kafka双进程只读查询、QueryService业务注入与Java客户端；外部安全材料、有限期限和未知结果不自动重试。带quality门禁。'),
  rpcMonitorProfileId: const GenerationProfileDetails('RPC与JVM监控',
      '生成方案：认证 Kafka 查询与本机 JVM 监控，带 quality 门禁；监控 ready 不表示 Kafka 可用。'),
  ownerStateStaticProfileId: const GenerationProfileDetails('静态有主资源',
      '生成方案：认证Kafka、PostgreSQL原子提交、双层fencing、CAS/幂等与静态精确端点；有主资源不是房间恢复或自动HA，未知结果不盲重试。带quality门禁。'),
  ownerStateNacosProfileId: const GenerationProfileDetails('Nacos有主资源',
      '生成方案：认证Kafka、PostgreSQL原子提交、双层fencing、CAS/幂等与Nacos精确发现；发现不决定资源owner，不承诺自动HA。带quality门禁。'),
};
