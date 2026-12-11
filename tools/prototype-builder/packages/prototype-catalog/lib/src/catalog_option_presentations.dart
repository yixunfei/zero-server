import 'catalog.dart';

/// 选项族在界面和目录快照中的展示文案。
///
/// 目录 ID 保持稳定；这里只补充用户能直接理解的名称和用途说明。
/// 未登记的 ID 继续以 ID 显示，避免静默编造业务含义。
class CatalogOptionPresentation {
  /// 面向用户的选项族名称。
  final String title;

  /// 该族要决定的事情；用于选项卡片正文。
  final String purpose;

  /// 选项卡片内候选区的标题；为空时按选择关系使用默认文案。
  final String? candidateTitle;

  /// 候选区的说明；为空时按选择关系使用默认文案。
  final String? candidateHint;

  const CatalogOptionPresentation(
    this.title,
    this.purpose, {
    this.candidateTitle,
    this.candidateHint,
  });
}

const Map<String, CatalogOptionPresentation> catalogOptionPresentations = {
  // 01 登录流程
  'AUTH.SOURCE': CatalogOptionPresentation(
    '身份来源',
    '选择可同时启用的身份提供者；每个提供者内部只选一种验证机制。',
  ),
  'AUTH.ACCOUNT': CatalogOptionPresentation(
    '账号结构',
    '决定一个账号能绑定几个登录身份，以及身份之间是否有主从关系。',
  ),
  'AUTH.STEP': CatalogOptionPresentation(
    '登录步骤',
    '安排从凭据校验到进入游戏的步骤，以及哪些步骤可以跳过。',
  ),
  'AUTH.SERVER': CatalogOptionPresentation(
    '认证服务位置',
    '决定认证在游戏进程、独立登录服还是外部 IdP 内完成。',
  ),
  'AUTH.SESSION': CatalogOptionPresentation(
    '会话凭据',
    '选择会话的形态、存放位置、有效期与撤销方式。',
  ),
  'AUTH.GATEWAY': CatalogOptionPresentation(
    '接入网关',
    '为每个接入端点选择一种网关形态，并说明网关是否持有连接状态。',
  ),
  'AUTH.BALANCE': CatalogOptionPresentation(
    '登录负载均衡算法',
    '选择登录请求在多个认证实例之间的主要分配算法。',
  ),
  'AUTH.BALANCE.SCOPE': CatalogOptionPresentation(
    '登录路由范围',
    '在算法之外选择区域、延迟、owner 或租户约束；可以同时启用多项。',
  ),
  'AUTH.REPEAT': CatalogOptionPresentation(
    '重复登录策略',
    '定义同一身份再次登录时保留哪一端连接。',
  ),
  'AUTH.REPEAT.LIMIT': CatalogOptionPresentation(
    '多端与限额',
    '多端共存时限制设备或渠道的在线数量；这两类额度分别定义。',
  ),
  'AUTH.TICKET': CatalogOptionPresentation(
    '接入凭据',
    '定义登录成功后进入目标服所需的短期凭据。',
  ),
  'AUTH.ADMISSION': CatalogOptionPresentation(
    '登录限流与排队',
    '设置认证前的速率限制、登录队列和人机校验。',
  ),
  'AUTH.ADMISSION.CONTROL': CatalogOptionPresentation(
    '登录拦截与名单',
    '设置封禁、维护准入、区域名单、风险评分和管理端强制下线；这些控制与限流分开。',
  ),

  // 02 区服类型
  'REALM.MODEL': CatalogOptionPresentation(
    '区服模型',
    '选择单世界、大区、分线、按局分配或混合模型。',
  ),
  'REALM.REGION': CatalogOptionPresentation(
    '区域拓扑',
    '为区服选择单区域、主写加只读区域或按地理区域部署。',
  ),
  'REALM.REGION.ISOLATION': CatalogOptionPresentation(
    '区域隔离要求',
    '选择延迟、合规和租户隔离约束；这些要求可以和区域拓扑同时存在。',
  ),
  'REALM.CHANNEL': CatalogOptionPresentation(
    '分线模式',
    '选择无分线、固定分线或动态分线；分片方式单独定义。',
  ),
  'REALM.CHANNEL.PARTITION': CatalogOptionPresentation(
    '分片方式',
    '选择地图、场景、兴趣区域或实例池等划分方式；可以组合。',
  ),
  'REALM.MATCH': CatalogOptionPresentation(
    '匹配模式',
    '选择无匹配、队列匹配或房间匹配。',
  ),
  'REALM.MATCH.INSTANCE': CatalogOptionPresentation(
    '对局实例分配',
    '选择专用实例、临时副本或赛事实例；可以组合并分别定义容量。',
  ),
  'REALM.CATALOG': CatalogOptionPresentation(
    '区服目录',
    '选择区服目录来源，并分离可见性与实例健康状态。',
  ),
  'REALM.STATE': CatalogOptionPresentation(
    '区服数据隔离',
    '选择字段租户、schema、独立库或分库分表等隔离边界。',
  ),
  'REALM.STATE.REPLICATION': CatalogOptionPresentation(
    '区服数据复制',
    '选择世界分片、复制或快照；这些手段可以组合。',
  ),
  'REALM.ROUTE': CatalogOptionPresentation(
    '路由规则',
    '选择静态、目录、延迟、亲和或 owner 定向路由。',
  ),
  'REALM.LIFECYCLE': CatalogOptionPresentation(
    '区服生命周期',
    '定义准备、开放、满载、维护、排空与关闭。',
  ),
  'REALM.MERGE': CatalogOptionPresentation(
    '合服与迁移',
    '规划数据合并和角色迁移；跨服活动单独选择。',
  ),
  'REALM.CROSS': CatalogOptionPresentation(
    '跨服活动',
    '选择跨服活动或临时跨服；需要定义目标区服、数据复制和结算归属。',
  ),

  // 03 服务器职责
  'ROLE.CORE': CatalogOptionPresentation(
    '逻辑职责',
    '选择项目包含哪些逻辑职责，可同时多选。',
    candidateTitle: '职责',
    candidateHint: '可同时选择多个逻辑职责；每个职责仍需定义状态 owner 和部署位置。',
  ),
  'ROLE.TOPOLOGY': CatalogOptionPresentation(
    '职责拓扑',
    '组合单进程、网关加逻辑、中心加实例等拓扑。',
  ),
  'ROLE.OWNER': CatalogOptionPresentation(
    '状态归属',
    '选择单 owner、租约、分片或玩家 owner。',
  ),
  'ROLE.SCALE': CatalogOptionPresentation(
    '扩缩容策略',
    '选择静态、手动或自动扩缩容；扩容维度单独定义。',
  ),
  'ROLE.SCALE.DIMENSION': CatalogOptionPresentation(
    '扩缩容维度',
    '选择按区服、房间、热点或队伍亲和扩容；可以组合。',
  ),
  'ROLE.COORDINATION': CatalogOptionPresentation(
    '中心协调',
    '选择无中心、选主、外部协调或目录协调。',
  ),
  'ROLE.DEPLOYMENT': CatalogOptionPresentation(
    '职责部署形态',
    '决定同进程、每角色独立进程或 sidecar。',
  ),
  'ROLE.CAPABILITY': CatalogOptionPresentation(
    '业务职责范围',
    '选择核心节点要承担的业务结果：全局用户 Actor、匹配、房间分配、协调、'
        '全局信息（排行、世界 Boss）、管理运营、发行渠道，以及玩家档案、背包、货币、'
        '邮件、聊天、好友/公会、任务和商店结算。业务范围决定职责，部署位置只是承载；'
        '不选择时中心保持空白。',
    candidateTitle: '业务项',
    candidateHint: '可多选；每项业务会派生角色、放置、执行域、数据 owner、消息契约和验收，'
        '未知业务项保留为缺口，而不是替换成相近角色。',
  ),
  'ROLE.PLACEMENT': CatalogOptionPresentation(
    '角色放置',
    '决定同一角色放在哪个部署和区域，以及以主备、分片还是租约持有状态；'
        '放置只改变承载位置、容量和故障域，不改变业务契约。',
    candidateTitle: '放置',
    candidateHint: '同一状态作用域只能有一个活跃写 owner；其余放置必须标记为被动或使用不同分片键。',
  ),

  'COMPONENT.CATALOG': CatalogOptionPresentation(
    '通用组件',
    '选择数据库、缓存、消息代理、对象存储、配置、观测和网关等可放置组件。',
    candidateTitle: '组件',
    candidateHint: '组件是设计对象，不是已部署 provider；自托管组件需要归属服务器和健康检查，'
        '外部组件声明 provider 与出口。',
  ),

  // 04 服务器间通信
  'COMM.CALL': CatalogOptionPresentation(
    '服务调用',
    '选择同步调用、流式调用或函数式调用方式。',
  ),
  'COMM.EVENT': CatalogOptionPresentation(
    '事件通道',
    '选择 Kafka、RabbitMQ、NATS 或数据库 outbox 等通道。',
  ),
  'COMM.SCHEMA': CatalogOptionPresentation(
    '消息 schema',
    '选择消息契约的 schema 表达和注册方式；schema 与传输协议分开。',
    candidateTitle: 'schema',
    candidateHint: '需要声明版本、兼容策略、注册/校验和回放边界。',
  ),
  'COMM.SEMANTIC': CatalogOptionPresentation(
    '调用语义',
    '明确请求响应、单向、广播、流或补偿查询。',
  ),
  'COMM.DISCOVERY': CatalogOptionPresentation(
    '服务发现',
    '决定地址来自静态配置、DNS、注册中心还是编排接口。',
  ),
  'COMM.GOVERNANCE': CatalogOptionPresentation(
    '调用治理',
    '设置超时、重试、断路、限流与背压。',
  ),
  'COMM.SECURITY': CatalogOptionPresentation(
    '服务间安全',
    '选择 mTLS、服务 Token、签名消息或网络隔离。',
  ),
  'COMM.MESSAGE.SEMANTIC': CatalogOptionPresentation(
    '消息语义',
    '按消息族声明命令、事件、查询、广播、快照或流；语义属于消息契约，不属于链路。',
    candidateTitle: '语义',
    candidateHint: '命令超时进入未知结果；事件至少一次并由消费端去重；广播报告部分成功；'
        '快照声明重启恢复边界。',
  ),
  'COMM.MESSAGE.DELIVERY': CatalogOptionPresentation(
    '消息交付',
    '为每个消息族选择一种交付保证，并同时声明顺序键、幂等键、期限、重试 owner 和死信。',
    candidateTitle: '交付',
    candidateHint: 'exactly-once 只在明确边界内成立；交付保证与去重键、死信策略一起评审。',
  ),
  'COMM.MESSAGE.GOVERNANCE': CatalogOptionPresentation(
    '消息治理',
    '在消息族上启用超时、重试、死信、去重、背压和部分成功回报；执行时再绑定链路。',
    candidateTitle: '治理',
    candidateHint: '重试 owner 只能有一个；超时进入未知结果，不自动重复非幂等命令。',
  ),

  // 05 网络实现
  'NET.TRANSPORT': CatalogOptionPresentation(
    '网络传输',
    '选择 TCP、UDP、KCP、WebSocket 或 HTTP。',
  ),
  'NET.FRAMEWORK': CatalogOptionPresentation(
    '网络框架',
    '选择 Netty、JDK Channel、Vert.x 或 Web 运行时。',
  ),
  'NET.IO': CatalogOptionPresentation(
    'IO 模型',
    '选择 NIO、AIO、epoll、阻塞线程或虚拟线程。',
  ),
  'NET.ROLE': CatalogOptionPresentation(
    '网络面职责',
    '区分控制面、游戏数据面、管理面与指标面。',
  ),
  'NET.SECURITY': CatalogOptionPresentation(
    '传输安全',
    '选择 TLS/WSS、mTLS、消息 MAC 或代理信任。',
  ),
  'NET.CODEC': CatalogOptionPresentation(
    '帧与编解码',
    '定义长度帧、压缩、分片和最大帧限制。',
  ),

  // 06 连接管理
  'CONN.SHAPE': CatalogOptionPresentation(
    '连接形态',
    '决定短连接、长连接或无连接逻辑会话。',
  ),
  'CONN.LIFECYCLE': CatalogOptionPresentation(
    '连接状态机',
    '定义握手、认证、在线、暂停、排空与关闭状态。',
  ),
  'CONN.BINDING': CatalogOptionPresentation(
    '连接绑定',
    '规定连接与账号、角色、玩家的绑定与代际。',
  ),
  'CONN.HEARTBEAT': CatalogOptionPresentation(
    '心跳与超时',
    '选择应用心跳、传输保活和读写超时。',
  ),
  'CONN.RECONNECT': CatalogOptionPresentation(
    '断线重连',
    '选择重新登录、恢复凭据、快照或增量恢复。',
  ),
  'CONN.FLOW': CatalogOptionPresentation(
    '连接流量限制',
    '设置限流、在途上限和出站队列；超限后的动作单独选择。',
  ),
  'CONN.FLOW.OVERFLOW': CatalogOptionPresentation(
    '队列超限处理',
    '选择丢弃、合并、断开或按优先级处理；每种动作仍需定义适用消息。',
  ),
  'CONN.STICKY': CatalogOptionPresentation(
    '连接粘性',
    '决定网关粘性、owner 路由或无状态均衡。',
  ),
  'CONN.ABNORMAL': CatalogOptionPresentation(
    '异常连接处理',
    '定义慢读、半开、畸形报文和重连风暴的处置。',
  ),

  // 07 协议
  'PROTO.SERIALIZATION': CatalogOptionPresentation(
    '序列化格式',
    '选择 JSON、Protobuf、二进制或文本编码。',
  ),
  'PROTO.MESSAGE': CatalogOptionPresentation(
    '消息类型',
    '定义命令、响应、推送、事件、快照与增量。',
  ),
  'PROTO.SYNC': CatalogOptionPresentation(
    '同步方式',
    '选择请求响应、快照、增量、帧同步或回放。',
  ),
  'PROTO.VERSION': CatalogOptionPresentation(
    '协议版本',
    '定义兼容策略、版本协商、弃用窗口与回滚。',
  ),
  'PROTO.GEN': CatalogOptionPresentation(
    '协议代码生成',
    '选择构建期生成、运行时反射或手写映射。',
  ),
  'PROTO.GEN.TARGET': CatalogOptionPresentation(
    '生成目标语言',
    '选择需要生成协议产物的目标语言，可同时多选。',
    candidateTitle: '目标语言',
    candidateHint: '可同时生成多个目标语言；每种语言需要确认生成目录和产物所有权。',
  ),
  'PROTO.ERROR': CatalogOptionPresentation(
    '协议错误结构',
    '定义统一错误结构、错误码、字段错误与重试提示。',
  ),

  // 08 热更
  'HOT.SCOPE': CatalogOptionPresentation(
    '热更范围',
    '明确哪些对象可以热更，哪些必须重启或迁移。',
  ),
  'HOT.METHOD': CatalogOptionPresentation(
    '热更手段',
    '选择快照切换、ClassLoader、脚本或代理替换。',
  ),
  'HOT.APPLY': CatalogOptionPresentation(
    '生效时机',
    '选择立即、Tick、安全点、下一局或维护窗口生效。',
  ),
  'HOT.DISTRIBUTE': CatalogOptionPresentation(
    '分发与确认',
    '选择本地 watch、中心发布、节点确认与补偿。',
  ),
  'HOT.FAIL': CatalogOptionPresentation(
    '热更失败处理',
    '定义保旧、回滚、隔离、暂停进入或重启。',
  ),
  'HOT.AUDIT': CatalogOptionPresentation(
    '热更审计',
    '记录操作者、审批、摘要、影响范围与版本。',
  ),

  // 09 游戏业务配置
  'CFG.SOURCE': CatalogOptionPresentation(
    '配置来源',
    '选择 CSV、JSON、数据库、配置中心或对象存储。',
  ),
  'CFG.CSV': CatalogOptionPresentation(
    'CSV 表头',
    '选择单字段头、多行头或外部 schema。',
  ),
  'CFG.CSV.PARSER': CatalogOptionPresentation(
    'CSV 解析细节',
    '选择分隔符、引号、BOM 和多行单元格处理。',
    candidateTitle: '解析选项',
    candidateHint: '可同时启用多项解析选项；不要用简单 split 代替完整 CSV 解析。',
  ),
  'CFG.MAPPING': CatalogOptionPresentation(
    '配置映射',
    '选择强类型对象、不可变快照或动态 map。',
  ),
  'CFG.LOAD': CatalogOptionPresentation(
    '加载策略',
    '决定启动全量、分组、首次访问或按依赖加载。',
  ),
  'CFG.DISCOVERY': CatalogOptionPresentation(
    '变更发现',
    '选择 manifest、目录扫描、通知或轮询。',
  ),
  'CFG.PUBLISH': CatalogOptionPresentation(
    '发布方式',
    '决定按表、按配置包或按区服发布，并保证校验后生效。',
  ),
  'CFG.CACHE': CatalogOptionPresentation(
    '配置缓存',
    '选择配置索引、快照句柄与缓存边界。',
  ),

  // 10 缓存/数据库/持久化
  'DATA.DOMAIN': CatalogOptionPresentation(
    '数据域划分',
    '明确账号、角色、房间、世界等各自的事实来源。',
  ),
  'DATA.STORE': CatalogOptionPresentation(
    '存储选型',
    '为每个数据域选择内存、关系库、文档库或对象存储。',
  ),
  'DATA.ACCESS': CatalogOptionPresentation(
    '数据访问',
    '选择 SQL、映射框架、Repository 或事件存储。',
  ),
  'DATA.DISTRIBUTION': CatalogOptionPresentation(
    '数据分布',
    '决定单库、分库分表、读写分离与区域主写。',
  ),
  'DATA.CACHE': CatalogOptionPresentation(
    '缓存策略',
    '选择本地缓存、Redis 二级缓存、负缓存与失效方式。',
  ),
  'DATA.WRITE': CatalogOptionPresentation(
    '写入策略',
    '选择事务提交、cache-aside、write-behind 或 outbox。',
  ),
  'DATA.CONSISTENCY': CatalogOptionPresentation(
    '一致性',
    '选择单 owner、版本 CAS、事务、幂等键或补偿。',
  ),
  'DATA.FAILURE': CatalogOptionPresentation(
    '存储故障处理',
    '定义失败、退避、只读、暂停玩法或人工对账。',
  ),
  'DATA.RECOVERY': CatalogOptionPresentation(
    '数据恢复',
    '选择备份、快照、重放、检查点与迁移手段。',
  ),
  'DATA.BACKUP': CatalogOptionPresentation(
    '备份与恢复目标',
    '为每个数据域声明备份位置、保留、RPO/RTO、恢复演练和删除边界。',
    candidateTitle: '备份方式',
    candidateHint: '备份不是“有存储”即成立；无备份也必须显式声明。',
  ),

  // 11 定时任务
  'SCHED.CLOCK': CatalogOptionPresentation(
    '时钟基准',
    '选择 wall clock、monotonic、业务日历或假时钟。',
  ),
  'SCHED.LOCAL': CatalogOptionPresentation(
    '任务触发方式',
    '选择 fixed-rate、cron、时间轮或延迟队列。',
  ),
  'SCHED.PERSIST': CatalogOptionPresentation(
    '任务状态存储',
    '选择内存、数据库或事件日志；调度器产品单独选择。',
  ),
  'SCHED.DISTRIBUTED': CatalogOptionPresentation(
    '分布式协调',
    '选择 leader、租约、分片或队列 worker 等协调方式。',
  ),
  'SCHED.PRODUCT': CatalogOptionPresentation(
    '调度器实现',
    '选择 Quartz、XXL-JOB、ElasticJob、Kubernetes CronJob 或外部调度器。',
  ),
  'SCHED.OVERLAP': CatalogOptionPresentation(
    '重叠执行',
    '决定禁止重叠、合并、跳过或按 key 串行。',
  ),
  'SCHED.RETRY': CatalogOptionPresentation(
    '任务失败与重试',
    '选择不重试、退避、死信或人工重跑。',
  ),

  // 12 线程模型与线程池
  'EXEC.MODEL': CatalogOptionPresentation(
    '执行模型',
    '选择单线程、lane、Actor、虚拟线程或计算池。',
  ),
  'EXEC.DOMAIN': CatalogOptionPresentation(
    '执行域划分',
    '区分网络 IO、业务 owner、阻塞 IO 与调度线程。',
  ),
  'EXEC.BOUND': CatalogOptionPresentation(
    '状态绑定',
    '规定玩家、房间、场景等状态绑定到哪个执行域。',
  ),
  'EXEC.POOL': CatalogOptionPresentation(
    '线程池机制',
    '为每个部署单元选择固定、弹性或虚拟线程池；队列和拒绝策略在配置页设置。',
  ),
  'EXEC.CALLBACK': CatalogOptionPresentation(
    '回调目标',
    '决定异步结果回到原 owner、专用 callback 还是消息投递。',
  ),
  'EXEC.CANCEL': CatalogOptionPresentation(
    '取消语义',
    '选择异步任务可中断或不可中断；不可中断取消仍需在安全点检查结果。',
  ),
  'EXEC.BUDGET': CatalogOptionPresentation(
    '执行预算',
    '设定 CPU、任务、队列、内存和阻塞时长上限。',
    candidateTitle: '预算维度',
    candidateHint: '可同时选择多个预算维度；需要汇总并校验总预算。',
  ),

  // 13 常见业务支撑
  'BIZ.IDENTITY': CatalogOptionPresentation(
    '身份与会话支撑',
    '玩家绑定、在线目录、多端与离线生命周期。',
  ),
  'BIZ.PROTECTION': CatalogOptionPresentation(
    '保护与限流',
    '按 IP、账号、设备、玩家和协议设置频率、并发和报文预算。',
  ),
  'BIZ.PROTECTION.RISK': CatalogOptionPresentation(
    '风险拦截',
    '选择验证码、封禁、异常行为探测和反作弊接口；需要证据和人工复核。',
  ),
  'BIZ.RECONNECT': CatalogOptionPresentation(
    '断线与恢复',
    '选择重进、快照、增量或重放等恢复手段。',
  ),
  'BIZ.PLAYER': CatalogOptionPresentation(
    '角色生命周期',
    '建角、选角、加载、保存、登出和删除。',
  ),
  'BIZ.MATCH': CatalogOptionPresentation(
    '匹配与对局',
    '组队、匹配、准备、开局、结算和重赛流程。',
  ),
  'BIZ.ECONOMY': CatalogOptionPresentation(
    '经济与资产',
    '背包、货币、交易、支付、奖励和排行榜的支撑边界。',
  ),
  'BIZ.SOCIAL': CatalogOptionPresentation(
    '社交与聊天',
    '好友、私聊、群聊、公会、举报和屏蔽的支撑范围。',
    candidateTitle: '社交功能',
    candidateHint: '可同时启用多项社交功能；消息留存和举报处理单独定义。',
  ),
  'BIZ.GAMEPLAY': CatalogOptionPresentation(
    '玩法状态',
    '状态机、技能、战斗、任务、掉落和回放等玩法支撑。',
  ),

  // 14 异常体系
  'ERR.REPRESENTATION': CatalogOptionPresentation(
    '错误表示',
    '选择 Result、业务异常、统一 envelope 或批量结果。',
  ),
  'ERR.CLASS': CatalogOptionPresentation(
    '错误分类',
    '区分输入、业务拒绝、权限、超时和未知提交等类别。',
  ),
  'ERR.BOUNDARY': CatalogOptionPresentation(
    '错误边界',
    '明确客户端、RPC、任务、持久化等边界的分类责任。',
  ),
  'ERR.ACTION': CatalogOptionPresentation(
    '错误处置',
    '决定返回、重试、降级、拒绝或人工对账。',
  ),
  'ERR.EXPOSURE': CatalogOptionPresentation(
    '错误暴露',
    '决定哪些信息对客户端可见，哪些只进入诊断。',
  ),
  'ERR.CODE': CatalogOptionPresentation(
    '错误码',
    '定义稳定编码、用户文案键与可重试标志。',
  ),

  // 15 日志与业务埋点
  'LOG.FACADE': CatalogOptionPresentation(
    '日志门面',
    '选择 SLF4J、领域门面或结构化事件 API。',
  ),
  'LOG.BACKEND': CatalogOptionPresentation(
    '日志实现',
    '选择 Logback、Log4j2、stdout 或异步 appender。',
  ),
  'LOG.EVENT': CatalogOptionPresentation(
    '日志事件',
    '定义业务、行为、经济、安全与审计事件分类。',
  ),
  'LOG.SINK': CatalogOptionPresentation(
    '日志出口',
    '选择本地文件、OTel、Kafka 或分析仓库。',
  ),
  'LOG.DURABILITY': CatalogOptionPresentation(
    '日志可靠性',
    '选择可丢调试、有限采样、可靠队列或同步审计。',
  ),
  'LOG.CONTEXT': CatalogOptionPresentation(
    '日志上下文',
    '规定 service、trace、player 等上下文字段与脱敏。',
  ),
  'LOG.RETENTION': CatalogOptionPresentation(
    '日志保留触发',
    '选择按时间、大小或事件触发保留；到期动作单独定义。',
  ),
  'LOG.RETENTION.ACTION': CatalogOptionPresentation(
    '日志到期处理',
    '选择冷热分层、删除、合规保留或访问审计；可以组合。',
  ),

  // 16 系统监控
  'OBS.METRIC': CatalogOptionPresentation(
    '指标实现',
    '选择 Prometheus/Micrometer、OTel metrics 或 JMX。',
  ),
  'OBS.METRIC.SCOPE': CatalogOptionPresentation(
    '指标覆盖',
    '选择运行时/JVM、业务/玩法、队列/池/数据等指标范围；可以组合。',
  ),
  'OBS.TRACE': CatalogOptionPresentation(
    '追踪埋点',
    '选择手动 span、库集成或 agent。',
  ),
  'OBS.TRACE.EXPORT': CatalogOptionPresentation(
    '追踪导出与采样',
    '选择 OTLP、头部/尾采样和跨组件关联；需要共享 trace ID。',
  ),
  'OBS.HEALTH': CatalogOptionPresentation(
    '健康探针',
    '选择 liveness、readiness、startup 等部署探针。',
  ),
  'OBS.HEALTH.OPERATIONAL': CatalogOptionPresentation(
    '运行状态检查',
    '选择依赖健康、排空、维护、容量和配置版本检查；可以组合。',
  ),
  'OBS.ALERT': CatalogOptionPresentation(
    '告警信号',
    '选择阈值、错误率、延迟、积压、资源或业务异常等触发信号。',
  ),
  'OBS.ALERT.BEHAVIOR': CatalogOptionPresentation(
    '告警行为',
    '选择恢复通知、抑制和合并；需要定义窗口和升级路径。',
  ),
  'OBS.INCIDENT': CatalogOptionPresentation(
    '事故响应',
    '选择值班、状态页、事故时间线、升级和复盘；告警之后仍需要响应边界。',
    candidateTitle: '响应事项',
    candidateHint: '可同时启用多项；需要定义值班、沟通、升级和复盘证据。',
  ),
  'OBS.DIAG': CatalogOptionPresentation(
    '运行诊断',
    '使用 JFR、线程 dump、火焰图或请求采样。',
  ),
  'OBS.SLO': CatalogOptionPresentation(
    '服务目标',
    '选择要定义的延迟、成功率、在线人数、结算时限或数据保存目标。',
    candidateTitle: '目标维度',
    candidateHint: '可同时定义多个服务目标；具体阈值需要负载证据。',
  ),

  // 17 对外第三方接口
  'ADMIN.ACCOUNT.CAPABILITY': CatalogOptionPresentation(
    'GM 账号运营功能',
    '选择管理后台需要支持哪些账号生命周期操作；这些不是玩家登录方式。',
    candidateTitle: '运营功能',
    candidateHint: '可同时启用多项；每项仍需要审批、审计和数据生命周期边界。',
  ),
  'EXT.GM': CatalogOptionPresentation(
    'GM 与运营入口',
    '选择运营指令的通道；权限、审批与审计在访问控制中定义。当前可生成独立本机维护开关，其他 GM 场景仍需实现。',
  ),
  'EXT.GM.CONTROL': CatalogOptionPresentation(
    'GM 访问控制',
    '选择审批流、dry-run、RBAC 和 IP 白名单；这些控制适用于所有入口。',
  ),
  'EXT.BI': CatalogOptionPresentation(
    '数据与 BI 接口',
    '选择事件流、批文件或数据仓库出口。',
  ),
  'EXT.PAY': CatalogOptionPresentation(
    '支付与订单',
    '覆盖渠道回调、主动查询、补单、退款与对账。',
  ),
  'EXT.PLATFORM': CatalogOptionPresentation(
    '平台功能',
    '接入平台登录、成就、排行、推送和应用商店服务。',
  ),
  'EXT.WEBHOOK': CatalogOptionPresentation(
    'Webhook 方向',
    '为每个 Webhook 端点选择入站订阅或出站通知。',
  ),
  'EXT.WEBHOOK.DELIVERY': CatalogOptionPresentation(
    'Webhook 校验与投递',
    '选择签名、时间窗、重试和死信；入站与出站可以分别配置。',
  ),
  'EXT.SECRET': CatalogOptionPresentation(
    '密钥与证书',
    '选择环境变量、密钥服务或证书轮换方式。',
  ),
  'EXT.IDEMPOTENCY': CatalogOptionPresentation(
    '外部请求幂等',
    '使用请求键、去重表或状态查询避免重复副作用。',
  ),
  'DIST.CHANNEL': CatalogOptionPresentation(
    '发行渠道',
    '决定游戏通过哪些发行渠道上线：包体、平台、账号映射和区服可见性。'
        '发行渠道与游戏内分线（REALM.CHANNEL）含义不同，应分别配置。',
    candidateTitle: '渠道模式',
    candidateHint: '多渠道发行要求账号多身份映射；适配器默认内嵌登录/网关，独立部署是高级选项。',
  ),
  'DIST.CHANNEL.VISIBILITY': CatalogOptionPresentation(
    '渠道区服可见性',
    '决定每个渠道能看到哪些区服；可见性是目录读模型的派生过滤，不修改区服事实。',
    candidateTitle: '可见性规则',
    candidateHint: '可组合多条规则；规则变化通过目录变更事件刷新，已有会话按 TTL 继续。',
  ),
  'DIST.CHANNEL.ACCOUNT': CatalogOptionPresentation(
    '渠道账号映射',
    '决定渠道账号如何映射到游戏账号；与玩家登录方式分开定义。',
    candidateTitle: '映射方式',
    candidateHint: '多身份映射需要定义冲突、绑定与解绑策略；映射是数据域，不是登录选项。',
  ),

  // 18 默认参数
  'DEF.PROJECT': CatalogOptionPresentation(
    '工程建议默认',
    '选择 Java 版本、构建工具和包名等建议值；实际值在配置页确认。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),
  'DEF.ENDPOINT': CatalogOptionPresentation(
    '端点建议默认',
    '选择建议的监听地址和端口；实际端点以架构页为准。',
    candidateTitle: '建议默认项',
    candidateHint: '这些是建议默认项，不是实现候选；实际端点以架构页为准。',
  ),
  'DEF.AUTH': CatalogOptionPresentation(
    '身份建议默认',
    '选择会话、临时凭据、握手、心跳和重连的建议值。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),
  'DEF.FLOW': CatalogOptionPresentation(
    '流量保护建议默认',
    '选择连接数、在途请求、消息大小和出站预算的建议值。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),
  'DEF.RPC': CatalogOptionPresentation(
    'RPC 建议预算',
    '选择 deadline、连接、重试和在途上限的建议值。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),
  'DEF.EXEC': CatalogOptionPresentation(
    '执行建议默认',
    '选择 lane、队列、阻塞 IO 和虚拟线程的建议值。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),
  'DEF.DATA': CatalogOptionPresentation(
    '数据建议默认',
    '选择连接数、查询超时、缓存容量和保存时间的建议值。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),
  'DEF.SCHED': CatalogOptionPresentation(
    '调度建议默认',
    '选择触发线程、重叠策略和优雅关闭时间的建议值。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),
  'DEF.OBS': CatalogOptionPresentation(
    '观测建议默认',
    '选择日志级别、输出、指标周期和采样的建议值。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),
  'DEF.SECURITY': CatalogOptionPresentation(
    '管理面建议默认',
    '选择 GM、热更和远程调试默认关闭的建议项。',
    candidateTitle: '建议默认值',
    candidateHint: '这些是建议默认值，不是实现候选；实际值在配置页确认。',
  ),

  // 19 项目构建组织
  'BUILD.SYSTEM': CatalogOptionPresentation(
    '构建工具',
    '选择 Maven 或 Gradle。',
  ),
  'BUILD.REPRODUCIBILITY': CatalogOptionPresentation(
    '构建可复现性',
    '选择 Wrapper、离线镜像、依赖锁定等可复现措施。',
  ),
  'BUILD.WEB': CatalogOptionPresentation(
    'Web 层',
    '决定是否包含 HTTP 入口，以及使用哪种 Web 运行时。',
  ),
  'BUILD.CONTAINER': CatalogOptionPresentation(
    '运行时容器',
    '选择显式组合、Spring、Micronaut 或 Quarkus 等容器。',
  ),
  'BUILD.MODULE': CatalogOptionPresentation(
    '模块结构',
    '决定单模块分包、多模块或按服务独立工程。',
  ),
  'BUILD.DEPENDENCY': CatalogOptionPresentation(
    '依赖与仓库',
    '声明依赖来源、锁定摘要、许可证和 SBOM。',
  ),
  'BUILD.PROCESS': CatalogOptionPresentation(
    '进程入口',
    '决定单入口、多入口或按职责拆分进程。',
  ),
  'BUILD.QUALITY': CatalogOptionPresentation(
    '质量门禁',
    '选择测试、静态检查、覆盖率与格式化工具。',
  ),
  'BUILD.OWNERSHIP': CatalogOptionPresentation(
    '文件所有权',
    '区分生成文件、用户文件和模板区域，保护手写代码。',
  ),
  'BUILD.CICD': CatalogOptionPresentation(
    '交付流水线',
    '选择 CI/CD、GitOps、制品签名、环境晋级和回滚。',
    candidateTitle: '交付方式',
    candidateHint: '交付链是组件层之外的独立边界；需要声明环境、凭据、制品和回滚。',
  ),

  // 20 测试、模拟与开发支持
  'TEST.CONTRACT': CatalogOptionPresentation(
    '契约测试',
    '选择消费者驱动、提供方验证、schema 兼容或消息回放。',
    candidateTitle: '契约策略',
    candidateHint: '需要定义版本、样本、兼容窗口和失败门禁。',
  ),
  'TEST.CLIENT': CatalogOptionPresentation(
    '测试客户端',
    '选择 CLI、机器人、浏览器或协议回放驱动。',
  ),
  'TEST.LEVEL': CatalogOptionPresentation(
    '测试层级',
    '选择单元、组件、契约、集成、端到端与性能测试。',
  ),
  'TEST.DEPENDENCY': CatalogOptionPresentation(
    '测试替身',
    '选择 fake、mock、Testcontainers 或受控测试服务。',
  ),
  'TEST.FAULT': CatalogOptionPresentation(
    '故障注入',
    '模拟延迟、断连、丢包、数据库故障与进程退出。',
  ),
  'TEST.PERF': CatalogOptionPresentation(
    '性能测试类型',
    '选择微基准、协议吞吐、并发机器人或长稳测试。',
  ),
  'TEST.PERF.METRIC': CatalogOptionPresentation(
    '性能指标',
    '选择 p95/p99、内存、队列或 GC 等度量；可以组合。',
  ),
  'TEST.DETERMINISM': CatalogOptionPresentation(
    '确定性',
    '使用假时钟、固定随机、单步 Tick 与回放。',
  ),
  'TEST.DELIVERY': CatalogOptionPresentation(
    '交付验证',
    '定义 smoke、自检、复现包与未执行清单。',
  ),
  'TEST.CONSOLE': CatalogOptionPresentation(
    '调试控制台',
    '选择 stdin、CLI、管理端点或受控命令 DSL。',
  ),

  // 21 补充候选
  'TOOL.PROJECT': CatalogOptionPresentation(
    '工具项目文件',
    '定义蓝图、草稿、离线目录与决策记录。',
  ),
  'RESOURCE.SOURCE': CatalogOptionPresentation(
    '资源来源',
    '选择内置、本地或远程资源。',
  ),
  'RESOURCE.CATALOG': CatalogOptionPresentation(
    '资源目录治理',
    '选择 schema、摘要、版本、许可、适配器和扩展包。',
  ),
  'IDENTIFIER.SUBJECT': CatalogOptionPresentation(
    'ID 覆盖对象',
    '选择需要定义 ID 的账号、玩家、角色、会话等对象。',
  ),
  'IDENTIFIER.MODE': CatalogOptionPresentation(
    'ID 格式',
    '为每个 ID 命名空间选择雪花、UUID、序列或租户前缀。',
  ),
  'IDENTIFIER.DETERMINISM': CatalogOptionPresentation(
    'ID 确定性输入',
    '选择时钟、时区和随机种子等可复现输入。',
  ),
  'SECRET.MODE': CatalogOptionPresentation(
    '密钥来源',
    '选择环境变量、文件引用、密钥服务或证书文件。',
  ),
  'SECRET.GOVERNANCE': CatalogOptionPresentation(
    '密钥治理',
    '选择证书轮换、脱敏、最小权限和访问审计。',
  ),
  'DEPLOY.MODE': CatalogOptionPresentation(
    '部署目标',
    '选择本地进程、Compose、容器、Kubernetes、VM 或托管服务。',
  ),
  'DEPLOY.STRATEGY': CatalogOptionPresentation(
    '发布策略',
    '选择一次性替换、滚动更新、蓝绿切换或金丝雀发布。',
  ),
  'RECOVERY.MODE': CatalogOptionPresentation(
    '恢复机制',
    '选择检查点、备份、重放、租约与迁服。',
  ),
  'GEN.LIFECYCLE': CatalogOptionPresentation(
    '生成生命周期',
    '定义预览、staging、重生成、冲突和回滚流程。',
  ),
  'GAME.RULES': CatalogOptionPresentation(
    '玩法规则表达',
    '选择状态机、规则 DSL 或脚本来描述玩法。',
  ),
};

/// 候选实现的补充说明。
///
/// 只登记“仅看标签无法判断业务含义”的候选；未登记的候选继续使用
/// 目录原文和工具提示，避免把所有目录都复制成第二套文案。
/// 外层 Map 的键是目录选项 ID，内层 Map 的键是候选标签，必须与
/// [CatalogOption.candidates] 完全一致。
class CatalogCandidatePresentation {
  /// 一句话说明该候选解决什么问题、会带来什么约束。
  final String description;

  /// 面向界面的自然名称；蓝图仍保存目录中的稳定候选值。
  final String? displayLabel;

  const CatalogCandidatePresentation(this.description, {this.displayLabel});
}

const Map<String, Map<String, CatalogCandidatePresentation>>
    catalogCandidatePresentations = {
  'AUTH.ACCOUNT': {
    '单身份账户': CatalogCandidatePresentation(
      '一个账号只绑定一个登录身份；更换渠道或登录方式时，需要迁移数据或新建账号。',
    ),
    '多身份账户': CatalogCandidatePresentation(
      '一个账号可绑定多个登录身份；需要指定主身份，并定义绑定验证、解绑和身份冲突规则。',
    ),
  },
  'ADMIN.ACCOUNT.CAPABILITY': {
    '游客升级': CatalogCandidatePresentation(
      '游客先产生进度，之后绑定正式身份时保留角色、资产和进度。',
    ),
    '账号找回': CatalogCandidatePresentation(
      '通过已验证的邮箱、手机、恢复码或客服流程恢复账号访问。',
    ),
    '账号合并': CatalogCandidatePresentation(
      '把两个重复账号的身份和资产合并到一个账号；需要冲突处理和审计。',
    ),
    '家庭组': CatalogCandidatePresentation(
      '多个账号可以归入同一共享组，并定义成员上限、共享权益和监护规则。',
      displayLabel: '共享组',
    ),
    '组织成员': CatalogCandidatePresentation(
      '账号可以加入团队，并定义管理员、成员角色和共享权益范围。',
      displayLabel: '团队成员',
    ),
    '封禁': CatalogCandidatePresentation(
      '对账号施加限期或永久访问限制，并记录依据、范围和到期时间。',
    ),
    '申诉': CatalogCandidatePresentation(
      '允许被限制的账号提交复核请求，并记录处理结果。',
    ),
    '账号注销': CatalogCandidatePresentation(
      '关闭账号，按保留期处理角色数据、审计记录和关联身份。',
    ),
    '数据导出': CatalogCandidatePresentation(
      '按用户请求导出账号、角色和交易等个人数据。',
    ),
  },
  'AUTH.SOURCE': {
    '本地模拟（无账号）': CatalogCandidatePresentation(
      '仅用于本地测试或离线演示，不接收公开网络身份。',
    ),
    'LAN（无账号）': CatalogCandidatePresentation(
      '仅限可信局域网；不把设备 ID 当作凭据。',
    ),
    'demo': CatalogCandidatePresentation(
      '演示身份，默认关闭，不能进入正式环境。',
    ),
    'guest': CatalogCandidatePresentation(
      '临时身份；需要升级、找回和过期策略。',
    ),
    '邮箱 OTP': CatalogCandidatePresentation(
      '邮箱一次性验证码；需要发送频率和重放保护。',
    ),
    '手机 OTP': CatalogCandidatePresentation(
      '手机短信验证码；需要发送配额、成本和号码变更处理。',
    ),
    'SAML': CatalogCandidatePresentation(
      '企业 SAML 断言；需要证书、时钟和断言重放校验。',
    ),
    '企业 SSO': CatalogCandidatePresentation(
      '企业统一登录；需要租户映射和登出同步。',
    ),
    '设备密钥证明': CatalogCandidatePresentation(
      '使用设备密钥校验设备身份；不能单独替代账号认证。',
      displayLabel: '设备密钥校验',
    ),
    'OAuth 票据兑换': CatalogCandidatePresentation(
      '将外部授权码换成服务端可校验的访问凭据。',
      displayLabel: 'OAuth 授权令牌',
    ),
    '平台游戏票据': CatalogCandidatePresentation(
      '校验游戏平台签发的身份凭据。',
      displayLabel: '平台游戏令牌',
    ),
  },
  'AUTH.ADMISSION': {
    'IP 限流': CatalogCandidatePresentation(
      '按来源 IP 限制尝试频率；代理场景需要可信来源地址。',
    ),
    '账号限流': CatalogCandidatePresentation(
      '按账号限制尝试频率，避免针对单一账号的撞库。',
    ),
    '设备限流': CatalogCandidatePresentation(
      '按设备或安装标识限制；设备标识可被重置，不能单独作为封禁依据。',
    ),
    '登录队列': CatalogCandidatePresentation(
      '登录高峰时排队并给出可观察的等待状态，避免直接把压力传到认证服务。',
    ),
    '验证码': CatalogCandidatePresentation(
      '在风险升高时要求人机校验；需要定义触发阈值、有效期和失败重试。',
    ),
  },
  'AUTH.ADMISSION.CONTROL': {
    '封禁': CatalogCandidatePresentation(
      '按账号施加限期或永久访问限制，并记录证据、范围和到期时间。',
    ),
    '维护准入': CatalogCandidatePresentation(
      '维护窗口只允许白名单或管理身份进入，普通登录返回明确状态。',
    ),
    '区域黑白名单': CatalogCandidatePresentation(
      '按区域、租户或来源范围允许/拒绝登录；需要定义名单来源和更新审计。',
    ),
    '风险评分': CatalogCandidatePresentation(
      '把多个信号汇总为风险等级；评分阈值和处置动作需要可解释。',
    ),
    '管理端强制下线': CatalogCandidatePresentation(
      '由运营或安全人员撤销当前会话；需要权限、原因和审计记录。',
    ),
  },
  'AUTH.BALANCE.SCOPE': {
    '按区域': CatalogCandidatePresentation('只在指定区域内的认证实例之间分配。'),
    '最低延迟': CatalogCandidatePresentation('按探测延迟选择较近实例，需要定义探测和过期。'),
    'owner 定向': CatalogCandidatePresentation('按账号或会话 owner 路由，避免有状态会话跨实例。'),
    '租户隔离': CatalogCandidatePresentation('按租户或社区限定可用的认证实例范围。'),
  },
  'AUTH.REPEAT.LIMIT': {
    '按设备限额': CatalogCandidatePresentation('限制同一设备的在线连接数；设备标识可被重置。'),
    '按渠道限额': CatalogCandidatePresentation('限制同一渠道或平台的在线连接数。'),
  },
  'AUTH.SERVER': {
    '同进程': CatalogCandidatePresentation('认证与游戏逻辑在同一进程内完成，部署最简单。'),
    '独立 Login': CatalogCandidatePresentation('独立登录服负责认证，再发放进入游戏服的凭据。'),
    '公共 Identity': CatalogCandidatePresentation('多个游戏或区域共享一个身份服务。'),
    '渠道适配层': CatalogCandidatePresentation('在游戏侧适配不同渠道 SDK 的身份结果。'),
    '外部 IdP + 本地映射': CatalogCandidatePresentation(
      '外部身份提供者负责认证，本地账号映射负责授权、绑定和角色归属。',
    ),
    '无服务器验证函数': CatalogCandidatePresentation(
      '用无状态函数校验短期凭据；不保存本地会话，需依赖外部身份源。',
    ),
  },
  'AUTH.TICKET': {
    '一次性接入票据': CatalogCandidatePresentation(
      '短期凭据只能用于一次接入，并需绑定目标服务和有效期限。',
      displayLabel: '一次性接入令牌',
    ),
    '短期连接票据': CatalogCandidatePresentation(
      '短期凭据用于建立连接，并绑定目标服务和有效期限。',
      displayLabel: '短期连接令牌',
    ),
    '设备证明': CatalogCandidatePresentation(
      '检查设备侧的可信信息；不能单独替代账号认证。',
      displayLabel: '设备校验',
    ),
    '恢复票据': CatalogCandidatePresentation(
      '短期凭据用于恢复会话，并限制可恢复的状态和次数。',
      displayLabel: '恢复令牌',
    ),
    '服务间票据': CatalogCandidatePresentation(
      '服务间调用使用短期凭据，并绑定调用方与目标服务。',
      displayLabel: '服务间凭据',
    ),
  },
  'AUTH.SESSION': {
    '内存 opaque': CatalogCandidatePresentation('会话只存在单进程内存，重启或换实例后失效。'),
    'Redis opaque': CatalogCandidatePresentation('不透明会话存放 Redis，支持跨实例撤销和轮换。'),
    '关系库 opaque': CatalogCandidatePresentation('会话存关系库，便于审计但每次校验有数据库成本。'),
    '短期签名 Token': CatalogCandidatePresentation('自包含签名凭据，校验无需查库，但立即撤销更困难。'),
    '访问+刷新双 Token': CatalogCandidatePresentation('短期访问凭据配长期刷新凭据；刷新需要轮换和重放保护。'),
    '混合 session index':
        CatalogCandidatePresentation('签名凭据配服务端索引，在无状态校验和撤销之间折中。'),
  },
  'AUTH.GATEWAY': {
    '控制面/数据面双网关': CatalogCandidatePresentation(
      '控制面与游戏数据面分别部署网关；两者可以共享或分离认证边界。',
    ),
  },
  'REALM.MODEL': {
    '单逻辑世界': CatalogCandidatePresentation('所有玩家共享一个逻辑世界，部署和路由最简单。'),
    '大区+独立逻辑服': CatalogCandidatePresentation('大区作为目录和账号边界，内部再拆分独立逻辑服。'),
    '大区大服+频道': CatalogCandidatePresentation(
      '大区承载统一世界，并通过多条分线分流玩家或场景。',
      displayLabel: '大区大服+分线',
    ),
    '区域接入+全球账号': CatalogCandidatePresentation(
      '区域接入负责延迟和数据驻留，全球账号负责跨区身份；两者分别配置。',
    ),
    '按局分配': CatalogCandidatePresentation('每个对局创建或分配独立实例，结束后回收。'),
    '副本': CatalogCandidatePresentation('从常驻世界创建临时副本，承载战斗或活动。'),
    '混合常驻+副本': CatalogCandidatePresentation('常驻世界承载社交和成长，副本承载临时玩法。'),
    '租户/社区独立世界': CatalogCandidatePresentation('每个租户或社区拥有独立世界和目录边界。'),
  },
  'REALM.CHANNEL': {
    '无频道': CatalogCandidatePresentation(
      '整个逻辑世界共用同一条玩家分线。',
      displayLabel: '无分线',
    ),
    '固定频道': CatalogCandidatePresentation(
      '玩家进入预先配置的固定分线。',
      displayLabel: '固定分线',
    ),
    '动态频道': CatalogCandidatePresentation(
      '系统按负载或规则动态创建和回收分线。',
      displayLabel: '动态分线',
    ),
  },
  'AUTH.STEP': {
    '接入票据': CatalogCandidatePresentation(
      '签发短期凭据，让玩家连接到选定的游戏服务。',
      displayLabel: '接入凭据',
    ),
  },
  'REALM.REGION.ISOLATION': {
    '按延迟': CatalogCandidatePresentation('优先选择网络延迟较低的区域。'),
    '合规隔离': CatalogCandidatePresentation('按数据驻留、跨境或监管要求限制区域。'),
    '租户隔离': CatalogCandidatePresentation('不同租户或社区使用独立的区域范围。'),
  },
  'REALM.CHANNEL.PARTITION': {
    '地图分片': CatalogCandidatePresentation('按地图或空间区域拆分场景状态。'),
    '场景分片': CatalogCandidatePresentation('按场景实例拆分，边界和迁移需要定义。'),
    '兴趣区域': CatalogCandidatePresentation('按玩家可见范围裁剪同步和实体加载。'),
    '实例池': CatalogCandidatePresentation('预先创建可复用场景实例，降低开房延迟。'),
  },
  'REALM.MATCH.INSTANCE': {
    '专用对局实例': CatalogCandidatePresentation('每局使用独立进程或实例，隔离性最好。'),
    '临时副本': CatalogCandidatePresentation('按需创建副本，结束后回收。'),
    '赛事实例': CatalogCandidatePresentation('为赛事固定实例和版本，强调审计与观战。'),
  },
  'REALM.STATE.REPLICATION': {
    '世界分片': CatalogCandidatePresentation('按世界或空间拆分状态，并定义跨分片边界。'),
    '复制': CatalogCandidatePresentation('把状态复制到只读区域或副本；需要定义主写和延迟。'),
    '快照': CatalogCandidatePresentation('定期保存不可变快照，用于恢复和迁移。'),
  },
  'REALM.CROSS': {
    '跨服活动': CatalogCandidatePresentation('角色临时进入其他区服参与活动，结果需要回到原区服结算。'),
    '临时跨服': CatalogCandidatePresentation('只为单次对局或活动复制角色状态，不改变永久归属。'),
  },
  'PROTO.GEN': {
    '构建期生成': CatalogCandidatePresentation(
      '从 schema 在构建阶段生成代码；产物需要版本和摘要。',
    ),
    '运行时反射': CatalogCandidatePresentation(
      '运行时解析 schema；启动成本和兼容性需要验证。',
    ),
    '手写映射': CatalogCandidatePresentation(
      '手写序列化和映射；需要契约测试防止漂移。',
    ),
  },
  'PROTO.GEN.TARGET': {
    'Java': CatalogCandidatePresentation('生成 Java 类型和编解码代码。'),
    'C#': CatalogCandidatePresentation('生成 C# 类型和编解码代码。'),
    'Dart': CatalogCandidatePresentation('生成 Dart 类型和编解码代码。'),
    'TypeScript': CatalogCandidatePresentation('生成 TypeScript 类型和编解码代码。'),
    'Go': CatalogCandidatePresentation('生成 Go 类型和编解码代码。'),
    'Rust': CatalogCandidatePresentation('生成 Rust 类型；需要确认工具链和 FFI 边界。'),
  },
  'CFG.CSV': {
    '单字段头': CatalogCandidatePresentation(
      '第一行是字段名，类型和说明在外部 schema。',
    ),
    '多行头（字段/类型/可见性/说明）': CatalogCandidatePresentation(
      '前几行分别描述字段、类型、可见性和说明。',
    ),
    '外部 schema': CatalogCandidatePresentation(
      'CSV 只提供数据，字段定义在 schema 文件。',
    ),
  },
  'CFG.CSV.PARSER': {
    '自定义分隔符': CatalogCandidatePresentation('不是逗号分隔时声明分隔符。'),
    '引号转义': CatalogCandidatePresentation('字段内包含分隔符或换行时使用引号转义。'),
    'BOM': CatalogCandidatePresentation('读取带 BOM 的 UTF-8 文件。'),
    '多行单元格': CatalogCandidatePresentation('允许单元格内换行。'),
    '完整 CSV 解析': CatalogCandidatePresentation('使用完整解析器，不用简单 split。'),
  },
  'EXEC.POOL': {
    '固定大小池': CatalogCandidatePresentation('固定 worker 数，容量可预测。'),
    '弹性池': CatalogCandidatePresentation('按负载增减 worker，需要上限和回收策略。'),
    '虚拟线程池': CatalogCandidatePresentation('适合阻塞 IO；需要验证平台和库兼容性。'),
  },
  'OBS.SLO': {
    '延迟': CatalogCandidatePresentation('请求或对局延迟目标。'),
    '成功率': CatalogCandidatePresentation('成功请求或对局完成比例。'),
    '在线人数': CatalogCandidatePresentation('同时在线或活跃连接目标。'),
    '结算时限': CatalogCandidatePresentation('对局结束后完成结算的时间目标。'),
    '数据保存目标': CatalogCandidatePresentation('关键数据落盘或可恢复的时间目标。'),
  },
  'BUILD.MODULE': {
    '单模块分包': CatalogCandidatePresentation('一个构建模块内按包划分职责，依赖最少。'),
    '多模块契约/业务/适配/启动': CatalogCandidatePresentation(
      '按契约、业务、适配和启动拆分模块；需要维护依赖方向。',
    ),
    '按服务独立工程': CatalogCandidatePresentation('每个服务独立构建和发布，跨服务契约显式化。'),
    '共享 BOM': CatalogCandidatePresentation('统一管理依赖版本；不自动等于多模块。'),
  },
  'ROLE.SCALE.DIMENSION': {
    '按区服': CatalogCandidatePresentation('按区服或区域增减实例。'),
    '按房间': CatalogCandidatePresentation('按房间数量或活跃对局增减实例。'),
    '按热点': CatalogCandidatePresentation('按热点实体或场景负载扩容。'),
    '按队伍亲和': CatalogCandidatePresentation('把同一队伍或社交组尽量放在同一实例。'),
  },
  'CONN.FLOW.OVERFLOW': {
    '丢弃': CatalogCandidatePresentation('队列满时丢弃消息；需要定义可丢类别和计数。'),
    '合并': CatalogCandidatePresentation('合并同类状态更新，减少出站消息数量。'),
    '断开': CatalogCandidatePresentation('队列持续超限时断开慢客户端，保护其他连接。'),
    '优先级': CatalogCandidatePresentation('按消息优先级决定保留和丢弃顺序。'),
  },
  'EXEC.CANCEL': {
    '可中断取消': CatalogCandidatePresentation('任务收到取消后尽快停止，并清理已占用资源。'),
    '不可中断取消': CatalogCandidatePresentation('任务继续运行到安全点；调用方需要知道结果仍可能生效。'),
  },
  'BIZ.PROTECTION.RISK': {
    '验证码': CatalogCandidatePresentation('在风险升高时要求人机校验。'),
    '封禁': CatalogCandidatePresentation('按账号或设备施加访问限制，并保留证据和到期时间。'),
    '异常行为探测': CatalogCandidatePresentation('检测异常频率、路径或输入模式；结果进入复核而不是直接定罪。'),
    '反作弊接口': CatalogCandidatePresentation('对接外部反作弊服务，定义证据、隐私和误判处理。'),
  },
  'LOG.RETENTION.ACTION': {
    '冷热分层': CatalogCandidatePresentation('按访问频率把日志迁移到不同存储层。'),
    '删除': CatalogCandidatePresentation('到期删除日志；需要确认合规保留不会与之冲突。'),
    '合规保留': CatalogCandidatePresentation('按法规或审计要求锁定保留期限。'),
    '访问审计': CatalogCandidatePresentation('记录谁在何时因何目的读取了日志。'),
  },
  'EXT.GM.CONTROL': {
    '审批流': CatalogCandidatePresentation('高风险操作在双人或多级审批后执行。'),
    'dry-run': CatalogCandidatePresentation('先展示影响范围和变更结果，不实际写入。'),
    'RBAC': CatalogCandidatePresentation('按角色限制可执行的 GM 指令和数据范围。'),
    'IP 白名单': CatalogCandidatePresentation('只允许受信网络访问管理入口。'),
  },
  'EXT.WEBHOOK.DELIVERY': {
    '签名': CatalogCandidatePresentation('对请求体签名并校验来源和完整性。'),
    '时间窗': CatalogCandidatePresentation('拒绝过期请求，降低重放风险。'),
    '重试': CatalogCandidatePresentation('对可重试失败按退避重投；需要幂等键。'),
    '死信': CatalogCandidatePresentation('超过重试上限后保留消息，等待人工重放。'),
  },
  'DEF.AUTH': {
    '票据 30s': CatalogCandidatePresentation(
      '建议接入凭据的有效期为 30 秒；具体时长需结合登录和连接流程确认。',
      displayLabel: '接入凭据有效期 30s',
    ),
    '心跳间隔 10s': CatalogCandidatePresentation('建议每 10 秒发送一次应用心跳。'),
    '心跳超时 30s': CatalogCandidatePresentation('超过 30 秒未收到心跳判定连接异常。'),
  },
  'DEF.FLOW': {
    '出站队列 256 条': CatalogCandidatePresentation('建议每个连接最多排队 256 条出站消息。'),
    '出站字节 1MiB': CatalogCandidatePresentation('建议每个连接出站队列最多占用 1 MiB。'),
  },
  'DEF.EXEC': {
    '阻塞 IO 核心 8': CatalogCandidatePresentation('建议阻塞 IO 执行域的核心线程数。'),
    '阻塞 IO 最大 64': CatalogCandidatePresentation('建议阻塞 IO 执行域的最大线程数。'),
  },
  'DEF.DATA': {
    '本地缓存 10000 条': CatalogCandidatePresentation('建议本地缓存的对象条数上限。'),
    '本地缓存 TTL 300s': CatalogCandidatePresentation('建议本地缓存条目的存活时间。'),
  },
  'RESOURCE.SOURCE': {
    '内置素材': CatalogCandidatePresentation('随工具或工程内置，版本随发布。'),
    '本地素材': CatalogCandidatePresentation('来自本地目录；生成前需要摘要和许可。'),
    '远程素材': CatalogCandidatePresentation('来自远程仓库；只保存引用，不自动下载。'),
  },
  'RESOURCE.CATALOG': {
    'schema': CatalogCandidatePresentation('资源清单的结构定义。'),
    '摘要': CatalogCandidatePresentation('内容哈希，用于检测漂移。'),
    '版本': CatalogCandidatePresentation('资源版本和兼容范围。'),
    '许可': CatalogCandidatePresentation('使用条款和归属。'),
    '适配器': CatalogCandidatePresentation('不同来源的读取接口。'),
    '扩展包': CatalogCandidatePresentation('可选资源包及其依赖。'),
  },
  'IDENTIFIER.SUBJECT': {
    '账号 ID': CatalogCandidatePresentation('账号主键，需要跨登录身份稳定。'),
    '玩家 ID': CatalogCandidatePresentation('玩家身份主键，不等同于账号 ID。'),
    '角色 ID': CatalogCandidatePresentation('角色主键，通常按区服或世界唯一。'),
    '会话 ID': CatalogCandidatePresentation('一次登录会话的主键。'),
    '服务器 ID': CatalogCandidatePresentation('逻辑服或实例的主键。'),
    '房间 ID': CatalogCandidatePresentation('对局或房间的主键。'),
    '订单 ID': CatalogCandidatePresentation('支付或交易订单的主键。'),
    '事件 ID': CatalogCandidatePresentation('事件、审计或消息的主键。'),
  },
  'IDENTIFIER.MODE': {
    '雪花': CatalogCandidatePresentation('时间有序的 64 位 ID；依赖时钟。'),
    'UUID': CatalogCandidatePresentation('无需中心协调；索引局部性较差。'),
    '数据库序列': CatalogCandidatePresentation('中心序列；需要数据库可用性。'),
    '租户前缀': CatalogCandidatePresentation('在 ID 前加租户命名空间。'),
  },
  'IDENTIFIER.DETERMINISM': {
    '时钟': CatalogCandidatePresentation('固定或可控时钟。'),
    '时区': CatalogCandidatePresentation('业务日历使用的时区。'),
    '随机种子': CatalogCandidatePresentation('可复现的随机输入。'),
  },
  'SECRET.MODE': {
    '环境变量': CatalogCandidatePresentation('从进程环境注入，适合本地和容器。'),
    '文件引用': CatalogCandidatePresentation('从挂载文件读取，适合密钥卷。'),
    '密钥服务': CatalogCandidatePresentation('从外部密钥服务按需获取。'),
    '证书文件': CatalogCandidatePresentation('使用 PEM/JKS 等证书文件。'),
  },
  'SECRET.GOVERNANCE': {
    '证书轮换': CatalogCandidatePresentation('按周期或事件替换证书和密钥。'),
    '脱敏': CatalogCandidatePresentation('日志和诊断中隐藏敏感值。'),
    '最小权限': CatalogCandidatePresentation('只授予运行所需的最小访问范围。'),
    '访问审计': CatalogCandidatePresentation('记录谁在何时读取或使用了密钥。'),
  },
  'DEPLOY.MODE': {
    '本地进程': CatalogCandidatePresentation('直接在本机启动进程。'),
    'Compose': CatalogCandidatePresentation('用 Compose 编排多容器本地环境。'),
    '容器': CatalogCandidatePresentation('以容器镜像部署到运行平台。'),
    'Kubernetes': CatalogCandidatePresentation('由 Kubernetes 管理副本、服务和滚动发布。'),
    'VM': CatalogCandidatePresentation('部署到虚拟机。'),
    '托管服务': CatalogCandidatePresentation('使用云厂商托管运行环境。'),
  },
  'DEPLOY.STRATEGY': {
    '一次性替换': CatalogCandidatePresentation('停止旧版本后启动新版本。'),
    '滚动更新': CatalogCandidatePresentation('分批替换实例，控制不可用窗口。'),
    '蓝绿切换': CatalogCandidatePresentation('并行运行两套环境后切换流量。'),
    '金丝雀发布': CatalogCandidatePresentation('先向小比例流量发布，再逐步扩大。'),
  },
  'BIZ.SOCIAL': {
    '好友': CatalogCandidatePresentation('好友关系、请求和黑名单。'),
    '私聊': CatalogCandidatePresentation('一对一消息和离线消息。'),
    '频道聊天': CatalogCandidatePresentation(
      '世界、区域或房间范围内的群聊。',
      displayLabel: '世界/区域/房间群聊',
    ),
    '公会': CatalogCandidatePresentation('公会成员、权限和共享资产。'),
    '邮件社交': CatalogCandidatePresentation('系统邮件和玩家邮件。'),
    '举报与屏蔽': CatalogCandidatePresentation('举报、审核和屏蔽关系。'),
  },
  'NET.SECURITY': {
    'UDP 握手票据': CatalogCandidatePresentation(
      '建立 UDP 会话前校验短期凭据，并将其与客户端和目标服务绑定。',
      displayLabel: 'UDP 握手令牌',
    ),
  },
  'CONN.RECONNECT': {
    '恢复票据': CatalogCandidatePresentation(
      '使用重连凭据找回原会话，并核对有效期、使用次数和状态版本。',
      displayLabel: '重连凭据',
    ),
  },
  'PROTO.VERSION': {
    '能力探测': CatalogCandidatePresentation(
      '连接建立时确认双方支持的协议功能，再选择可用的交互方式。',
      displayLabel: '协议功能探测',
    ),
  },
  'GAME.RULES': {
    '玩法配方': CatalogCandidatePresentation(
      '从可复用玩法模板开始，补充本游戏的状态变化、规则和验收步骤。',
      displayLabel: '玩法模板',
    ),
  },
};

/// 返回候选说明；未登记时返回 null，调用方继续使用原标签。
CatalogCandidatePresentation? catalogCandidatePresentation(
  String optionId,
  String label,
) =>
    catalogCandidatePresentations[optionId]?[label];

/// 返回选项展示文案；未登记的 ID 保留原 ID，用途留空。
CatalogOptionPresentation catalogOptionPresentation(String id) =>
    catalogOptionPresentations[id] ??
    CatalogOptionPresentation(id, '该选项尚未补充展示说明。');

/// 候选区标题统一由候选语义决定，不再按选择关系猜测。
String catalogCandidateKindTitle(CatalogCandidateKind kind) => switch (kind) {
      CatalogCandidateKind.implementation => '候选实现',
      CatalogCandidateKind.capability => '业务项 / 职责项',
      CatalogCandidateKind.strategy => '方案选择',
      CatalogCandidateKind.workflow => '流程节点',
      CatalogCandidateKind.value => '建议默认值',
      CatalogCandidateKind.dimension => '预算 / 目标维度',
    };

/// 候选区说明；具体选项仍可用 [CatalogOptionPresentation.candidateHint] 覆盖。
String catalogCandidateKindHint(CatalogCandidateKind kind) => switch (kind) {
      CatalogCandidateKind.implementation =>
        '这些是可替换的技术或产品实现；未绑定 provider 的候选仍会显示为实现缺口。',
      CatalogCandidateKind.capability =>
        '这些是本方案要覆盖的业务项或职责；每项仍需说明状态归属、失败处理和验收方式。',
      CatalogCandidateKind.strategy => '这些是同一目标下的方案策略；注意互斥项和组合顺序。',
      CatalogCandidateKind.workflow => '这些是流程或状态节点；按目录顺序保存，可在审查页核对。',
      CatalogCandidateKind.value => '这些是建议默认值，不是实现候选；实际值在配置页确认。',
      CatalogCandidateKind.dimension => '这些是要定义或度量的维度；选中维度后仍需填写具体目标或预算。',
    };

/// 返回稳定候选值对应的界面名称；未登记的候选沿用目录原文。
String catalogCandidateDisplayLabel(String optionId, String value) =>
    catalogCandidatePresentation(optionId, value)?.displayLabel ?? value;

/// 为界面中的候选说明套用展示名称，不改变目录中的候选值。
String catalogCandidateSpecificationDisplayText(
        String optionId, String value) =>
    value
        .split('、')
        .map((label) => catalogCandidateDisplayLabel(optionId, label.trim()))
        .join('、');

/// 将旧目录中的生硬术语转换为面向用户的自然表述。
///
/// 目录 ID 和候选原值保持稳定；该方法只用于界面、搜索结果和导出预览。
String catalogNaturalizeText(String value) => value
    .replaceAll('场景配方', '场景模板')
    .replaceAll('玩法配方', '玩法模板')
    .replaceAll('配方', '模板')
    .replaceAll('兑换票据', '使用凭据')
    .replaceAll('票据兑换', '令牌授权')
    .replaceAll('票据', '凭据')
    .replaceAll('所有权证明', '所有权核验')
    .replaceAll('容量证明', '容量依据')
    .replaceAll('证明依赖可以复现', '核对依赖可以复现')
    .replaceAll('证明身份', '验证身份')
    .replaceAll('能力契约', '业务契约')
    .replaceAll('能力目录', '业务目录')
    .replaceAll('能力缺口', '功能缺口')
    .replaceAll('业务能力', '业务功能')
    .replaceAll('垂直能力', '垂直功能')
    .replaceAll('能力', '功能')
    .replaceAll('家庭组', '共享组')
    .replaceAll('组织成员', '团队成员')
    .replaceAll('频道聊天', '世界/区域/房间群聊')
    .replaceAll('频道', '分线');

