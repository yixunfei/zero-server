# zeroServer 模块图

当前构建包含 77 个默认子模块及可选的 zero-benchmarks。[逐模块接入索引](../examples/module-access/README.md)列出每个子模块的坐标、实现入口、调用示例及复验命令。下方带日期的记录描述当时的模块边界。

`zero-runtime-bootstrap/CloseSequence`：供QueryRuntime和生成网络/监控组合根复用的有序关闭辅助，无新依赖边、无线程或资源获取；区分一次释放和可重复晚完成清理，首次失败不会被重复关闭抹掉。具体迁移与当前验证边界见plan027。

## 2026-11-06 无房间在线能力与网络生命周期

`zero-social → zero-core`：chat与friends为独立的有界状态owner，频道不等于房间；双边关系不依赖player/room。`zero-boss → zero-core`：可信权限/属性、可替换战果验证及Boss状态/许可/收据的原子提交；不依赖world或多人可见状态。两模块无线程、网络或数据库资源，借用权限/验证接口，组合根负责准入和排空。排行继续zero-ranking及其actor依赖，推送继续zero-state-sync。六项在线职责已通过单进程回环组合与独立选择验收；不扩张为完整产品或跨节点能力。

工具 `online_capability_contribution.dart` 为六项独立在线职责提供明确来源、契约和依赖；共享准入保留未接线阻断。ServiceAssemblyPlan不再把所有非用户数据职责映射成推送。默认Reactor新增两项，当前76个子模块；依赖清单与当前架构/依赖守卫已通过。迁移和证据见[本轮迁移](migrations/20261105-demand-driven-architecture.zh-CN.md)与plan027。

`zero-net`新增中立 `ConnectionInitialization` 完成能力和Netty侧初始化期限选项/内部owner，不增加模块或依赖边。生成服务组合根在可信认证后确认；parent负责初始化计时，实际关闭才归还共享准入。真实TLS回调顺序及生成回环工程的有限验收见[网络链路](guides/net-full-flow.zh-CN.md)。完整请求/读写期限仍未完成。

## 2026-11-01 配置先行的异步RPC与认证JVM监控

工具新增network.handler-rpc-query-config-monitor-v1；复用原RPC/网络/CSV/监控来源闭包，无新runtime模块或依赖边。NetworkRpcConfigMonitorMain加载唯一GameConfig后委托原NetworkRpcMonitorMain/RpcMonitorMain；caller唯一网络RPC、provider无业务监听，先排空/关闭RPC再关监控。见[指南](guides/network-rpc-config-monitor-generation.zh-CN.md)。

## 2026-11-01 异步网络RPC与CSV启动配置组合

工具新增network.handler-rpc-query-config-v1；复用zero-net/zero-rpc-query及zero-hot-update/log/monitor必要源码闭包，无新runtime模块或依赖边。NetworkRpcConfigMain将GameConfig与只读QueryService注入双端工厂，caller复用原网络RPC owner，provider仅QueryRuntime；不创建监控或GM资源。见[指南](guides/network-rpc-config-generation.zh-CN.md)。

## 2026-11-01 异步网络RPC与JVM监控组合

- network_rpc_monitor_generation/renderer/CLI与工作台传输/schema草稿接入；NetworkRpcMonitorMain具名caller/provider入口，先完整预检，再复用RpcMonitorMain持有真实会话。
- caller会话为原NetworkRpcQueryMain（唯一RPC/网络），provider仅QueryRuntime。新根只提供端口/ready/pending，不暴露owner资源。关闭先业务/RPC后监控。
- networkRpcQueryFiles抽取原有序贡献，新旧renderer复用，旧输出逐字节保持；来源仅增foundationMonitor，无新runtime模块或依赖边。实际资源与验证见[指南](guides/network-rpc-monitor-generation.zh-CN.md)。
## 2026-11-01 业务网络到认证RPC查询

- network_rpc_query_generation/renderer/CLI/工作台精确接入；NetworkQueryHandler直接借用原QueryService异步阶段，QueryHandlerServer复用原网络owner模板，不改旧同步业务接口。
- NetworkRpcQueryMain拥有唯一caller和业务网络，工厂只借用查询接口；provider仅QueryRuntime。来源为原RPC闭包与网络独有zero-event/zero-net，无新runtime模块或依赖边。
- KafkaRpcTimeoutWheel固定速率修复延迟tick漂移，影响含RPC来源摘要；迁移/资源/验证见[指南](guides/network-rpc-query-generation.zh-CN.md)。
## 2026-11-01 配置持久数据与监控生命周期组合

- 新network_postgresql_config_monitor_generation/renderer/CLI与双schema工作台接入；NetworkPostgresqlConfigMonitorMain一次GameConfig.load后委托原NetworkPostgresqlMonitorMain，后者复用PG owner。
- 复用networkPostgresqlDataFiles/configCapabilityFiles/monitorCapabilityFiles；来源为既有PG/网络/CSV/监控闭包，唯一池与业务网络，无新runtime模块/依赖边。
- 参数与完整CSV先于监听/PG；关业务/池后关监控，ready仅JVM新鲜。见[指南](guides/network-postgresql-config-monitor-generation.zh-CN.md)。
## 2026-11-01 持久数据业务与CSV启动配置组合

- network_postgresql_config_generation、renderer/CLI及工作台接入，NetworkPostgresqlConfigMain先加载GameConfig，再委托既有NetworkPostgresqlDataMain；BiFunction注入同一快照/API，PG owner不复制。
- 复用networkPostgresqlDataFiles/configCapabilityFiles。来源为PG/网络闭包加foundationMonitor/Log/Config，选择hot-update而不启用监控资源；无新运行时模块或依赖边。
- NetworkConfigEditor为两个精确profile共享输入/草稿界面，各自调用应用层准入。实际资源与验证见[指南](guides/network-postgresql-config-generation.zh-CN.md)。

## 2026-11-01 持久数据业务与JVM监控组合

- 应用network_postgresql_monitor_generation、CLI/工作台及renderer接入；NetworkPostgresqlMonitorMain持有既有NetworkPostgresqlDataMain和监控owner，无第二个池/业务网络。
- networkPostgresqlDataFiles复用PG组件/测试/日志；源码选择为既有PG/网络闭包加foundationMonitor。未新增运行时模块或依赖边，日志固定SLF4J2.0.17，不改变其他profile。
- 监控采样/HTTP域与业务JDBC隔离，ready不代表数据库可用。具体资源、生命周期及验证见[指南](guides/network-postgresql-monitor-generation.zh-CN.md)。

## 2026-11-01 业务网络与PostgreSQL文档组合

- 新应用规则network_postgresql_data_generation、来源/renderer、CLI及工作台回调，组合根NetworkPostgresqlDataMain通过工厂注入JsonDocumentApi。
- 来源复用postgresqlDataRepositoryModules + networkRuntimeRepositoryModules，选择zero-net/data-json/data-postgresql/runtime-bootstrap；不新增运行时模块或依赖边。唯一池最多8连接，网络执行域共享64在途，先初始化表后监听、先排空再关池。
- Hikari7.1额外固定SLF4J API/simple2.0.17及受管日志配置；不改变其他profile。范围及验证见[指南](guides/network-postgresql-data-generation.zh-CN.md)。

## 2026-11-01 业务网络与内存文档组合

- application `network_memory_data_generation.dart`：严格传输、单域内存预算与一致性契约，readiness/绑定/装配共用同一计划。
- infrastructure `network_memory_data_renderer.dart` / `network_memory_data_java.dart`：复用handler贡献、网络POM和quality；NetworkMemoryDataMain创建唯一JsonDocumentApi，经业务工厂注入后监听。CLI为 `tool/generate_network_memory_data.dart`，工作台复用NetworkProbeEditor传输选择。
- 来源为jsonDataRepositoryModules + networkRuntimeRepositoryModules，选择zero-net/data-json/runtime-bootstrap；无Maven模块或依赖边变更。框架拥有实例内存状态与网络资源，用户借用API；见[指南](guides/network-memory-data-generation.zh-CN.md)。

## 2026-11-01 业务网络与CSV组合

- application `network_config_generation.dart`：严格传输/schema契约、完整计划与绑定；composition/readiness复用同一计划。
- infrastructure `network_config_renderer.dart`：复用 `network_handler_files.dart`、`foundation_files.dart` 和 `network_project_pom.dart`；组合根 `NetworkConfigMain` 完整加载配置后通过工厂注入业务，再创建HandlerServer。CLI为 `tool/generate_network_config.dart`，工作台为 `network_config_editor.dart`。
- 来源复用foundationCore/Monitor/Log/Config及networkRuntimeRepositoryModules，选择zero-net/hot-update/runtime-bootstrap；不增加Maven模块或依赖边。zero-log/monitor为配置固有源码闭包，不启动监控服务。生命周期与接口见[指南](guides/network-config-generation.zh-CN.md)。

## 2026-10-30 装配边界维护

当前主线为框架脚手架组装；后续顺序见[路线](planning/prototype-roadmap.zh-CN.md)。S3已将业务Mongo实现移到zero-game-persistence-mongo，通用data-mongo不再依赖游戏模块；其余可选Adapter边界保持。默认Reactor 74个模块，含根聚合与benchmark profile的依赖清单共76个；精确边见`reference/module-dependencies.tsv`。

Dart 来源边界位于 `RepositorySourceLoader` / `RepositorySourceSnapshot.externalDependencies`：统一拒绝同坐标版本、来源属性、排除规则冲突。`gm_sources.dart` 复用 `networkRuntimeRepositoryModules`，运维 renderer 的 snapshot 校验调用同一依赖检查；没有新建公共 SPI。

## 房间恢复基础（2026-10-29，接入中）

- `zero-room`：`RoomRecoveryState` 统一校验检查点状态/统计；`LocalRoomService.restore` 恢复状态与序号，不重放事件或创建连接。空历史明确报告恢复前缺口。
- `zero-game-persistence`：新增对 `zero-room` 的依赖；`RoomCheckpoint` / `RoomCodec` / `GameRepositories.ROOMS` 定义 v1 检查点，`PersistentRooms` 提供 CAS 与有界完整加载。加载失败不向运行时交付部分列表。
- 依赖方向为 game-persistence → room → actor；room 不依赖 data/Mongo/工具。IO 仍由注入 Repository 执行器承担，无新增线程池。
- Dart `repository_source_snapshot.dart` 同步真实依赖闭包。四组合的业务恢复、启动装配与真实 Mongo 验收仍在实施，尚未开放恢复承诺。见[迁移与边界](migrations/20261029-account-room-recovery.zh-CN.md)。

## 有主资源定向与生成（2026-10-28）

| 模块/入口 | 职责及常见修改位置 | 依赖/禁止方向 |
| --- | --- | --- |
| zero-ownership-rpc | OwnerRpcRouteResolver/StaticOwnerRpcRoutes 精确定位；OwnerRpcCodec 信封；OwnerRpcClient/Receiver 提交回执；OwnerLeaseSession 生命周期 | 仅 ownership/rpc，中立桥接不依赖 Kafka、Nacos、JDBC |
| zero-ownership-prototype | OwnerPrototypeRuntime 唯一根，Settings/Security/Kafka/Database 分别管理外部快照与依赖 | 桥接 + ownership-postgresql + rpc-kafka + runtime-bootstrap；禁止 core 反向依赖 |
| zero-ownership-nacos | NacosOwnerPrototypeDirectory 精确 incarnation 注册与发现 | prototype + rpc-discovery + discovery-nacos；静态组合不选取 |
| application/owner_state_generation.dart | 双 profile、完整契约、七类验收与共享准入 | application → domain；不执行 IO |
| infrastructure/owner_state_sources/renderer/templates.dart | 来源闭包、独立工程、质量与归属清单 | infrastructure → application/domain/catalog；运行时不反向依赖生成器 |
| app/owner_state_editor.dart、tool/generate_owner_state.dart | 明确选择两种组合，共用计划与 writer | 不另造配置或授权规则 |

风险：所有权与状态必须绑定同一权威事务；Nacos 不能决定 owner；topic 必须独占 incarnation。错误码和新协议边界见[迁移](migrations/20261028-owner-routing-generation.zh-CN.md)。

## 运行工程设计资料交付（2026-10-28）

- infrastructure `runtime_design_files.dart` 统一贡献根目录蓝图和目录快照，供七类
  独立/运维 renderer 与 `data_domain_design_files.dart` 复用；资料不承担运行职责。
- `repository_generation.dart` 在规划前和绑定后复用 domain 的 BlueprintCodec
  集合规范，保证同一设计的报告、配置和 Java 文件首次/导入后稳定。
- application `generation_contract_comparison.dart` 是包内部的固定契约对象集合
  与配置引用比较，拒绝重复/缺失 ID；步骤、断言和业务字段仍严格比较。
- 改动入口为五类 `*_generation.dart`、七类 renderer 和
  `generation_design_roundtrip_test.dart` / `repository_generation_pipeline_test.dart`。
  依赖方向仍为 infrastructure → application → domain，无新公共 SPI。
- 冲突、来源漂移和未实现组合继续阻断，处理方式见[迁移](migrations/20261028-generation-design-delivery.zh-CN.md)。

## 生成蓝图往返（2026-10-28）

- infrastructure `repository_snapshot_binding.dart` 负责运行生成入口的来源/绑定精确复用，
  通过 application 既有 `RepositoryImplementationBinding` 重建期望值，不复制注册规则。
- infrastructure `data_domain_design_files.dart` 为四种数据域贡献现有版本蓝图、目录快照
  和共享所有权报告；四种 renderer 与 HTTP 装饰器保持原有装配方向。
- application `account_room_composition.dart` 分离需求/验收、配置、布局和来源绑定校验；
  案例集合按 ID 比较，案例内部顺序与所有限制不变。
- 仍为 infrastructure → application → domain；无运行时模块或公共 SPI 变化。
  来源漂移、绑定修改和用户文件冲突仍拒绝；见[迁移](migrations/20261028-generation-blueprint-roundtrip.zh-CN.md)。

## 生成输出与只读验收（2026-10-28）

- application/project_generation.dart 校验 plan-only 清单交付，复用本次 CompositionPlan，不引入第二份固定文件目录。
- infrastructure/project_file_paths.dart 是生成文件树与 ownership 路径规则的唯一实现；project_writer.dart 在创建目录前验证输出，在再生成前验证既有清单。
- tool/verify_generated_project.dart 复用 OwnershipManifest 解析，拒绝空清单与不可移植路径；只读，不调用 writer 或修复磁盘。
- 回归入口为 plan_delivery_integrity_test.dart、project_writer_paths_test.dart、generated_project_verifier_test.dart。未改变模块依赖方向、运行 profile 或公共 SPI。迁移见[说明](migrations/20261028-generation-output-integrity.zh-CN.md)。

## 生成交付完整性（2026-10-28）

- `prototype-application/project_generation.dart` 的运行生成用例在 writer 前验证项目身份、唯一文件路径和 `CompositionPlan.bindings[].generatedFiles` 的存在与非空性；绑定和源码不能各自宣称完成。
- `generation_readiness.dart` 统一检查独立 CRUD 的需求覆盖与未消费设计；`data_domain_generation.dart` 负责 runtime/plan 边界和外部存储组件唯一性。UI/CLI 继续调用相同用例，基础设施不放宽规则。
- `repository_implementation_binding.dart` 的钱包投递绑定指向实际 vendor 源码；`json_data_domain_renderer.dart` 同步拒绝数据域阻断诊断。依赖方向、Java 模块和公共 SPI 不变。
- 回归入口：application 的 `project_delivery_integrity_test.dart`、`data_profile_readiness_boundary_test.dart` 与 infrastructure 的 `repository_generation_pipeline_test.dart`。风险与迁移见[说明](migrations/20261028-generation-pipeline-completion.zh-CN.md)。

## 本机维护开关生成（2026-10-25）

- prototype-application的gm_schema/gm_generation定义唯一schema、owner、契约和准入；domain原始JSON守卫拒绝未知字段，Flutter gm_editor与CLI共享应用层。
- prototype-infrastructure的gm_renderer负责资产/ownership，gm_sources声明core/event/protocol/security/net/monitor/log/gm/gm-rest/runtime/runtime-bootstrap闭包；gm_java负责状态/审批/身份/审计，gm_application_java负责命令/路由，gm_main_java负责受管资源，gm_test_java负责独立验收。
- 生成组合根 → zero-gm-rest → zero-gm/zero-net；zero-gm → zero-log → zero-monitor/core。禁止core反向依赖、业务自建线程池或隐式Kafka/数据库。NettyHttpServer显式maxConnections用于GM32连接，其他调用未自动启用。
- 风险：维护/审批/幂等仅单进程，审计仅本地文件；无远程、生产持久化、玩家数据和多profile。见[指南](guides/gm-generation.zh-CN.md)。

## 通用数据域生成（2026-10-24）

- `prototype-application`：`DataDomainGenerationResolver` 解析 `store/provider/componentRef/implementationRef/generationMode`，把 provider/module/component 闭包加入组合依赖；未绑定实现是 gap，runtime 闭包不完整则阻断。
- `prototype-infrastructure`：`jsonDataRepositoryModules` 固定 `zero-core -> zero-protocol -> zero-data -> zero-data-json`；`postgresqlDataRepositoryModules` 追加 `zero-data-postgresql` 与 JDBC/Hikari/Gson 来源；`mongoDataRepositoryModules` 追加 `zero-data-json`、`zero-data-mongo` 与 Mongo driver，不再需要wallet源码/业务依赖排除；三个 renderer 都生成可信进程内 JSON CRUD service、配置、来源与文件所有权报告。
- `zero-data-json`：严格 JSON 文档 CRUD、版本 CAS、operationId 幂等、有界内存墓碑 store；不包含 HTTP listener、网络鉴权或具体持久化驱动。
- `zero-data-postgresql`：现有 `PostgresqlDriverEnvelopeStore` 作为通用 JSON provider 的持久化后端，使用 `bytea` payload、单文档 CAS 和环境变量连接配置；生成 profile 不承诺 JSONB 查询、HTTP 或鉴权。
- `zero-data-mongo`：现有 `MongoDriverEnvelopeStore` 作为通用 JSON provider 的持久化后端，保留 BSON envelope 字段与集合编码；通用源码闭包不包含wallet或game/player/room业务模块，生成 profile 不承诺跨文档事务、HTTP 或鉴权。
- 当前承诺 `data-domain.json-crud`、`data-domain.postgresql-json-crud` 和 `data-domain.mongo-json-crud`；新增 `data-domain.redis-json-crud`，复用 `RedisDriverEnvelopeStore` 与默认 key 策略；只读 ZERO_REDIS_URI、无 TTL、单文档 CAS、最后操作幂等和持久墓碑。独立源码闭包显式包含 zero-data-json 与 zero-data-redis（传递包含 zero-cache，不启用缓存）。账号/钱包 profile 的固定实现不能外推为通用数据域。

## 仓库源码生成与账号认证（2026-10-23）

- prototype-application：GenerationReadinessUseCase 统一门禁，RuntimeProfileSupport 限定实际映射，RepositoryImplementationBinding 绑定契约与来源，AccountAccessRequirementUseCase 添加明确账号场景。
- prototype-infrastructure：RepositorySourceLoader 读取当前工作树闭包与外部依赖声明；RepositoryGenerationService 编排门禁/快照/绑定/安全写出；RepositoryProjectRenderer 接入真实房间；AccountProjectRenderer 装配两个独立入口。
- zero-auth → zero-data → zero-protocol/zero-core：账号模型、codec、Repository 业务、密码哈希、TokenVerifier/TokenStore；禁止直接依赖 JDBC/Jedis 或创建线程。
- zero-auth-redis → zero-auth + zero-data-redis（→ zero-data/zero-cache）：复用 RedisDriverClientFactory，原子签发、TTL、撤销与共享限流；同步 IO 必须由外部受管 IO 域调用。
- 生成 LoginServer → zero-auth + zero-data-postgresql + zero-auth-redis；生成 PrototypeServer → Redis TokenVerifier + zero-room + zero-game-persistence + zero-data-mongo。Mongo Repository 持久化 principal/UID 映射、玩家档案和单文档结算；zero-core 不依赖中间件。
- 常改位置：上述 Dart 文件、zero-auth/zero-auth-redis/zero-game-persistence；`account_server_templates.dart` 负责组合根，`account_room_template.dart` 负责协议适配，`repository_room_template.dart` 调用仓库房间，按入口/房间/测试分文件。
- 风险：当前固定运行配方不是任意蓝图架构的完整装配；账号、token、档案和已确认结算可恢复，运行房间与命令缓存仍在内存。无跨文档资产事务、跨游戏服 owner 或房间恢复。细节见[迁移说明](migrations/20261023-repository-backed-generation.zh-CN.md)与任务决策卡。

## Flutter/Dart 原型创建工具（2026-10-23）

当前工具源码位于 `tools/prototype-builder`。本轮核对涉及设计对象、规划、编辑与输出，不增加真实中间件或服务端运行时。

| 模块 / 常改入口 | 职责与依赖 | 边界 |
| --- | --- | --- |
| `packages/prototype-domain`：`models.dart`、`validation.dart`、`placement_validation.dart`、`server_topology.dart`、`server_module_topology.dart` | 蓝图模型、校验、服务器与消息关系投影；PlacementValidator 统一核对放置引用、写范围冲突与兼容视图 | 不依赖 UI、应用服务或具体中间件 |
| `packages/prototype-catalog`：`built_in_catalog.dart`、`catalog_option_presentations.dart` | 选项、配置字段和展示映射；依赖 domain | 候选可选与实现状态分开 |
| `packages/prototype-application`：`architecture_starter.dart`、`architecture_data_derivation.dart`、`architecture_message_routing.dart`、`composition.dart` | 生成初始设计与同源角色候选、统一数据域与放置读写规则、解析消息路由、组合与生成准入；依赖 domain/catalog | 不能把设计默认值当作运行时验收；数据派生不得在各视图重复实现 |
| `packages/prototype-infrastructure`：renderer、project writer | 规划与工程渲染、文件归属保护；实现 application 接口 | IO 隔离，不能覆盖用户文件 |
| `app/lib`：`architecture_editor_step.dart`、`role_placement_editing.dart`、`message_contract_draft.dart`、`architecture_overview.dart` | 编辑、同步关系和展示；调用 application/domain，通过 infrastructure 执行 IO | 修改放置不自动迁移存储或重写网络配置 |

早期设计限制和代码规模风险见[历史工具评估](archive/20261109-historical-planning/prototype-builder-evaluation-20261023.zh-CN.md)。下方历史条目保留当时 Java 工具与运行时说明。

当前产品重点转为[选项和接口确认](prototype/options/README.md)，随后完整 Flutter/Dart 重写引导工具。下表 Java 向导、REST 和当前生成器入口仍描述现有源码；未来规划/渲染/文件生成由 Dart 承担，JDK/Maven 只用于输出工程任务。本轮目录文档不改变实际依赖。

## 产品交付链与源码分区（2026-10-18）

产品整体是“需求 → 规格 → 计划 → 工程生成 → 验收”；本页保留实际模块、类入口和依赖边界。当前运行时能力是实现素材，新业务规划层尚未实现。

| 当前位置 | 职责 | 依赖与风险 |
| --- | --- | --- |
| `tools/prototype-wizard/` | 由原 `wizard/` 迁入，Java CLI/REST、计划、生成任务 | 独立 POM；通过当前脚本使用生成器，不进入运行时 Reactor |
| `tools/prototype-desktop/` | 由原 `wizard-flutter/` 迁入，桌面问答、计划展示、服务启动 | REST 客户端；构建、打包和 JAR 定位使用新路径 |
| `zero-codegen/`、`templates/` | 协议生成、项目模板和工程文件所有权 | 原位置；后续规格到工程的生成边界待设计 |
| 其余运行时 `zero-*` | 已有内核、业务能力、Adapter 和装配 | 依赖方向保持；运行时禁止依赖创建工具 |

完整组织与后续拆分条件见[仓库组织](planning/repository-organization.zh-CN.md)。下方带日期的入口说明保留其时点背景，当前产品优先级统一见[路线图](planning/prototype-roadmap.zh-CN.md)。

## 2026-10-14 产品目标报告修复与玩家链路

| 入口 / 常见修改位置 | 职责与依赖 | 风险边界 |
| --- | --- | --- |
| zero-game/RequestExecution、ContextualActorScheduler、ActorRequestExecutor | 可选业务组合桥；game → actor + rpc → security/protocol | 仅框架拥有的入口/回调恢复 scope，取消不释放物理任务的 lane；core/actor 不反向依赖 security |
| zero-protocol/AsyncProtocolEndpoint；zero-codegen Java BO/dispatcher 模板 | 类型化异步响应及编解码；protocol → core，codegen 生成端点胶水 | 编解码边界不负责认证，必须在可信入口外层建立 RequestExecution |
| zero-runtime-data/ActorPersistenceBindingExecutor、ManagedPersistenceScheduler | runtime-data → data/bootstrap/actor；绑定快照/确认及受管调度 | 管理器先停，再关闭绑定器/Actor/IO；禁止从同 lane 阻塞等待保存 |
| zero-data/BoundPersistentEntity、DefaultPersistenceManager | 不可变聚合、脏代际、保存确认重试 | data 不依赖 Actor；确认回调必须幂等，已写成功不重复写旧快照 |
| zero-player/PlayerProfileRepository；local 模板 LocalGameFixture | 正式 profile codec；从具名 players Repository 取数 | 原型默认固定 UID，仅 loopback，不作为账号认证实现 |
| examples/business-slice/DailyRewardBO、Flow、TcpServer、NotificationReplay | 已认证同业务 local/TCP、玩家 lane、单聚合 CAS 与恢复 | 示例依赖框架；框架不依赖示例；跨进程 owner 恢复仍未交付 |

LocalNpcZone 使用 LinkedHashMap 轮转，NpcEvent.failure 保留统一异常；World/Ranking 使用显式归档序号；CachePolicy 拒绝 stale=true。Kafka 示例复用既有签验。两条新增依赖已登记 module-dependencies.tsv，没有引入新的驱动依赖。公共 API、数据和关闭风险见[迁移说明](migrations/20261014-product-goal-remediation.zh-CN.md)。

## 2026-10-12 模块接入应用

新增 [examples/module-recipes](../examples/module-recipes/README.md)，是独立消费者聚合工程，不进入框架发布 Reactor。Java 包为 `group.zn.zero.examples.recipes.<场景>`；各子工程只向下依赖框架，核心与 Adapter 不反向依赖示例。

| 入口 / 常见修改位置 | 职责与主要依赖 | 边界 |
| --- | --- | --- |
| `runtime-basics/RuntimeBasicsExample` | 配置、诊断及受管任务；runtime-bootstrap | 不安装网络；执行器统一关闭 |
| `event-actor/EventActorExample` | 内部事件到玩家 lane；runtime-event、runtime-actor、game | 固定玩家状态由一个 lane 独占，回调不阻塞 |
| `discovery/DiscoveryExample` | 健康/集群筛选与业务标签选择；runtime-discovery | 内存目录不代表真实服务就绪 |
| `npc/NpcExample` | 正式 NPC 生命周期与次数预算；npc、runtime-actor | 决策失败隔离，通知失败不回滚 |
| `ownership/OwnershipExample` | 本地租约、CAS、幂等和主动交接；ownership | 不代表分布式原子提交或宕机恢复 |
| `gm/GmExample`、`AnnouncementCommand` | REST 到授权/审批/幂等/审计；gm-rest | 本地身份 fixture，无网络监听或公告外发 |
| `production/ProductionExample` | 实际 Starter 配置诊断及基础生命周期；server-starter-production | 隔离进程配置，无外部 Adapter 健康验收 |

聚合 POM 只管理测试和构建，禁止将 GM/production 的具体驱动依赖扩散到纯基础示例；业务禁止自行创建线程池。该批次覆盖了当时的 62 个模块；当前入口见[模块接入卡片](../examples/module-access/README.md)，验证记录见[迁移说明](migrations/20261012-module-recipes.zh-CN.md)。

2026-10-12 示例审核：`examples/business-slice/DailyRewardService` 负责按服务端日期限领，`DailyRewardInventory` 将库存和领取标记聚合为一次版本条件写；已移除独立领取记录实体。`examples/multi-server-player` 的 `PlayerLifecycleService` 负责普通调用线程上的本地业务编排，`CenterRouter` 统一注册与粘性路由，`role/RoleResults` 保留业务 ErrorCode，`rpc/RpcInputs` 校验契约字段。RPC 接口当前是未装配 codec 的草图；外部组件探针独立于玩家流程。常见修改入口见 [模块接入卡片](../examples/module-access/README.md) 与 [示例迁移说明](migrations/20261012-examples-review.zh-CN.md)。框架模块、依赖方向及 core 禁止依赖中间件的约束保持不变。

2026-10-11 上手修复：`zero-runtime/RuntimeComponentBuilder` 负责带依赖的延迟单值工厂与资源登记；`ComponentContribution.healthSnapshot` 和 `DefaultGameRuntime` 汇入内存 READINESS，不依赖 production 或驱动。`zero-runtime-production/RuntimeAdapterSettings` 解析五类独立运行预算，`ProductionAssembly` 默认延迟创建受管 IO；各 Adapter provider 接入共享健康及原生超时。`zero-codegen/ScaffoldCatalogFile` 的 bindings 从一份声明派生组件图与工厂，`ScaffoldWrapper` 从生成器资源导出 Wrapper；Runner 按生成 POM 安装依赖闭包。常改位置为以上类和入门指南，模块依赖方向保持不变。

2026-10-11 Redis 实测补充：`zero-data/envelope/ScopedEnvelopeStore` 保留已分类的非数据类框架错误码，避免上层 Repository 丢失拒绝和未知写结果语义；仅依赖 `zero-core/ErrorCode`，不引用 production 类型。`zero-server-starter-production` 的 `RedisRuntimeRecoveryExternalIT` 与测试专用 `RedisRecoveryFaultProxy` 验证真实 Redis 数据/缓存共用状态的断连、超时、恢复和写结果；代理只影响本次测试连接，常改位置为上述测试与 `ObservedEnvelopeStore`。

2026-10-10 Runtime Adapter 恢复：`zero-runtime-production/RuntimeAdapterIo` 管理单 Adapter 准入、故障分类、健康快照与受管周期探测；`RuntimeAdapterMonitoredLifecycle` 管理先关闭准入再停止真实资源。Redis data/cache 经 `zero-runtime-redis/ProductionRedisResource` 共享监测；MongoDB、PostgreSQL、Kafka RPC、Nacos 的 provider 分别在各自 `zero-runtime-*` 集成模块接线。`zero-data` 的 `ObservedEnvelopeStore` 与 `zero-data-redis` 的 `ObservedRedisCacheStore` 位于驱动 IO 路径；驱动模块不反向依赖 runtime，使用注入的 observer。`zero-runtime/RuntimeModule.value` 是 Java 短入口，`zero-codegen` catalog 示例生成同一安装表达式。常改位置为上述类及各模块测试；依赖仍为 starter → 集成层 → 中立 runtime/驱动，`zero-core` 禁止具体中间件依赖。同步 Nacos 接口可阻塞调用线程，Kafka RPC 未知结果仍需业务幂等；见[迁移说明](migrations/20261010-runtime-adapter-recovery.zh-CN.md)。

2026-10-09 审计 F1/F2：`zero-player/PlayerSessionBindings` 管理账号/UID 双向绑定、有界清理意图、重试合并及身份代际；`LocalPlayerService` 负责锁外投递与完成通知，资料删除仍在 player lane。`zero-codegen/TargetNames` 检查完整生成类型与包前缀，`generator/java/JavaCompilationUnitNames` 校验实际模板单元的声明/导入；均在输出计划应用前执行。常改位置为上述入口及对应 main/test；依赖方向不变，无新增线程池或外部存储。容量与调用方重试边界见 [迁移说明](migrations/20261009-audit-f1-f2.zh-CN.md)。

2026-10-08 复查后续：`FrameMatchRuntime.closeAsync` 负责可观察、可重试的 lane 清理，异步关闭迁移见[迁移说明](migrations/20261008-audit-followup.zh-CN.md)。依赖方向未改变；`scripts/ZeroDependencyGuard.java` 负责父链/profile/BOM 静态依赖模型、生产环与硬约束，`VerifyDependencyGuard.java` 负责隔离正负夹具；完整节点与声明边见[审核清单](reference/module-dependencies.tsv)，修改流程及保守边界见[门禁契约](reference/dependency-guard-contract.zh-CN.md)。

2026-10-08 审计 B5：`zero-runtime-bootstrap/ExecutorShutdown` 负责自有 timer→worker 的累计关闭预算；`zero-event/EventInterceptor.afterPublish` 负责事件级逆序完成清理，通用重试/幂等仍是缺口。`zero-world/MigrationRecords` 管理有界收据，`WorldDispatchRegistry` 管理共享 scheduler 无状态注册；`zero-room/RoomCommandAdmission` 管理创建通知前及内联转交窗口的有界 FIFO 屏障。`zero-npc/NpcDispatchRegistry` 把修改发送到 zone lane，`NpcNotifications` 聚合锁外通知故障；`zero-logic/LogicSessionErrorCode` 与属性容器负责身份、容量、关闭及类型冲突。常改位置为各模块 main/test 与行为契约；不新增依赖、线程池、存储或授权供应商，core 禁止具体中间件依赖不变。0.x 异步 NPC API、World 枚举删除及容量风险见 [B5 迁移](migrations/20261008-audit-b5.zh-CN.md)。

2026-10-08 审计 B0–B2：`zero-gm/GmOperationEndpoint` 为外部授权执行边界；`GmSecondReviewerVerifier` 绑定可信第二人审批，`GmOperationFingerprint` 管理部署级 HMAC，`GmOperationResponse` 分别表达提交状态、审计失败与幂等失败。`zero-security/SecurityContextExpiry` 管理共享单调到期预算，`SecurityContext.withTransport` 派生时保留预算；`zero-net-kcp/KcpSession` 使用该入口。常改位置为 GM、安全模块及 GM REST 响应映射；依赖方向不变，不引入具体认证或存储供应商。公共 API 与密钥作用域风险见[迁移说明](migrations/20261008-audit-b0-b2.zh-CN.md)。

2026-10-07 审计边界：`zero-gm/GmOperationEndpoint` 通过包内 `GmCommandExecutor.resolve` 固定命令解析，`GmOperationAuthorizer` 绑定实际目标并合并审批要求；常改位置为 GM/REST 契约测试。`zero-protocol/ZeroReader.readPresenceBits(knownFieldCount)` 由 `zero-codegen` 四语言 codec/runtime 模板传入 schema 计数，升级需重新生成；禁止使用不可信线长度作分配上限。`zero-monitor/PrometheusAlertRuleExporter` 分别处理 PromQL/YAML 转义。模块和依赖方向未变，风险与升级见[迁移说明](migrations/20261007-audit-n-series.zh-CN.md)。

2026-10-07 审计收尾：`zero-room/RoomDispatchRegistry` 只管理 scheduler 注册，消息绑定所属 Room 服务；`zero-protocol/ProtocolErrorFrames` 定义共享错误帧，net 与 local 模板共同使用；`zero-monitor/MetricTextEscaper` 统一文本转义。Mongo Adapter 顺序调用逐项 CAS，player 只接受权威 `PlayerUidResolver`，不内置账号 ID 服务。Frame 参与者预算/leave、World 初始分片与迁移枚举、GM 幂等状态、HTTP 校验截止及 Actor 关闭责任均在原模块内收口；`NpcErrorCode` 提供 NPC 领域失败。依赖方向不变，core 不新增中间件依赖；常改位置、性能取舍与 API 风险见[迁移说明](migrations/20261007-full-code-audit-remediation.zh-CN.md)。

2026-10-06 用户流程修复：zero-gm-rest 的 GmRestRequest 负责严格 JSON 校验，GmRestResponses 负责状态和白名单结果投影；Gson 仅增加在 REST Adapter，core 无新依赖。PrometheusHttpEndpoint 通过 BooleanSupplier 注入 /ready，不依赖 runtime。local 模板由 LocalGameFlow/LocalGameBO 共享异步业务，LocalGameLifecycle 负责本地就绪和关闭控制；仅本地 Server 使用受 loopback 限制的 tcpUnmanaged。scripts/ZeroProcess.java 统一两个 shell 入口的 JVM 身份与启停，ZeroUnifiedEntryVerifier 提供真实生成项目验证。ScaffoldComponents 分开判断档位与外部服务；风险与迁移见[说明](migrations/20261006-user-flow-reliability.zh-CN.md)。

2026-10-05 性能入口：`zero-data/envelope` 强制注入 IO executor，Store SPI 增加批量和分页，`persistence` 提供跨键在途预算；生产三驱动覆盖分块协议。`zero-data-postgresql/PostgresqlPool` 统一 HikariCP，依赖由 runtime 下移到数据 Adapter；外部 DataSource 保持调用方所有权。`zero-runtime-bootstrap/ZeroRuntimeExecutors.remoteIo` 提供受管虚拟线程 IO，production 便利工厂默认采用该入口。`zero-state-sync/SyncPayloadHash、PreparedSyncPayload` 支持一次准备共享摘要；`zero-net-kcp/KcpProtectionStrategies` 复用 Context 原语。`zero-runtime-kafka` 负责成功计数和实例独占 reply 路由。core 不引入具体驱动，迁移与风险见[说明](migrations/20261005-performance-issues.zh-CN.md)。

2026-10-03 并发审计：`CacheKeyOperations` 统一同键物理写顺序、写准入与非递归完成；`InMemoryFencedStateStore` 只组合本地 ownership 并原子验证/写入；PostgreSQL Adapter 保留 epoch 历史并在锁后重查幂等收据。`KafkaRpcTimeoutWheel` 按令牌回收记录，`KcpDispatch` 将外部调用移出调度锁。运行时依赖方向不变。`zero-benchmarks` 新增仅用于证据的 `zero-room` 依赖及 `RoomCommandAllocationProbe`，运行时不得反向依赖。常改位置、行为与风险见[迁移说明](migrations/20261003-concurrency-async-performance.zh-CN.md)。

2026-09-30 易用性基础：`zero-core/config/ConfigLookup` 与 `SourcedZeroConfig` 统一候选读取及来源；runtime 的 `RuntimeAssemblyPlan.configuration` 保存同次解析的安全快照，`RuntimeAssemblyDiagnosis` 统一生成入口。`zero-codegen/scaffold/ScaffoldCatalogFile` 显式读取版本化 JSON，并贯通 CLI、生成、升级。依赖方向不变（codegen → runtime → core），核心不引入 JSON/驱动；常改位置为上述类型、ScaffoldAssemblyRenderer 和 templates。来源优先级与公共 API 风险见[迁移说明](migrations/20260930-flexibility-foundation.zh-CN.md)。

2026-09-30 通用 ownership 基础设施：`zero-ownership` 定义资源 generation、进程 incarnation、lease/epoch、fenced state CAS、requestId 幂等、owner 路由、带 checkpoint 元数据的迁移恢复及有界容量契约，并提供仅用于单进程原型/测试的内存实现。`zero-ownership-postgresql` 独立实现 ownership/state/migration/route 存储，复用应用提供的 DataSource 和 payload codec；JDBC 驱动仅由该 Adapter 引入。依赖方向为可选业务/组合根 → ownership API，PostgreSQL Adapter → ownership API；核心、Room、World 不反向绑定具体存储或彼此依赖。常见修改位置是 `zero-ownership`、`zero-ownership-postgresql` 与迁移说明。单实例外部测试已通过；schema migration 生命周期、数据库复制集切换、消息 transport、跨机房及生产容量仍需应用选择并验证，生产就绪为 false。

2026-09-28 高级 KCP：`zero-net-kcp` 在 ZKCP v1 数据面提供可插拔 HMAC/ChaCha20-Poly1305/AES-GCM、XOR/Reed-Solomon FEC、挑战响应路径验证和有界租约；`KcpSessionStore`/`KcpSessionCoordinator` 提供冻结、迁移、代际 fencing，`zero-net-kcp-redis` 为可选 Redis Lua 适配。`zero-runtime-kcp` 可注入会话 SPI。密钥仍只经已认证控制面传递，跨节点目标重建必须由应用安全传递新票据。
`KcpProfile/KcpTuning/KcpLimits/KcpTimeouts` 提供场景和分组设置；`KcpConnectInfo` 是可信控制面描述；`KcpClient/KcpRecovery` 完成受管 Java 接入和显式恢复/回退。
`KcpScheduler` 管理有界截止索引，`KcpRetainedFrame` 在整帧实际释放时回收预算；双端复用 `KcpDispatch` 和段校验。常改位置为两个模块、examples/kcp-tcp-login 和[场景指南](guides/kcp-scenarios.zh-CN.md)。
风险包括时限调度、共享缓冲生命周期、业务重放和可选资源依赖；Redis 适配器故障时必须 fail-closed。

`zero-runtime-kcp -> zero-runtime-monitor` 为 optional 编译依赖，不向消费者传递。`KcpRuntimeMonitoring` 隔离可选监控类的加载；没有该依赖时最小 `KcpRuntime.module(...)` 正常启动，没有显式安装监控 provider 时不创建采样任务。应用可显式依赖并安装监控模块，或直接使用 `KcpServer.watch(...)` 注入自己的快照消费者。`KcpOptionalDependenciesTest` 用隔离类路径验证缺少全部日志/监控模块的实际启动与关闭。

2026-09-28 KCP 入口：新增 `zero-net-kcp -> zero-net -> protocol/event/security/core`，第三方 `kcp-base` 仅在 Adapter 中引入。
`KcpServer` 负责服务生命周期与组合根 API，`KcpSessions` 负责 TCP 授权/票据注册，`KcpSession` 负责单 EventLoop 算法，
`KcpConnection` 提供线程安全业务句柄，`KcpDispatch` 管理有界有序回调，`KcpBudget` 管理发送预留，
`KcpDatagramCodec` 管理认证线格式和重放窗口，`KcpOptions`/`KcpTicket` 是配置/凭证。
共享 IO 通过 `NettyIoResources.bindDatagram` 接入；禁止 `zero-net`、`zero-core` 反向依赖 KCP Adapter 或业务 BO。
常见修改位置是该模块主代码、测试及 [KCP 契约](reference/kcp-transport-contract.zh-CN.md)；主要风险是密钥下发、
地址绑定、异步队列预算及回退重复请求，不应自动重放业务或使用第三方自建线程池。

2026-09-27 codegen 入口：`CodegenProjectConfig` 读取 CLI/GUI 共用工程设置；`CodegenExecution` 协调只读预览、检查和执行；
`SiProtocolProjectParser` 登记全工程符号，`SiProtocolDslParser` 解析显式 `@id(...)`。
`DefaultCodeGenerator.plan` 只渲染；`GeneratedOutputPlan` 负责文件索引；`ManagedOutput` 负责摘要归属与过期计划；
`OutputManifest`、`OutputTransaction`、`OutputFiles` 分别管理清单、加锁恢复、底层文件操作。
依赖方向仍为 codegen → runtime/protocol；Gson 从测试依赖提升为 codegen 的 JSON 配置依赖，不引入核心模块。
禁止生成器反向调用业务 BO 或修改 DSL；未完成事务必须先恢复，手改生成物和 BOImp 不得自动清理。
行为、目标支持与验证边界见[codegen 迁移说明](migrations/20260927-codegen-generalization.md)。


性能增量入口（2026-09-23）：`zero-event/bus/InMemoryEventBus` 负责单版本注册快照和异步续调；
`zero-aoi/ObserverState` 保存观察者代次和原始序号，候选工作区由 `InMemoryAoiIndex` 管理；
`zero-protocol/buffer/ReadOnlyZeroBuffer` 适配只读输入，`ProtocolCodec.decodeView` 提供自定义 codec 默认回退，
Java dispatcher 模板生成 `dispatchFrame`。`LocalRankingService` 维护最多 100 引用的单项 Top 缓存。
模块依赖、业务执行域不变；主要风险为阶段交接、借用内容稳定性与回调重入，详见[增量迁移](migrations/20260923-performance-incremental.md)。

本文给出 zeroServer 当前公开模块的职责、依赖方向、核心入口、常见修改位置、禁止依赖与风险边界。模块、包结构、核心入口或依赖方向发生变化时，应同步更新本文和对应测试。

## B3a 钱包账本接入（2026-10-24）

| 模块 / 入口 | 职责与依赖 | 风险边界 |
| --- | --- | --- |
| `zero-game-persistence` / `WalletCommand`、`PersistentWallet`、`WalletTransactionPort` | 定义金额、方向、复合幂等键、异步钱包业务端口；不依赖 Mongo driver | 端口只表达原子边界，不保证具体拓扑；所有 Adapter 必须实现收据查询；未知结果不得换键重试 |
| `zero-game-persistence-mongo` / `MongoWalletTransactions` | 检查副本集，事务内更新账户、账本、收据和 outbox；使用 snapshot/majority | 单节点副本集只证明事务 API 和重启恢复，不代表选举故障切换或生产耐久性 |
| `zero-game-persistence` / `OutboxStore`、`OutboxDispatcher`、`WalletChangedEvent` | 定义 outbox claim/lease/fencing、broker receipt、事件摘要和非资产投影/失败隔离端口；不依赖具体 provider | 至少一次发送；PUBLISHED 不代表消费者完成；未知结果按原 eventId 核验 |
| `zero-outbox-kafka` / `KafkaWalletChangedPublisher`、`KafkaWalletChangedConsumer`、`WalletChangedEventCodec` | Kafka 独立 producer/consumer Adapter，手动 offset、稳定 key、严格 schema 和失败隔离；依赖 zero-game-persistence、zero-log、zero-monitor、Kafka/Gson | consumer poll owner 与受管 IO 工作分离，暂停分区持续心跳；已验证隔离单 broker，生产认证/容量与真实多成员时序不外推 |
| `zero-game-persistence-mongo` / `MongoWalletOutboxStore`、`MongoWalletChangeProjection`、`MongoWalletConsumerFailures` | Mongo server-time lease、v2 启动阻断、inbox+观察投影事务、毒消息持久隔离 | 不自动迁移 B3a 数据；跨文档资产副作用不在本轮 |
| `prototype-application` / `WalletLedgerRequirementUseCase`、`GenerationReadinessUseCase` | 将 `economy.wallet` 绑定到 `account-wallet-mongo-replica-set-v1`，阻断缺少账号身份或验收场景的蓝图 | 选项/能力声明不能替代真实消息消费者和跨服 owner |
| `prototype-infrastructure` / `AccountProjectRenderer`、`wallet_renderer_support.dart` | 生成 Mongo 钱包组合根、wallet.query/result 协议、客户端 grant 拒绝、来源和依赖闭包 | 生成工程仍需仓库外 Maven 与真实 Mongo 验收；凭据不进入蓝图 |

依赖方向：`prototype-infrastructure -> prototype-application -> prototype-domain`；生成工程 vendor 快照编译 `zero-game-persistence -> zero-player` 和 `zero-data-mongo -> zero-data + zero-data-json + mongodb-driver-sync`；业务专用 `zero-game-persistence-mongo -> zero-game-persistence + mongodb-driver-sync`。`zero-core` 不依赖钱包或 Mongo driver。

## 2026-10-15 独立项目向导

`tools/prototype-wizard/` 和 `tools/prototype-desktop/` 是框架仓库内独立维护的工具工程，不进入 zeroServer 运行时 Reactor，也不改变核心模块依赖方向。

| 入口 / 常见修改位置 | 职责与依赖 | 风险边界 |
| --- | --- | --- |
| `tools/prototype-wizard/WizardSchema`、`WizardModels` | CLI、REST、Flutter 共用的版本化问答与 plan 契约 | schema、状态和生成请求变更需要迁移说明与跨端契约测试 |
| `tools/prototype-wizard/WizardConfigurationCatalog` | 为选项提供真实属性、API 参数和应用绑定草案；关联依赖与实现范围 | 不读取凭证、不创建外部资源；`draft.*` 不得冒充运行时属性 |
| `tools/prototype-wizard/ComponentSources` | 本地模板扫描和公共 GitHub `wizard.catalog.json` 元数据读取 | 远端只允许受限 JSON；不执行远端代码；私有仓库后置 |
| `tools/prototype-wizard/WizardEngine` | 解析模板、模块、配置草案和缺失能力；统一推导存储/缓存组件 | 区分框架缺失与生成器未装配；两类均在 plan/generate 阻塞 |
| `tools/prototype-wizard/WizardService`、`WizardCli` | loopback REST、交互 CLI、JSON plan 和生成任务 | 当前无用户鉴权和多用户队列；默认只监听本机 |
| `tools/prototype-desktop/lib/main.dart` | 桌面问答、互斥展开与点击选中、plan 缺口表和任务状态 | UI 不复制生成规则；服务 URL 可配置持久化，默认 loopback |
| `tools/prototype-desktop/lib/wizard_shell.dart`、`wizard_detail_view.dart` | 响应式步骤导航、结构化配置/依赖/实现范围渲染 | 配置是草案；敏感值遮蔽，生产值需应用绑定 |

2026-09-30 灵活性增量：`zero-runtime/config` 新增 `RuntimeConfigDiagnostics` 安全有效配置视图；`zero-codegen/scaffold` 以 `ScaffoldComponentDefinition` 统一 Provider、坐标、安装表达式和配置样例，并支持应用显式目录。依赖方向不变；配置诊断不创建资源，脚手架目录不扫描 classpath。

2026-09-30 ownership / 迁移恢复增量：新增中立 `zero-ownership`，提供资源 generation、进程 incarnation、lease epoch fencing、可选 owner 路由、状态版本 CAS、requestId 幂等、带 schema/codec 元数据的可恢复迁移状态机、显式 `FailoverCoordinator` 和无后台线程的有界容量预算/状态装饰器。该模块仅依赖 `zero-core` 与 JDK，不绑定 World、Room、PostgreSQL、Kafka、Nacos 或监控；业务绑定和生产持久化必须由应用显式装配的 Adapter 完成。当前内存实现只用于本地原型和契约测试，productionReady=false。

2026-09-22 常见修改入口：`zero-rpc-kafka/KafkaRpcConsumerBatch` 在 consumer 线程管理批次异步确认与重平衡；
`zero-runtime-kafka/KafkaRuntime.module(properties, verifier)` 注入应用安全验证器；
`NettyHttpServer` 使用请求级验证身份；`PrometheusHttpEndpoint` 接收外部异步执行器和可选 token。
依赖方向不变，安全验证材料由应用持有。RPC 重投与鉴权配置风险见[迁移说明](migrations/20260922-security-storage-concurrency.md)。

性能路径入口：`zero-actor/scheduler/ExecutorActorScheduler` 维护分段 lane 队列，
`OrderedActorHandlers` 负责有序注册快照；`zero-aoi/SpatialGrid` 负责空间桶，
`InMemoryAoiIndex` 负责实体和观察者增量；`zero-protocol/codec/EncodingWriters` 负责同步编码临时缓冲复用，
`buffer/NativeMemoryZeroBuffer` 负责显式 native 生命周期。以上辅助类均为包内实现，无新增模块依赖。
常见风险是 lane 回收竞态、网格边界漏查和缓冲借用视图逃逸，详见[迁移说明](migrations/20260922-performance-feedback.md)。

## 1. 总体分层与依赖方向

zeroServer 的服务端实现基础由“游戏专用运行时内核 + Starter / Adapter 生态”组成；整体产品还包含需求、规划与工程生成职责。依赖只能从上层指向下层抽象，核心模块不感知具体中间件。

```mermaid
flowchart TB
    APP["业务应用 / 运营 API"] --> STARTER["zero-server-starter"]
    APP --> PROD["zero-server-starter-production"]
    APP --> INTEGRATIONS["zero-runtime-bootstrap / 所选 zero-runtime-* 集成模块"]
    INTEGRATIONS --> RUNTIME["zero-runtime"]
    PROD --> STARTER
    PROD --> INTEGRATIONS
    INTEGRATIONS --> ADAPTERS["各自的端口与 Adapter"]
    STARTER --> GAME["zero-game / zero-player / zero-scene"]
    STARTER --> INFRA["zero-net / zero-rpc / zero-data / zero-cache / zero-log / zero-monitor / zero-gm / zero-hot-update"]
    ADAPTERS --> INFRA
    GAME --> FOUNDATION["zero-event / zero-actor / zero-protocol"]
    INFRA --> FOUNDATION
    PROTOCOL_ADAPTERS["zero-protocol-json"] --> FOUNDATION
    FOUNDATION --> CORE["zero-core"]
    RUNTIME --> CORE
    BENCH["zero-benchmarks（显式 profile）"] --> PROD
```

硬边界：

- `zero-core` 不依赖 Netty、Kafka、MongoDB、Redis、PostgreSQL、Nacos、日志实现或监控实现。
- `zero-runtime` 的非测试直接依赖必须且只能是 `zero-core`；它不扫描 classpath，也不反向依赖 Starter、Adapter 或业务模块。
- `zero-event`、`zero-protocol`、`zero-actor` 只建立在核心抽象之上，不绑定具体基础设施。
- `zero-protocol-json` 是可选协议适配层，依赖 `zero-protocol` 和 Gson，不由 foundation 反向依赖。
- `zero-rpc`、`zero-data` 提供中立抽象；具体实现位于 `zero-rpc-kafka`、`zero-data-*`。
- 默认 `zero-server-starter` 保持无外部中间件可运行；真实 Adapter 由业务项目或 `zero-server-starter-production` 显式接入。
- 业务代码不得自行创建线程池；执行域由 bootstrap 集成统一装配，受管调度器由对应组合根管理。
- 玩家、场景等核心状态遵循 Actor / lane 线程绑定；跨 Actor 修改通过消息完成。
- `zero-benchmarks` 是显式启用的证据叶子，任何运行时模块都不得反向依赖它。

## 2. 构建与版本模块

| 模块 | 职责 | 核心入口 / 修改位置 | 禁止依赖与主要风险 |
| --- | --- | --- | --- |
| `zero-parent` | Java 21、插件版本、测试与质量 profile 的统一父 POM | `zero-parent/pom.xml` | 修改编译器、Surefire、Failsafe、Checkstyle、PMD、SpotBugs、JaCoCo 会影响全部模块 |
| `zero-bom` | 对外提供 zeroServer 模块版本对齐 | `zero-bom/pom.xml` | 不承载运行时代码；新增模块后要同步依赖管理 |

## 3. 核心内核与基础抽象

| 模块 | 职责 | 核心入口 | 常见修改位置 | 禁止依赖与主要风险 |
| --- | --- | --- | --- | --- |
| `zero-security` | 传输中立的认证、重放、TLS 材料、安全上下文与 OIDC 边界契约 | `AuthenticationProvider`、`SecurityContext`、`ReplayProtection`、`TlsMaterialProvider`、`SecurityChain`、`OidcAdapter`、`OidcTokenVerifier`、`OidcSessionBinder` | `zero-security/src/main/java/group/zn/zero/security` | 仅依赖 `zero-core`；OIDC provider、discovery、JWKS 和会话绑定必须显式注入；不内置账号/JWT/证书供应商，敏感字段禁止进入上下文 |
| `zero-runtime` | 显式组件选择、typed config、有效配置诊断、依赖图、事务式生命周期、健康、安全诊断与共享能力模型 | `RuntimeAssembler`、`RuntimeComposition`、`RuntimeConfigDiagnostics`、`GameRuntime`、`ComponentCatalog`、`RuntimeProfile`、`RuntimeCapabilityModel` | `zero-runtime/src/main/java/group/zn/zero/runtime` | 只依赖 `zero-core`；禁止 classpath 自动装配和具体端口/Adapter 依赖；配置诊断不创建 provider 或资源 |
| `zero-event` | 事件总线、优先级、拦截、死信和显式单处理器有界重试；无通用自动重放/持久幂等 | `EventBus`、`InMemoryEventBus`、`RetryingEventHandler`、`EventInterceptor` | `zero-event/src/main/java/group/zn/zero/event`；终止/拒绝边界测试及 runtime-event 集成测试 | 仅依赖 core；不绑定消息队列、不创建执行器；策略在失败完成路径同步判断，实际重试由注入域执行 |
| `zero-protocol` | 协议模型、注册表、frame 与 codec SPI，以及无第三方依赖的 Protobuf 反射适配 | `ProtocolCodec`、`ProtocolFrameCodec`、`ProtocolRegistry`、`ProtocolDefinition`、`ProtobufProtocolCodec` | `zero-protocol/src/main/java/group/zn/zero/protocol` | 依赖 `zero-core`，显式释放原生内存时另需可选 JNA；协议 ID、wire format、兼容策略与编解码变化会影响客户端和跨服通信；codec 只负责格式边界，不负责 handler 绑定 |
| `zero-protocol-json` | 基于 Gson 的可选 JSON payload 编解码适配器 | `JsonProtocolCodec` | `zero-protocol-json/src/main/java/group/zn/zero/protocol/codec`、`zero-protocol-json/src/test` | 依赖 `zero-protocol` 与 Gson；必须由应用或生成器显式接入，JSON codec 只负责格式边界，不负责 handler 绑定 |
| `zero-codegen` | 协议 DSL 解析与 Java / C# / TypeScript / GDScript 代码生成，以及按统一元数据目录生成项目脚手架 | `ProtocolCodegenCli`、`DefaultCodeGenerator`、`ProtobufCodegenRunner`、`ProjectScaffoldCli`、`ScaffoldSelections`、`ScaffoldComponents`、`ScaffoldProtobufSupport`、`ScaffoldKcpSupport`、`ScaffoldUpgradeService` | `zero-codegen/src/main/java/group/zn/zero/codegen`、`scaffold`、`src/main/resources/codegen`、`zero-codegen/src/test` | 依赖 runtime/protocol，不依赖 net/logic；组件 ID、Provider、坐标、安装表达式和配置样例必须来自同一定义；未知或冲突目录项在写盘前失败；协议生成与 scaffold ownership 独立，protoc 及客户端产物仍需真实工具链验证 |
| `zero-actor` | Actor 地址、lane key、调度、路由与跨 Actor 消息抽象 | `ActorScheduler`、`ExecutorActorScheduler`、`LocalActorScheduler`、`ActorRouteResolver` | `zero-actor/src/main/java/group/zn/zero/actor` | 禁止直接绑定 RPC、Netty 或中间件；调度、队列、线程归属和背压是关键性能路径 |
| `zero-ownership` | 跨进程 ownership、epoch fencing、可选 owner 路由、状态 CAS/幂等、迁移恢复、故障转移编排和有界容量治理中立契约 | `OwnershipStore`、`OwnershipRouter`、`FencedStateStore`（含纯收据查询）、`StateCommitKey`、`StateCommitReceipt`、`OwnedStateService`（纯业务状态变更/原响应）、`MigrationStore`、`FailoverCoordinator`、`CapacityBudget`、`CapacityBoundStateStore` | `zero-ownership/src/main/java/group/zn/zero/ownership` | 仅依赖 `zero-core` 与 JDK；禁止绑定 World/Room 或具体数据库、消息队列、监控；内存实现不代表生产分布式一致性；通用Service生成组合根接线仍未完成 |
| `zero-ownership-postgresql` | 通过应用拥有的DataSource实现同事务租约fence、状态CAS与历史收据、权威路由/迁移存储 | `PostgresqlOwnershipDatabase`、`PostgresqlOwnershipStore`、`PostgresqlFencedStateStore`、`OwnedStatePayloadCodec`、`PostgresqlStateStorageLimits`/`Usage` | `zero-ownership-postgresql/src/main/java/group/zn/zero/ownership/postgresql` | 依赖ownership与PG JDBC；不拥有传入DataSource生命周期。新业务状态/原响应codec必须显式选择，不能解释旧String状态；表族状态/收据预算由同事务触发器维护，满额不自动淘汰；无自动内存回退 |
| `zero-world` | Actor-owned 本地 world/shard、实体归属、迁移状态机、不可变查询快照与低基数观测最小切片 | `LocalWorldService`、`World`、`Shard`、`Entity`、`Migration` | `zero-world/src/main/java/group/zn/zero/world` | 仅依赖 `zero-actor`；禁止 RPC、数据库、缓存、网络、执行器和高基数指标；不包含跨进程迁移 |

## 4. 游戏业务抽象

| 模块 | 职责 | 核心入口 | 常见修改位置 | 禁止依赖与主要风险 |
| --- | --- | --- | --- | --- |
| `zero-game` | 游戏请求上下文、执行域、本地及显式受管异步 Actor 网关 | `GameRequestContext`、`GameExecutionDomain`、`GameActorGateway`、`ManagedGameActorGateway` | `zero-game/src/main/java/group/zn/zero/game`；受管准入/身份/完成测试及 Kafka/Nacos 外测 | 生产依赖方向不变；不引入具体存储或传输，不关闭借用资源；异步解析无跨调用 FIFO，不等于 owner 路由；runtime-bootstrap 仅新增 test 依赖 |
| `zero-player` | 登录、精确会话登出、UID 解析、玩家资料与在线玩家服务抽象 | `PlayerService`、`LocalPlayerService`、`PlayerLogoutRequest`、`MissingPlayerPolicy`、`PlayerUidResolver` | `zero-player/src/main/java/group/zn/zero/player` | 玩家状态绑定 player actor；sessionId 防止旧连接删除替换会话；默认拒绝缺失档案，原型显式选择 CREATE_DEFAULT；认证授权由业务提供 |
| `zero-game-persistence` | principal/UID 双向 CAS 映射、复用 zero-player 档案、单文档 matchId 结算与参与者查询 | `PersistentPlayerIds`、`PersistentProfiles`、`PersistentSettlements`、`GameRepositories` | `zero-game-persistence/src/main/java/group/zn/zero/game/persistence` | 通过注入的 Repository 异步访问；UID 预留与身份绑定不是跨文档原子事务，结算不含资产发放，Mongo 实例/集群行为需按部署验证 |
| `zero-scene` | 场景进入、离开、实体状态、位置与移动抽象 | `SceneService`、`LocalSceneService`、`SceneEnterRequest`、`SceneMoveRequest` | `zero-scene/src/main/java/group/zn/zero/scene` | 场景状态默认绑定 scene actor；AOI、跨服迁移和广播一致性不应塞入本地参考实现 |
| `zero-aoi` | 单 owner 内存 AOI 索引、可见集合与可见性事件最小运行时 | `AoiIndex`、`InMemoryAoiIndex`、`VisibilityEvent` | `zero-aoi/src/main/java/group/zn/zero/aoi` | 仅为 local/minimum-slice；禁止具体中间件、网络写入和跨服迁移；生产容量未证明 |
| `zero-state-sync` | snapshot/delta envelope、状态版本与 baseline 重同步判定最小运行时 | `SyncEnvelope`、`InMemoryStateSync` | `zero-state-sync/src/main/java/group/zn/zero/statesync` | 仅为 local/minimum-slice；不冻结客户端协议、不负责业务规则或跨服一致性 |
| `zero-frame-sync` | 固定帧时钟、输入收集、迟到/缺失策略、确定性帧提交与广播的本地最小运行时 | `FrameMatchRuntime`、`FrameMatchConfig`、`FrameInput`、`FrameCommitted` | `zero-frame-sync/src/main/java/group/zn/zero/framesync` | 仅为 local/minimum-slice；单 lane、有界输入；接入层断线必须调用 leave(uid)；不包含 rollback、回放、真实传输或生产容量证明 |
| `zero-npc` | Actor-owned zone NPC lifecycle、behavior state 与 bounded tick/degradation 的本地最小运行时 | `LocalNpcZone`、`ZoneActor`、`NpcSnapshot`、`TickBudget`、`BehaviorAdapter` | `zero-npc/src/main/java/group/zn/zero/npc` | 仅依赖 `zero-actor`；禁止 Starter、网络、中间件、线程池和阻塞 adapter；仅证明 local/minimum-slice，不包含完整 AI、持久化、跨服或生产容量 |
| `zero-ranking` | 线程安全的本地排行榜与赛季：锁内状态提交、锁外通知；顺序业务显式选择 Actor lane | `RankingService`、`LocalRankingService`、`RankSnapshot` | `zero-ranking/src/main/java/group/zn/zero/ranking` | 仅依赖 `zero-actor`；无内部 executor、middleware 或具体 adapter；local slice，不包含 Redis、跨服或奖励发放 |
| `zero-room` | 本地内存房间生命周期、成员状态、广播、结算与有界事件历史 | `LocalRoomService`、`RoomState`、`RoomSnapshot`、`RoomEventHistory` | `zero-room/src/main/java/group/zn/zero/room` | 仅依赖 `zero-actor`；通知失败不回滚提交，历史可配且显式标记缺口；不包含持久日志、匹配或跨服 |
| `zero-logic` | 逻辑会话和端到端业务夹具 | `LogicSession`、`LogicSessionManager`、`LocalLogicExample` | `zero-logic/src/main/java/group/zn/zero/logic` | 主要用于本地示例与测试夹具，不应成为具体游戏业务的巨型公共模块 |

## 5. 网络、RPC、数据与缓存

| 模块 | 职责 | 核心入口 | 常见修改位置 | 禁止依赖与主要风险 |
| --- | --- | --- | --- | --- |
| `zero-net` | TCP / UDP / HTTP / WebSocket、frame 编解码、IO 资源拥有权、连接生命周期、准入与限流 | `NettyIoResources`、`NettyTcpServer`、`NettyUdpServer`、`NettyHttpServer`、`NettyWebSocketServer`、`NettyWebSocketConnection`、`ProductionNetworkLifecycle` | `zero-net/src/main/java/group/zn/zero/net` | IO 线程禁止执行阻塞业务；借用组由组合根关闭，各 server 独立关闭连接和出站预算；WebSocket 帧/分片预算与关闭失败语义需保持有界 |
| `zero-rpc-common` | 最小 RPC 调用契约与调用模式 | `RpcClient`、`RpcCallOptions`、`RpcCallMode`、`RpcResult` | `zero-rpc-common/src/main/java/group/zn/zero/rpc/common` | 禁止绑定 Kafka 或服务发现；公共调用语义变化会影响所有 transport |
| `zero-rpc` | 服务描述、绑定、路由、codec、transport SPI、实际工作预算与远程 Actor 桥接 | `RpcClientFactory`、`RpcServiceBinder`、`RpcTransport`、`RpcWorkScope`、`RpcRemoteActorGateway` | `zero-rpc/src/main/java/group/zn/zero/rpc` | 禁止反向依赖 `zero-rpc-kafka` 或 Nacos；超时、幂等、路由和 request/response 语义属于高风险契约 |
| `zero-rpc-kafka` | Kafka RPC envelope、gateway、pending 请求与超时轮 | `KafkaRpcAdapter`、`KafkaRpcClientFactory`、`ApacheKafkaRpcMessageGateway`、`KafkaRpcSettings` | `zero-rpc-kafka/src/main/java/group/zn/zero/rpc/kafka` | 必须保持 `correlationId`、`replyTopic`、`traceId`、`timeoutAt` 等语义；关注资源关闭、积压和过期拒绝 |
| `zero-data` | Repository / DataService、对象映射、持久化调度与线程绑定 | `Repository`、`CrudRepository`、`DataService`、`PersistenceManager` | `zero-data/src/main/java/group/zn/zero/data` | 禁止依赖具体数据库；存储格式、版本 CAS、脏数据追踪和落库失败策略不可隐式改变 |
| `zero-data-mongo` | MongoDB envelope 存储与健康检查 | `MongoDataAdapter`、`MongoDriverEnvelopeStore`、`MongoDriverSettings` | `zero-data-mongo/src/main/java/group/zn/zero/data/mongo` | 驱动配置、超时、对象映射和版本一致性需真实环境验证 |
| `zero-data-redis` | Redis 数据 envelope、追加式 journal 与健康检查 | `RedisDataAdapter`、`RedisDriverEnvelopeStore`、`RedisDriverClientFactory` | `zero-data-redis/src/main/java/group/zn/zero/data/redis` | 不与缓存职责混淆；连接、Lua / CAS、key 规范和故障恢复需单独验证 |
| `zero-data-postgresql` | PostgreSQL JDBC envelope 存储与健康检查 | `PostgresqlDataAdapter`、`PostgresqlDriverEnvelopeStore`、`JdbcConnectionFactory` | `zero-data-postgresql/src/main/java/group/zn/zero/data/postgresql` | 关注连接管理、事务、SQL 方言、超时和资源关闭 |
| `zero-cache` | L1 / L2 cache-aside、加载协调、版本、失效与统计 | `CacheService`、`LayeredCacheService`、`CacheStore`、`RedisDistributedCacheService` | `zero-cache/src/main/java/group/zn/zero/cache` | 缓存不能成为主数据真相；key、TTL、版本、击穿/穿透保护和降级语义变化需并发验证 |
| `zero-discovery` | 中立服务发现接口、模型和本地实现 | `ServiceDiscovery`、`InMemoryServiceDiscovery` | `zero-discovery/src/main/java/group/zn/zero/discovery` | 不依赖 Nacos 或 RPC |
| `zero-rpc-discovery` | 服务发现到 RPC 的中立映射 | `ServiceDiscoveryRpcServiceResolver`、`NacosRpcMetadataMapper` | `zero-rpc-discovery/src/main/java/group/zn/zero/rpc/discovery` | 不引入 Nacos SDK；mapper 名称保留既有命名 |
| `zero-discovery-nacos` | Nacos 服务发现和配置映射 | `NacosDiscoveryFactory`、`NacosDiscoveryAdapter`、`NacosNamingServiceFactory` | `zero-discovery-nacos/src/main/java/group/zn/zero/discovery/nacos` | 单向依赖中立 discovery；注册、续约、摘除、鉴权和网络故障需真实环境验证 |

## 6. 日志、监控、GM 与热更

| 模块 | 职责 | 核心入口 | 常见修改位置 | 禁止依赖与主要风险 |
| --- | --- | --- | --- | --- |
| `zero-log` | 结构化日志、字段校验、敏感字段策略、标识符脱敏、Trace context/span 与 sink 抽象 | `LogAppender`、`LogPipeline`、`LogSink`、`LogRecordValidator`、`TraceRuntime`、`TraceOperationOwner`、`TraceContextPropagator`、`OtlpTraceExporter` | `zero-log/src/main/java/group/zn/zero/log` | 业务组件优先依赖 `LogAppender`，只有顶层装配持有 terminal `LogSink`；Trace exporter 失败不得阻塞关键路径，禁止泄漏凭据和原始敏感标识 |
| `zero-log-otlp-http` | 可选本机 Collector 的 OTLP/HTTP JSON 传输 | `OtlpHttpTransport` | `zero-log-otlp-http/src/main/java/group/zn/zero/log/otlp/http` | 仅依赖 `zero-log` 和 Gson，组合根按服务选择、限制发送数并关闭；仅固定回环端点和固定追踪字段 |
| `zero-monitor` | 指标注册、Prometheus 导出、Grafana 模板、告警规则与系统指标 | `MonitorRuntime`、`MetricRegistry`、`PrometheusExporter`、`AlertEvaluator` | `zero-monitor/src/main/java/group/zn/zero/monitor`、`config/monitoring` | 标签必须有界，避免高基数；告警阈值需按工作负载校准，不应声称默认值适合所有生产环境 |
| `zero-gm` | GM DSL、命令注册、dry-run、审批状态、审计归因与执行结果 | `GmCommandDsl`、`GmCommandExecutor`、`GmAuditHook`、`GmResponse` | `zero-gm/src/main/java/group/zn/zero/gm` | 真实后台需自行接入认证、RBAC、IP 白名单和审批持久化；所有操作必须可审计且失败不可伪装成功 |
| `zero-gm-rest` | 上层 REST transport boundary：请求预算、最小路由、应用身份注入和稳定错误响应 | `GmRestTransportAdapter`、`GmIdentityProvider`、`GmTransportRequest` | `zero-gm-rest/src/main/java/group/zn/zero/gm/rest` | 只提供适配边界，不内置身份、JWT、RBAC、审批、HTTP server 或持久化；依赖 `zero-gm` 与 `zero-net`，不能反向改变 GM 核心 |
| `zero-hot-update` | 配置、集群、活动插件与受控 CGLIB 热更边界 | `HotUpdateLevel`、`HotUpdateRequest`、`RemoteConfigManager`、`DefaultClusterConfigCoordinator`、`ClassLoaderActivityPluginLoader`、`ManagedCglibPatchService` | `zero-hot-update/src/main/java/group/zn/zero/hotupdate` | provider、集群协调、ClassLoader 和 CGLIB 均需显式装配；失败补偿/回滚不承诺网络分区下严格原子，核心结构变更必须拒绝 |

## 7. 装配、示例与性能证据

| 模块 / 目录 | 职责 | 核心入口 | 常见修改位置 | 禁止依赖与主要风险 |
| --- | --- | --- | --- | --- |
| `zero-server-starter` | 全量本地组合、配置热更和受管调度 | `LocalRuntime`、`LocalRuntimeBuilder`、`ZeroServerApplication`、`ZeroServerTcpApplication` | `zero-server-starter/src/main/java/group/zn/zero/starter` | 便利组合包并非最小依赖入口；默认路径无外部服务 |
| `zero-server-starter-production` | 全量生产便利组合 | `ZeroProductionRuntimeBuilder`、`ZeroProductionRuntimeFactory` | `zero-server-starter-production/src/main/java/group/zn/zero/starter/production` | 委托独立 ProductionAssembly 和各集成模块；选择少数组件不裁剪这个全量包 |
| `zero-benchmarks` | JMH 微基准与方向性成本证据 | `LogFieldsBenchmark`、`MetricLabelsBenchmark`、`ProductionNetworkObserverBenchmark` | `zero-benchmarks/src/main/java/group/zn/zero/benchmark` | 只通过 `-Pbenchmarks` 启用；结果不能直接解释为生产吞吐或容量承诺 |
| `examples/` | 可独立构建运行的最小示例 | 各示例 `*Application` 与 README | `examples/<example>` | 示例默认使用 local/prototype 能力；生产部署必须显式配置安全、容量和真实 Adapter |
| `templates/` | 七类业务模板和按需 runtime 模板 | `RuntimeAssembly.java`、`README.md.tpl`、`BUSINESS_GUIDE.md.tpl`、`COMPONENTS.md.tpl` | `templates/<template>`、`zero-codegen/.../scaffold` | 组件选择决定依赖与装配；协议生成器仅在构建插件中；批量验证生成与依赖闭包 |
| `scripts/` | 本地诊断、生成、结构检查、统一验收与批量验证 | `ZeroLocalDoctor.java`、`ZeroStage0Acceptance.java`、`NewLocalGame.java`、`RunLocalPrototype.java`、`GenerateKubernetesResources.java`、`VerifyLocalScaffolds.java` | `scripts/*.java` | 脚本不应依赖私有协作材料或本机绝对路径；生成操作必须限定输出目录并避免覆盖未知文件；Kubernetes 输出需通过 Helm lint/template 和隔离集群验证 |

### 7.1 可独立消费的装配模块

当前根 Reactor 共 61 个默认模块（benchmark 仅由显式 profile 启用）。新增集成层放置端口能力键和 provider；端口与纯 Adapter 不反向依赖 runtime。

| 模块 | 职责 / 入口 |
| --- | --- |
| `zero-runtime-bootstrap` | 配置、受管执行器与最小组合入口 `RuntimeBasics` |
| `zero-runtime-event`、`zero-runtime-actor`、`zero-runtime-protocol` | 事件、Actor、协议的本地集成 |
| `zero-runtime-rpc`、`zero-runtime-data`、`zero-runtime-cache` | RPC、持久化/命名 Repository 来源及角色目录、缓存集成 |
| `zero-runtime-log`、`zero-runtime-monitor`、`zero-runtime-discovery` | 日志、监控、本地发现集成 |
| `zero-runtime-production` | 无驱动依赖的 `ProductionAssembly`、配置、启动预算、诊断与周期 resilience 契约 | `ProductionAssembly`、`ProductionAdapterLifecycle`、`ProductionStartupBudget`、`RuntimeAdapterHealth`、`RuntimeAdapterRecovery`、`RuntimeAdapterBudget`、`RuntimeAdapterResilience` |
| `zero-runtime-kafka`、`zero-runtime-mongo`、`zero-runtime-redis` | 各自 Adapter provider、健康与资源管理 |
| `zero-runtime-postgresql`、`zero-runtime-nacos`、`zero-runtime-net` | 各自 Adapter provider、健康与资源管理 |

这些集成模块不能依赖 Starter 或无关的真实 Adapter。完整选择示例见[按需装配指南](guides/modular-composition-guide.zh-CN.md)。

`zero-runtime-net` 的生命周期 provider 仅要求 `RuntimeBasics.CONFIG` 与 `RuntimeBasics.EXECUTORS`；中立能力模型与实际 descriptor 保持一致。该模块不传递依赖 runtime-log/runtime-monitor；可选 `ProductionNetworkTelemetryObserver` 使用 optional 的 zero-log/zero-monitor，由消费者显式声明。常改入口为 `NetworkRuntime.module`、`ProductionNetworkProvider`、`ProductionNetworkSettings` 和 `ProductionNetworkLifecycle`；安全链在生命周期组合根统一包装，防止直接构造时漏执行。迁移与策略责任见[最小网络迁移](migrations/20260928-production-network-minimal-customization.md)。

`ProductionAssembly.builder(profile, config)` 接受 standalone/external-test/production，`plan()` 在不创建资源的前提下返回实际 provider 图。脚手架在 `ScaffoldComponents` 选择现有集成，在 `ScaffoldConfiguration` 生成所选 Adapter 的开关及外部配置样例。示例 `examples/modular-composition/center-logic` 只依赖 bootstrap/RPC；TCP 示例的执行器由 bootstrap 管理、codegen 只存在于构建插件。脚手架 `net` 选择网络生命周期 provider，限流、安全链、observer 与心跳检查均由应用按需显式接入；未注入限流器使用 permit-all，未注入 observer 使用 no-op。`runtime + net` 仅依赖 `zero-net` / `zero-runtime-net` 及其闭包，`local + net` 的 TCP 示例额外依赖 `zero-server-starter`。网络监听与生产安全策略仍由应用显式接入。入口和限制见[场景指南](quickstart.zh-CN.md)。

`zero-data/repository` 的 `RepositoryDefinition`、`RepositoryFactory`、`RepositorySource`、`RepositoryCatalog` 形成中立业务入口；工厂按需创建既有 envelope Repository。`examples/repository-composition` 演示同一余额业务切换四种来源，生命周期和执行域要求见 [Repository 指南](guides/repository-composition-guide.zh-CN.md)。`VerifyGeneratedCompositions.java` 检查生成消费者的 Maven 依赖、SDK 缺席与自定义实现选择。

## 8. 中立装配内核与独立集成

`zero-runtime` 已进入根 Reactor 和 BOM，提供中立 API/SPI、显式 catalog/selection、最小依赖闭包、typed config、确定性拓扑、build/start 双资源账本、独立 assembly/startup deadline、启动健康、single-use 生命周期、安全诊断和共享 capability model。`RuntimeComposition` / `RuntimeModule` 为显式组合提供轻量入口；具体端口 key 由对应集成模块绑定，中立内核不包含真实 Adapter provider。

当前依赖方向：

```text
业务应用 -> zero-runtime-bootstrap + 所选集成模块 -> zero-runtime -> zero-core
Local Starter -> 本地集成模块 -> 中立端口
Production Starter -> zero-runtime-production + 各真实集成模块 -> 对应 Adapter
zero-codegen -> RuntimeCapabilityModel -> zero-runtime
zero-runtime -X-> 业务模块、Starter、Netty、Kafka、Nacos、数据库驱动
```

首版 API/SPI 与引擎位于同一模块并按 `api`、`spi`、`assembly`、`config`、`health`、`diagnostics`、`capability` 包隔离。Local Starter、示例、模板和 `zero-codegen` 已切换到该内核及共享模型；1D 已接入 Kafka、MongoDB、Redis、PostgreSQL、Nacos 与 network provider，并删除包内迁移 bridge。业务只通过中立 typed capability 访问运行能力。

完整的方案比较、公共契约、复杂度分层和破坏性迁移计划见[模块化运行时装配设计](reference/modular-runtime-assembly.zh-CN.md)。1D 五项契约已经确认并完成代码收敛；真实外部中间件、容量、恢复与长稳证据仍未完成，因此不得描述为 production ready。

## 9. 常见改动的落点

| 需求 | 首选位置 | 必须联动检查 |
| --- | --- | --- |
| 生命周期、配置、错误码基础契约 | `zero-core` | 所有调用方、Starter、异常与文档 |
| 事件派发、优先级、重试、死信 | `zero-event` | 顺序、幂等、异常、TraceId 与队列压力 |
| 协议字段、ID、frame、codec | `zero-protocol` / `zero-codegen` | 多语言生成物、兼容性、网络/RPC 和性能 |
| Actor 调度、lane、跨 Actor 路由 | `zero-actor` / `zero-game` | 线程归属、背压、远程路由、指标与 JMH |
| 登录、玩家、场景业务抽象 | `zero-player` / `zero-scene` | Actor 绑定、持久化、缓存、断线恢复与示例 |
| TCP / UDP / HTTP 或连接治理 | `zero-net` | IO 线程、buffer、协议、限流、日志和容量 |
| RPC 公共语义 | `zero-rpc-common` / `zero-rpc` | Kafka Adapter、服务发现、超时、幂等与兼容性 |
| Kafka transport 实现 | `zero-rpc-kafka` | broker external tests、积压、资源关闭与观测 |
| Repository / 映射 / 持久化 | `zero-data` | 三个数据 Adapter、存储兼容、线程绑定和失败恢复 |
| 缓存策略 | `zero-cache` | Redis、版本、击穿/穿透、降级与一致性 |
| 结构化日志或指标字段 | `zero-log` / `zero-monitor` | 脱敏、基数、错误码、审计、告警与基准 |
| GM / 审批 / 审计 | `zero-gm` | 鉴权、权限、dry-run、归因、失败状态与安全测试 |
| 本地或生产装配 | 对应 `zero-runtime-*` 集成模块；全量组合再改 Starter | 独立消费者依赖、生命周期顺序、回滚、配置泄漏、资源关闭和示例 |
| 中立组件装配契约 | `zero-runtime` | 依赖图、选择来源、配置 schema、回滚、健康、诊断脱敏和 API/SPI 编译面 |
| 新增正式模块或改变依赖方向 | 根 `pom.xml`、`zero-bom`、本文 | 架构守卫、CI、README、兼容性和迁移说明 |

## 10. 变更检查

修改模块结构或依赖后，至少执行：

```powershell
java scripts/ZeroArchitectureGuard.java
mvn -B -ntp test
mvn -B -ntp -Pquality verify
```

涉及 integration 测试时再执行 `mvn -B -ntp -Pintegration-tests verify`；涉及真实 Kafka、MongoDB、Redis、PostgreSQL 或 Nacos 时，使用明确隔离的测试环境运行 `-Pexternal-tests`，记录组件版本、配置来源与清理方式。公共 API、协议、线程模型、RPC、存储、权限、日志字段和热更机制的变化应先通过 GitHub Design Proposal 说明设计、兼容、性能、安全和验证边界。


## 2026-09-17 报告核实修订

帧同步共享调度器消息路由入口新增 zero-frame-sync/.../FrameDispatchRegistry.java，职责仅为每个调度器安装无状态路由，不创建线程、不改变模块依赖。报告核实修复索引见 reports/bug-analysis-verification-20260917.zh-CN.md。

## 2026-09-23 性能路径入口

- `zero-ranking/RankIndex`：包内跨度跳表，`LocalRankingService` 持锁同时更新 UID/排名索引；不向业务暴露容器。
- `zero-actor/scheduler`：`ActorSchedulerConfig`、`ActorSchedulerStatistics` 与 `OrderedActorHandlers`；Local 委托同一 Executor 调度内核，仍由调用线程推进，不依赖网络/监控 Adapter。
- `zero-protocol`：`ProtocolFrame` 长度/只读视图、`ProtocolFrameCodec` 缓冲入口；Netty 依赖仍仅位于 `zero-net`。
- `zero-net`：`NetworkTuning`、`NettyTransportFactory`、`NettyZeroBuffer`、`NettyOutbound`/`OutboundBudget`，分别负责配置、transport、缓冲桥和出站准入。EPOLL 类依赖及显式 `linux-native` 运行库只在本模块引入。
- `zero-net/BoundedFrameHandler`：借用受管执行器，在提交前共享准入预算并保持到异步业务实际完成；关闭停止准入并提供独立排空信号。无线程池、无内部队列，取消等待不取消业务。TCP/WS生成业务样例共用此入口，不新增Maven依赖。
- `zero-net/netty/NettyIoResources` 统一创建和关闭 IO 组；`NettyServerResources` 负责单次启动的监听/子连接回收。所有服务器默认独占，也可显式借用兼容组。单帧出站完成协调同时等待写 promise 和 flush 屏障。
- `zero-runtime-net/NetworkRuntime.ioResources` / `ioModule` 是可选装配入口，使用 `ResourceRegistrar` 执行回滚和关闭；中立能力 `zero.net.io-resources` 位于 runtime，实际实现仍在 net。依赖维持 `runtime-net -> net/runtime-production`，bootstrap/core 不依赖 Netty。示例及拥有权见[迁移说明](migrations/20260923-performance-third.md)。
- `zero-aoi`：`observe/forgetObserver` 管理观察生命周期；`zero-frame-sync` 使用有序参与者目录，公开 batch 不复用。
- `zero-scene`：外层并发目录与私有 `SceneState` 分离；内部实体表只在 Scene Lane 读写。
- `zero-benchmarks` 的精确直接模块依赖为 protocol/ranking/actor/cache/aoi/frame-sync/scene/log/monitor/net/server-starter-production，架构守卫同步此集合；运行时禁止反向依赖 JMH。`benchmark/performance` 与 `scripts/performance/RunTcpLoad.ps1` 是本地测量入口。

`zero-runtime-actor/ActorRuntime.module(config)` 装配显式 Actor 预算，并在 runtime 资源账本登记调度器，使排队消息在执行器关闭前收到失败。

Scheduler 的单次 timer 登记由 `zero-server-starter/.../scheduler/SchedulerTimerRegistration` 管理；`LocalManagedScheduler` 在提交前发布登记，回调按身份移除，避免迟到 future 覆盖后续任务。它仅拥有 timer future，不创建业务线程，也不改变核心 scheduler SPI。


## 2026-10-01 可靠性与维护任务入口

| 入口 | 职责与依赖 | 风险边界 |
| --- | --- | --- |
| `zero-data/persistence/durable` | `DurablePersistenceService`、`LocalDurableJournal`、`DurableRecord`；依赖中立 Envelope Store、绑定执行器及外部 IO Executor | 本地耐久意图/CAS 恢复；不依赖具体驱动，不承诺多进程 fencing |
| `zero-runtime-data/DurablePersistenceRuntime` | 按需装配 `zero.data.durable`，新增 `zero-runtime-data -> zero-runtime-bootstrap` 依赖 | 运行时拥有日志/服务，应用拥有目标 Store，关闭顺序必须正确 |
| `zero-runtime-bootstrap/PeriodicAsyncTask` | 单次在途的周期 IO 维护，依赖 `ZeroRuntimeExecutors` 的受管计时资源 | timer 不运行远程 IO，stop 等待在途任务 |
| `zero-runtime-redis/ProductionRedisCacheProvider` | 新增 EXECUTORS 依赖，按生命周期重试缓存写回 | 队列有界但非耐久，不能作为主数据提交确认 |
| `zero-runtime-kafka/ProductionKafkaRpcProvider` | 新增 EXECUTORS 依赖，组合根向 Kafka 时间轮注入 timer | `zero-rpc-kafka` 不反向依赖 bootstrap，Adapter 不关闭外部 timer |
| `zero-log -> zero-monitor` | 已有同层单向依赖，用于日志指标观测 | monitor 不得反向依赖 log，不将具体中间件带入核心 |

修改入口还包括 World 异步方法、Room 发布视图和 Player 远程 IO 构造器。核心禁止依赖驱动的方向不变；标准能力模型与 Provider 依赖同步。迁移见 [可靠性说明](migrations/20261001-audit-reliability.zh-CN.md)。

## 2026-10-08 B4 审计入口

| 模块与入口 | 单一职责及常见修改点 | 风险边界 |
| --- | --- | --- |
| `zero-net` / `NetworkTuning`、`NettyFrameChannelHandler` | TCP 顺序入站计数/字节准入及物理完成回收；出站诊断在 `NettyOutbound` | 超限关闭；IO 资源由 `NettyServerResources`/`NettyIoResources` 负责，不关闭借用组 |
| `zero-rpc-kafka` / `KafkaRpcAdapter`、`KafkaRpcEnvelopeCodec` | 调用前期限检查、拒绝观测、32MiB 整包预算 | 不撤销已开始业务；codec 不能限制 Kafka 已分配的原始批次 |
| `zero-discovery-nacos` / `NacosDiscoveryAdapter` | TTL 缓存失效代际与最近 256 条监听故障 | SDK IO 不持缓存锁；仍是最终一致路由 |
| `zero-cache` / `CacheKeyOperations`、`CacheRecoveryState` | 同键写物理屏障与独立观察期限；后端成功代际及外部恢复凭据 | 超时结果未知；外部故障不能靠 L1/L2 无关成功清除 |
| `zero-data/envelope` / `KeyTypeResolver`、`ZeroDataEnvelope.contentEquals` | 键 SPI 继承绑定解析、完整内容比较；由 entity codec/durable intent 使用 | 未解析键拒绝；不改存储字节或 record 相等语义 |
| `zero-net-kcp` / `KcpResponseBatch`、`KcpReceiveTracker` | 无递归响应逐帧本地接收；有界接收元数据与静默屏障 | 不等远端 ACK；不完整接收阻止迁移；FEC 回调内关闭精确回收 |

没有新增跨模块依赖，core 继续禁止依赖具体驱动。Redis wrapper 转发缓存外部恢复入口；runtime-kcp 保留新配置字段。详细 API 与行为见 [B4 迁移](migrations/20261008-audit-b4.zh-CN.md)。

## B6 工具入口与修改位置（2026-10-08）

`zero-codegen` 的 `CodegenExecution` 共享 CLI/GUI 模式；`ProtocolNames`、`ProtocolTypeBudget` 和 `TargetNames` 管输入边界，`OutputPlans` 管显式输出根，`ManagedOutput` / `OutputTransaction` 管摘要、锁与 schema 2 恢复。`ScaffoldTemplateTokens` 负责单次模板替换，`ScaffoldCreationTransaction` 负责首建提交，与 `ScaffoldUpgradeService` 共用工程锁。游戏运行时依赖方向不变，不引入中间件依赖。

脚本修改入口：`scripts/ResolveCodegen.ps1` 解析精确构件；`VerifyCodegenModes.java` 验证模式退出；`VerifyAdapterCompositions.java` 验证新报告实际覆盖。公共单后端生成必须使用受管计划。恢复元数据格式及工具 API 变更风险见 [B6 迁移](migrations/20261008-audit-b6.zh-CN.md)。

### 向导生成的可选入口（2026-10-18）

`templates/local-game-scaffold` 包含 TCP/UDP/WebSocket/KCP 监听和 JSON/Protobuf 映射。Protobuf 使用版本化 `.proto` 与官方 protoc；KCP 只接受显式可信控制连接。`templates/deployment-scaffold` 提供 DeploymentRoleMain/Topology/Adapter/Registry；测试 adapter 只输出到 test 源码。它们是生成工程产物，不引入核心到 Netty/Kafka/Nacos 的反向依赖。`tools/prototype-wizard/WizardSchema`、`WizardEngine` 与 `WizardConfigurationCatalog` 描述可生成范围和应用绑定条件；修改这些入口需同步脚手架测试和缺口清单。

## B3b 生成与运维入口（2026-10-24）

`WalletOutboxRuntime dispatcher|consumer` 分别拥有 Mongo/Kafka 资源；消费者由 `KafkaWalletConsumerPump` 处理分区工作与重平衡所有权。`WalletOutboxAdmin` 提供只读状态/指标和可信本地重放。模板位于 `wallet_renderer_support.dart`、`wallet_outbox_admin_template.dart`、`wallet_outbox_test_template.dart`；来源快照额外包含 zero-log/zero-monitor，领域端口仍不得依赖具体 Kafka/Mongo。详见 [B3b 迁移契约](migrations/20261024-wallet-outbox-delivery.zh-CN.md)。


## 通用数据域 HTTP 适配（2026-10-24）

- `zero-data-json-http -> zero-data-json / zero-net / zero-security`：服务身份摘要认证、精确 domain/operation 授权、HTTP 错误映射及有界异步执行。核心入口 `ServiceTokenAuthentication`、`DocumentHttpHandler`；不依赖具体数据库或运行时装配，不创建线程池。
- 生成组合根借用 `zero-runtime-bootstrap` 的 IO/timer 并拥有 Netty listener、handler、store 的关闭责任。PG/Mongo renderer 补齐构造失败的资源回收。
- Dart `DocumentHttpProjectRenderer` 为四种 provider 追加共用启动器/验收客户端；`DataDomainGenerationResolver` 决定支持边界，`DataHttpBoundaryEditor` 提供可选开关。
- 权限是服务身份对整个域的 CRUD 权限；不能当作玩家文档所有权、GM、持久审计或公网 TLS。协议和期限见 HTTP 迁移说明。

## 网络诊断切片（2026-10-24）

`zero-net-probe -> zero-net / zero-protocol-json -> zero-protocol / zero-core`；传递网络依赖复用 event/security。runtime-bootstrap 在本模块仅为测试依赖，生产由生成组合根装配，禁止反向依赖 data/player/game/GM。

核心入口：ProbeProtocol（严格 JSON 与局部协议）、ProbeServer（TCP/WS 监听资源）、TcpProbeClient/WebSocketProbeClient（3 秒总期限与响应校验）。常见扩展入口为 application 的 network_probe_generation.dart、infrastructure 的 network_probe_renderer.dart/network_probe_templates.dart 和 UI 的 network_probe_editor.dart。新增协议或传输须同步门禁、源码闭包及异常网络验收。

固定 loopback、无业务数据和认证；没有全局连接配额或长稳承诺。契约见 [迁移说明](migrations/20261024-network-probe-generation.zh-CN.md)。

## UDP 诊断扩展（2026-10-24）

zero-net-probe 增加 ProbeTransport、UdpProbeCodec、UdpProbeClient、ProbeTaskAdmission。ProbeServer 以 transport/port 映射装配和关闭 listener；UDP 复用 NettyUdpServer，借用受管 executor。没有新增中间件或反向模块依赖。

常见修改位置：UdpProbeCodec 管双向帧字节预算，UdpProbeClient 管一次发送与总期限，ProbeTaskAdmission 管提交/执行名额；NettyUdpServer 配置预算加一的接收分配器。新增传输仍需同步 Dart 门禁、生成报告与真实异常验收。API 与内存影响见 [UDP 迁移说明](migrations/20261024-network-udp-generation.zh-CN.md)。

## 四传输诊断阶段（2026-10-24）

zero-net-probe → zero-net-kcp → zero-net；新入口 KcpProbeServer/KcpProbeClient、KcpProbeSettings/ProbeServiceIdentity 负责安全诊断装配。通用 TCP 的 TcpAdmissionOptions 负责握手前准入。禁止引入玩家/数据/GM 反向依赖；密钥只经 TLS 控制面传递。

## 认证 Kafka RPC 查询生成（2026-10-24）

`zero-rpc-query` → `zero-rpc-kafka` + `zero-runtime-bootstrap` + `zero-log`；分别复用RPC传输、受管执行器和可选追踪。log→monitor/core仅为源码闭包，不启动监控采样器或HTTP端点。QueryRuntime旧构造不取得观测资源；显式QueryTracing由外部组合根拥有并在runtime之后关闭。工具来源闭包复用foundationLog/foundationMonitor唯一声明。core无中间件反向依赖。

职责：QueryService/DTO/QueryCodecs 是局部只读契约，QuerySettings 处理外部材料和固定预算，QueryGuard 负责方法授权/在途准入，QueryTopics 负责实例 reply 准备，QueryRuntime 负责受管资源组合，QueryMain 提供 CLI。禁止业务绕过准入或创建线程池。

2026-10-31：QueryRuntime/QueryMain 支持注入 QueryService，生成 EchoQueryService 业务样本；准入容量由真实阶段完成释放，provider 关闭有界排空。来源沿用上述闭包，不强制 Nacos/owner/数据库；生成工程共享 quality 和来源冲突校验。见[迁移](migrations/20261031-service-query-assembly.zh-CN.md)。

S7由生成组合根复用 `generated_diagnostic_logging.dart`，附加runtime的SLF4J API/simple 1.7.36与WARN/stderr资源；第三方诊断不属于vendor模块/框架反向依赖，明确记在rpc-implementation的runtimeDependencies。无新增Maven框架模块，runtime源码闭包不变。见[迁移](migrations/20261031-rpc-diagnostic-logging.zh-CN.md)。

Dart 常改位置为 application/rpc_query_generation.dart、infrastructure/rpc_query_sources.dart、rpc_query_renderer.dart、rpc_query_templates.dart；Flutter rpc_query_editor.dart 提供显式入口。

安全边界：HMAC 只签身份，完整消息可信性依赖 TLS broker 与 topic ACL；仅本机静态只读 profile，不是通用 RPC/配置/监控完成。见 [迁移](migrations/20261024-rpc-query-generation.zh-CN.md)。

## CSV 启动配置生成（2026-10-24）

`zero-hot-update/config` 继续依赖 core/log；log → core/monitor，monitor → core。新增 `ConfigCsvReadPolicy` 管表头/预算，`ConfigSnapshotLoader` 只构建初始快照，`ConfigScalarValues` 管严格转换，`ConfigSourcePaths` 管单层普通文件边界。`CsvConfigTableLoader` 统一严格 UTF-8，不复制解析器；运行期单表热重载仍由既有服务负责。

Dart 常改位置：application 的 `config_csv_schema.dart` 管 schema/名称/引用，`config_csv_generation.dart` 管需求/就绪门禁；infrastructure 的 `config_csv_sources.dart` 管固定来源闭包，`config_csv_java.dart`/`config_csv_templates.dart` 管 Java 和测试，`config_csv_renderer.dart` 管产物，`tool/generate_config_csv.dart` 为 CLI；Flutter `config_csv_editor.dart` 只编辑草稿并调用共用规则。

输出 `GameConfig` 负责受管 IO 顺序读取、二阶段引用检查及成功后开放；record/每表解码器分别负责值和转换。源码闭包为 core、monitor、log、hot-update、runtime、runtime-bootstrap（runtime-bootstrap → runtime → core），固定 Commons CSV 1.14.1；不引入网络、RPC、数据或 GM 反向依赖。禁止业务提前持有候选表、绕开预算或创建线程池。

风险：严格 UTF-8 与构造器签名收紧需迁移；启动集合无在线发布或文件系统事务，V 的深度不可变性由生成 record 保证。操作与剩余边界见 [指南](guides/csv-config-generation.zh-CN.md)和[迁移](migrations/20261024-config-csv-generation.zh-CN.md)。

## 本机 JVM 监控生成（2026-10-24）

`zero-monitor → core`：`JvmMetricSampler` 只同步采样，`MonitorSnapshot/JvmMetrics` 管固定schema和不可变帧，`MonitorService` 管发布/新鲜度/任务与端点，`PrometheusExporter/PrometheusHttpEndpoint` 管有界文本和认证HTTP。`zero-runtime-bootstrap → runtime → core` 的 `MonitoringExecutors` 统一拥有lazy sampler/HTTP池与关闭预算，禁止bootstrap反向依赖monitor。

`ops.local-v1` 的生成组合根位于 prototype-infrastructure `operations_java.dart`，在单 JVM 拥有 GM 与 monitor 生命周期；复用同一来源快照中的 `zero-gm-rest`、`zero-monitor` 和 `zero-runtime-bootstrap`，双回环监听和凭据域彼此独立。应用准入位于 `operations_generation.dart`，来源与 renderer 位于 `operations_sources.dart` / `operations_renderer.dart`。维护状态仍由 GM 单独拥有；monitor ready 不表达业务接入状态。详见[组合指南](guides/local-operations-generation.zh-CN.md)与[迁移说明](migrations/20261025-local-operations-composition.zh-CN.md)。

Dart常改位置：application `monitor_schema.dart`/`monitor_generation.dart` 管共享schema/需求/准入；domain `monitor_blueprint_input.dart` 拒绝未知原始字段；infrastructure `monitor_sources.dart`/`monitor_java.dart`/`monitor_assets.dart`/`monitor_renderer.dart` 分别管来源、Java、观测资产与报告；CLI `tool/generate_monitor.dart`，Flutter `monitor_editor.dart`。输出MonitorMain为资源组合根，闭包不引入starter/log/net/RPC。HTTP全局参数仅用于该独立JDK21入口；旧provider不自动启用。见[迁移](migrations/20261024-monitor-generation.zh-CN.md)。


组合生命周期常改位置：infrastructure `gm_main_java.dart` 生成共享 `GmComponent` 与独立 `GmMain`；`operations_java.dart` 仅组合唯一根，严格执行 GM 准入 → monitor → GM 网络/执行域。`operations_test_java.dart` 保存组合故障与 HTTP 场景测试。禁止 monitor 读取维护状态，禁止用 monitor ready 代替 probe 准入；不通过字符串裁剪 main 复用实现。

## 配置运维组合（2026-10-25）

配置在线重载固定组合：application/config_operations_generation.dart 管规范蓝图与准入；infrastructure/config_operations_renderer.dart 管来源闭包与产物，config_live_java.dart 管 ConfigView/任务/候选，config_live_gm_java.dart 管权限审批和查询，gm_capability_java.dart 管显式扩展接缝，operations_java.dart 管唯一根。依赖维持生成组合 → hot-update/gm-rest/monitor/runtime-bootstrap；禁止核心反向依赖组合或逐表swap模拟集合事务。维护屏障 → 配置锁的顺序不得反转，屏障内禁止IO。

详见 docs/guides/config-operations-generation.zh-CN.md 与 tasks/archive/20261025-config-live-operations/VERIFY.md。


## 2026-10-28 账号/房间生成交付职责

位置均在 tools/prototype-builder/packages/prototype-infrastructure/，依赖方向保持 infrastructure → application/domain/catalog，不增加运行时反向依赖。

| 入口 | 职责/常见修改位置 | 边界 |
| --- | --- | --- |
| lib/src/account_room_composition_renderer.dart | 基线适配、附加贡献、唯一文件 owner 与组合 manifest | 只允许四种已确认配置/监控组合 |
| lib/src/account_room_composition_runtime.dart | 游戏组合根与进程内监控生命周期模板 | 不复制房间/持久化核心状态机 |
| lib/src/account_room_lifecycle_support.dart | 登录/网络模板适配、内部 ShutdownActions、测试进程入口 | 关闭聚合，不增加公共运行时 SPI |
| lib/src/generated_diagnostic_logging.dart | 固定日志依赖、stderr 配置和依赖清单的单一 owner | 第三方诊断，不替代 zero-log |
| lib/src/account_room_delivery_tests.dart | 生成日志/关闭行为契约测试 | 真实绑定与端口，不用 getter 数量充当验收 |
| tool/run_account_acceptance.dart | 两进程真实依赖场景、监控及自然退出验收 | 仅显式指定的隔离 Compose 执行 Redis 故障 |

风险与迁移见 docs/migrations/20261028-account-room-generation-completion.zh-CN.md；生产发布仍需确认。


## 2026-10-28 游戏接入指标职责

- zero-monitor/MonitorService：新增附加只读定义/快照构造器；AdditionalMetrics 负责冻结定义、隔离采样失败、共享导出预算及固定诊断。依赖仍为 monitor → core，不允许反向依赖业务或新增执行器。旧构造器不采样附加数据。
- infrastructure/lib/src/account_room_ingress_metrics.dart：仅两个账号/房间组合的入口适配与 GameIngressMetrics 模板；六条常驻序列、短临界区一致快照，不读 room owner，不使用历史 registry。
- account_room_composition_runtime.dart：PrototypeServer 创建唯一计数，接入 ServerEndpoint 和 GameMonitor；登录默认禁用。account_room_ingress_tests.dart：真实 WebSocket/HTTP 的准入、结果、断连、并发、超限和重复完成验收。
- monitor_assets.dart：共享 JVM 面板保留默认输出，游戏组合显式增加五个指标面板。tool/account_ingress_acceptance.dart：真实依赖场景的精确增量、连接回收和重启归零核验。
- 风险边界：供应方必须只读、线程安全、无 IO/阻塞；采样失败不影响 JVM ready，错误计数不等于业务健康。迁移见 [游戏接入指标](migrations/20261028-account-room-ingress-metrics.zh-CN.md)。

## 2026-10-28 账号/房间能力装配职责

- application/account_room_features.dart：四种能力选择及 profile 映射，纯值对象；account_room_composition.dart 的 configure/plan 负责变更准入、契约和来源失效。
- application/repository_implementation_binding.dart：按组合、运维、技术、业务职责解析绑定；不得覆盖已有用户绑定。
- infrastructure/account_room_monitor_lifecycle.dart：可选监控生命周期片段；account_room_composition_renderer.dart 按计划聚合基础、配置、监控贡献，仍只有一个组合根。
- infrastructure/account_room_composition_readme.dart：与能力选择一致的交付说明；account_room_composition_sources.dart 只按生产引用保留模块闭包。
- app/account_room_assembly_editor.dart：两个独立能力开关、导入恢复和应用事件；依赖 application，不自行创建 provider 或写文件。
- 依赖方向仍为 app → application/domain，infrastructure → application/domain/catalog；没有 zero-* 运行时依赖变化。
- 风险：配置传递依赖可能包含 zero-monitor 源码，但不得因此启用监控；能力切换只能删除未被修改的旧受管文件。详见[迁移](migrations/20261028-blueprint-account-room-assembly.zh-CN.md)。


## S3 中立Mongo与业务专用装配（2026-10-30）

- `zero-data-mongo` 只含MongoDataAdapter、envelope store、连接设置/健康检查；生产依赖中立data/json及driver，不引入game/player/room。
- `zero-game-persistence-mongo` 拥有8个钱包事务/Outbox/投影类和业务外部测试；原Java包`group.zn.zero.data.mongo.wallet`与API/实现内容保留，Maven消费者显式依赖新制品。该模块生产依赖game-persistence与Mongo driver，通用MongoAdapter仅为测试依赖。
- `mongoProviderRepositoryModule` 在通用和业务生成闭包复用；仅wallet明确选中时加入新模块，普通账号/房间及通用文档不自动获得钱包来源。manifest外部依赖与POM共用严格去重/冲突规则。
- Mongo进程内与HTTP输出拥有真实provider契约测试和标准quality文件；HTTP共享关闭链保留首个失败、聚合后续失败及中断原因。数据格式和普通请求路径保持，未知组合仍由原应用层就绪规则阻断。

## S8 启动配置与监控组合（2026-10-31）

- application/config_monitor_generation.dart：精确两能力契约、规范设计、严格准入及显式三形状切换；generation_readiness与repository_implementation_binding复用。
- infrastructure/config_monitor_renderer.dart、config_monitor_java.dart：复用foundation_files/configCsvPom/quality/monitor贡献，输出单一ConfigMonitorMain资源owner及不可变配置入口；来源复用configCsvRepositoryModules，明确选择monitor。
- app/config_monitor_editor.dart：schema草稿、显式能力选择与切换；CLI tool/generate_config_monitor.dart调用同一应用层和RepositoryGenerationService。无runtime模块/依赖清单变化。

## S9 可复用基础验收（2026-10-31）

- infrastructure/tool/run_foundation_acceptance.dart：参数、新证据路径与取消入口；foundation_acceptance_runner.dart复用IoProcessAdapter/OwnershipManifest，管理本次Java PID及真实HTTP/失败/关闭检查，输出源摘要与逐检查状态。
- 不进入运行时Reactor、不新增模块/依赖、不改变生成Java或现有业务接口；pipeline补S8精确profile往返。证据/候选范围见plan009。


## TCP/WebSocket业务监控组合（2026-10-31）

- application/network_monitor_generation.dart：一个显式profile、三个TCP/WS变体的规范设计和严格准入；共享readiness、binding与composition入口。
- infrastructure/network_handler_files.dart、network_project_pom.dart：复用既有业务文件贡献及POM；network_monitor_renderer.dart只组合所选来源、handler、监控资产及quality，network_monitor_java.dart输出外层生命周期owner。
- app/network_probe_editor.dart：复用传输选择，显式创建组合；tool/generate_network_monitor.dart调用同一应用用例和仓库生成服务。没有新增运行时模块或依赖清单变化。

`zero-rpc/security/RpcRequestAssertion`：跨进程服务可信委托的请求绑定辅助，复用zero-security签名/验证器；不新增模块或依赖边，不取得线程/provider资源。调用方为正在实施的C06-C通用服务组合层，当前有框架契约验证，实际生成接线尚未完成。不是业务授权/持久幂等实现，不能借此删除这些待做项。

C06-C通用RPC接收门RpcRequestGate位于zero-rpc/security，借用验证器/执行器，不拥有注册/线程；固定路由包装器由组合根精确注册。连接预算KafkaRpcConnectionOptions由zero-rpc-query移入zero-rpc-kafka，旧Query仍消费同一预算实现；KafkaRpcDeployment提供显式外部文件预检、证书快照和绑定签名，无业务模块依赖、无自动监听。没有新增Maven模块或依赖边；真实通用Service生成接线仍在实施，详见plan027与迁移。

C06-C内部状态调用：zero-ownership-rpc/FencedRpcPayload仅有界编解码原lease和opaque载荷，两个实际调用方为生成remote发起/接收；zero-rpc-kafka/KafkaRpcInstanceTopics持有启动独占topic、关闭短期Admin并精确回滚/删除，借用执行域不扩新模块。生成ServiceStateProtocol共用原意图/收据表示；ServiceState.bind注册每域纯Mutation，ServiceCallRuntime共享原slot分派；ServiceStateQueries仍由组合根持有只读池。正式owner准入尚未放开，详见plan027 directed-call。
