# 服务端原型工具：垂直能力、场景与候选清单

目录版本：`2026.10.21.4`。此清单描述可讨论、可编辑的候选，不代表目标实现已绑定或已经验证。

全量范围：21 个主题（01–21）+ 第 22 项未命名扩展槽；183 个能力选项族；22 个场景配方；8 个核心流程场景；28 项垂直能力；242 个配置字段；235 条策略记录。

场景配方只写入带目录版本来源的待确认建议。它不会自动选定协议、线程模型、数据库、provider、容量或安全策略。当前引导工具负责保存设计与显示缺口。

## 选择关系和作用域

- `S`：同一对象/作用域单选；`M`：同一对象/作用域多选。
- `R(S)` / `R(M)`：选项对象可重复创建，每个对象内部单选/多选。
- `G`：有序流程或策略图；`V`：类型化值/字段；`D`：由其他决策派生的值。
- 作用域缩写沿用来源目录：`P` 项目、`RL` 区服、`RO` 逻辑职责、`DU` 部署、`EP` 端点、`LK` 链路、`DA` 数据域、`TK` 任务、`ENV` 环境。
- 组合标签中的实现名称是候选，不构成许可、版本、兼容性或 provider 完成证据。

## 场景配方（RECIPE-01–22）

| 配方 | 玩法/运行场景 | 架构候选 | 主要失败、恢复与边界 |
| --- | --- | --- | --- |
| `RECIPE-01` | 单人联网、离线成长、跨设备存档 | 认证+无状态HTTPS API；请求池/虚拟线程+事务；同进程或按需函数 | 可信时间、离线收益封顶、存档冲突、幂等领取；配置、支付可独立增加 |
| `RECIPE-02` | 异步回合、邮件棋、异步对战 | HTTP命令+可选推送；无常驻房间线程；持久回合状态+任务 | 数小时/天的deadline、重复提交、断线长时间恢复、对局存档 |
| `RECIPE-03` | 实时回合卡牌、棋牌、战棋 | 大厅/匹配/房间；TCP/WS；房间串行lane/Actor；回合定时 | 席位保留、超时托管、结算幂等、重连快照；公平性/审计按规则要求 |
| `RECIPE-04` | 休闲派对、小队合作、小型竞技 | WS/TCP/KCP可选；服务端房间权威；固定Tick或事件驱动 | 可合并状态、慢客户端隔离、断线重进；玩家主机模式另选RECIPE-08 |
| `RECIPE-05` | MOBA、动作竞技、竞速 | 认证/匹配控制面+专用对局实例；UDP/KCP；服务端Tick | 输入验证、状态快照/预测校正、区域延迟、结果耐久；客户端预测为配套任务 |
| `RECIPE-06` | FPS、大逃杀、高人数实时对局 | 专用权威模拟服务；UDP/QUIC评估、兴趣过滤；按局分配和容量上限 | 历史状态/延迟补偿、信息泄露边界、反作弊接口、观战；不默认提高人数即水平扩单局 |
| `RECIPE-07` | 确定性RTS/锁步、格斗回滚 | 服务端转发/验证或权威裁决；输入帧+回放；锁步或rollback分支 | 固定种子/时钟、跨端确定性、迟到输入、回滚窗口；转发端不等于完整权威模拟 |
| `RECIPE-08` | 玩家主机、P2P合作、局域网房间 | 服务端信令/票据/匹配，可选STUN/TURN/relay和结果验证；客户端托管模拟 | 主机可信度、迁移、中继费用、作弊容忍；LAN无账号与互联网认证分别配置 |
| `RECIPE-09` | dedicated server社区、私服、邀请制世界 | 服务目录+独立主机进程、社区管理、私有接入；可选中央账号 | 主机认证、版本分池、存档导入导出、封禁/白名单；社区状态不默认可信写官方经济 |
| `RECIPE-10` | MMO/RPG、常驻世界+副本 | 网关、玩家、场景、社交、匹配；owner路由、RPC/事件、AOI、实体串行 | 热点、场景迁移、重连、检查点；大区/频道/副本可同时存在 |
| `RECIPE-11` | 无缝开放世界、空间分区 | 区域/网格owner、边界订阅、跨区传送/交接；控制与实体同步分层 | 单实体写入归属、边界可见性、迁移冻结、负载偏斜；需专门空间模拟契约 |
| `RECIPE-12` | SLG、城建、行军、持续赛季世界 | 玩家/世界分片/联盟；长时持久任务、异步推送、领域事务/补偿 | 离线推进、行军重算、跨实体战斗、合服/赛季迁移；时间与日历策略显式 |
| `RECIPE-13` | 社交大厅+多个玩法共享资产 | 统一账号/社交/经济；多玩法独立房间池；每链路自选协议 | 共享资产写入归属、跨玩法结果幂等、功能版本；不能各玩法直接双写余额 |
| `RECIPE-14` | 沙盒、生存、UGC持续世界 | 常驻或玩家托管世界、实体分区、脚本/内容配置、快照+变更记录 | 世界保存体积、UGC权限/配额、脚本隔离、备份/恢复；完整编辑器不属自动交付 |
| `RECIPE-15` | 全球运营、多地区/平台/渠道 | 区域接入、区域对局池、公共身份映射、指定数据主区域 | 延迟、数据驻留、跨区一致性、配额/支付渠道、区域故障；不默认全球多主强一致 |
| `RECIPE-16` | 浏览器/H5/小游戏平台 | HTTPS/WS；平台票据/OIDC/guest；BFF Cookie或Token；WebTransport/WebRTC条件选 | 浏览器Origin、平台SDK限制、弱网/后台恢复；不能直接原生TCP/KCP |
| `RECIPE-17` | 移动弱网、间歇联网 | 连接恢复或短请求；幂等命令、消息序列、有界补发、离线队列输入 | 手机休眠、NAT变化、重复提交、恢复过期；客户端离线结果是否可信逐类验证 |
| `RECIPE-18` | 赛事、锦标赛、直播观战 | 赛事调度、专用对局、裁判接口、延迟观战、回放分发 | 权限、结果封存、重赛/取消规则、审计、隐藏信息与观战延迟 |
| `RECIPE-19` | 服务端模拟、机器人训练、玩法验证 | 单进程或多worker模拟；无玩家外网端点；假时钟/固定随机/批场景 | 可复现、不变量、快照比较、吞吐；未认证本地模拟不复用于公开入口 |
| `RECIPE-20` | GM、BI、对账、离线批处理 | 独立管理面、只读副本/事件流、持久工作流、审批和审计 | 权限、批量部分失败、断点续跑、补偿；不是玩家认证/网络栈的直接复制 |
| `RECIPE-21` | 极低流量、按需唤醒、serverless后端 | 无状态API/函数、托管身份/数据、消息worker；实时房间使用外部常驻实例 | 冷启动、时限、连接维持、定时限制、成本上限；需确认Java输出运行平台 |
| `RECIPE-22` | 与现成引擎headless服务器协作 | Java控制面/账号/经济，外部引擎负责物理和对局权威；RPC/消息桥 | 输出工程声明外部二进制/协议/许可；工具不能宣称自动生成引擎模拟代码 |

同一项目可组合多个配方，例如常驻世界 + 回合副本 + 全球区域接入；每个配方只是来源明确的建议。完整逐项组合样例和场景覆盖矩阵见 [`solution-recipes.zh-CN.md`](../../../docs/prototype/options/solution-recipes.zh-CN.md) 与 [`catalog-complete.zh-CN.md`](../../../docs/prototype/options/catalog-complete.zh-CN.md)。

## 核心流程场景（可组合）

### `SCENARIO-01` 单人联网与离线成长

无固定对局的角色成长、离线收益和跨设备存档。

- **典型流程：** 身份认证 → 读取玩家档案与存档版本 → 执行成长/离线收益计算 → 幂等结算并保存 → 跨设备重新读取
- **垂直能力：** `CAP.IDENTITY_ACCESS`、`CAP.PLAYER_PROFILE`、`CAP.PERSISTENCE_DURABILITY`、`CAP.ECONOMY_INVENTORY`
- **配方：** `RECIPE-01`
- **技术主题：** `01`、`03`、`09`、`10`、`11`、`13`、`14`、`15`、`16`、`18`、`19`、`20`
- **失败场景：** 跨设备并发修改、可信时间异常、重复领取和写入超时结果未知。
- **恢复场景：** 按存档版本冲突策略恢复；按幂等业务键查询领取结果；重启后核对事实来源。
- **验收关注：** 成功、非法请求、重复结算和重启读档均有协议驱动证据。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#单人联网/离线成长`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `SCENARIO-02` 卡牌、棋牌与回合房间

从大厅和队伍匹配进入有界房间，执行回合并支持有限重连和幂等结算。

- **典型流程：** 登录并加入大厅/队伍 → 匹配并分配房间 owner → 准备与开局 → 按回合校验行动/超时规则 → 断线恢复 → 结算并释放房间
- **垂直能力：** `CAP.IDENTITY_ACCESS`、`CAP.SOCIAL_LOBBY`、`CAP.MATCHMAKING`、`CAP.ROOM_LIFECYCLE`、`CAP.TURN_BASED_PLAY`、`CAP.RECONNECT_RECOVERY`
- **配方：** `RECIPE-02`、`RECIPE-03`
- **技术主题：** `01`、`02`、`03`、`04`、`05`、`06`、`07`、`10`、`11`、`12`、`13`、`14`、`20`
- **失败场景：** 重复行动、过期回合、回合计时重复触发、席位恢复超期和结算结果未知。
- **恢复场景：** 恢复持久回合和剩余时限；席位保留期结束后按规则重新加入或终止。
- **验收关注：** 非当前玩家行动被拒；超时托管只有一个执行 owner；同一房间结果只提交一次。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#卡牌/回合对局`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `SCENARIO-03` 休闲派对与小型实时竞技

大厅进入服务端权威房间，采用固定 Tick 或事件驱动推进有限玩家状态。

- **典型流程：** 大厅/邀请 → 创建或加入房间 → 校验玩家输入 → 推进实时状态并同步 → 结束/重连/结算
- **垂直能力：** `CAP.SOCIAL_LOBBY`、`CAP.MATCHMAKING`、`CAP.ROOM_LIFECYCLE`、`CAP.REALTIME_AUTHORITY`、`CAP.RECONNECT_RECOVERY`
- **配方：** `RECIPE-04`
- **技术主题：** `02`、`03`、`04`、`05`、`06`、`07`、`10`、`11`、`12`、`13`、`14`、`15`、`16`、`20`
- **失败场景：** 慢客户端、输入过期、房间过载、掉线后状态差异和关闭时未结束玩家。
- **恢复场景：** 有限快照重同步或终止对局；过载时拒绝新加入并维持当前状态边界。
- **验收关注：** 压力阈值触发可观测拒绝；坏输入不改变 owner 状态；超时和重连由最小客户端覆盖。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#休闲/派对实时`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `SCENARIO-04` MOBA、FPS 与专用实时对局

认证/匹配控制面与专用对局数据面分离，按区域容量分配权威实例。

- **典型流程：** 认证与组队 → 匹配/选择区域 → 预留并启动对局实例 → 连接实时端点并提交输入 → 服务端模拟/校验 → 封存结果并回传
- **垂直能力：** `CAP.IDENTITY_ACCESS`、`CAP.REALM_ROUTING`、`CAP.MATCHMAKING`、`CAP.REALTIME_AUTHORITY`、`CAP.SECURITY_ANTICHEAT`、`CAP.TOURNAMENT_SPECTATOR`
- **配方：** `RECIPE-05`、`RECIPE-06`
- **技术主题：** `01`、`02`、`03`、`04`、`05`、`06`、`07`、`10`、`11`、`12`、`13`、`14`、`15`、`16`、`17`、`18`、`19`、`20`
- **失败场景：** 实例容量不足、区域延迟超预算、输入异常、状态泄漏和结果持久化未知。
- **恢复场景：** 未进入 serving 状态的实例释放预留；对局失败按明确规则取消/重赛或封存。
- **验收关注：** 非法输入被拒；满载分配失败安全；结果重复回传幂等；实际 Tick/时延采样记录。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#MOBA/FPS 等对局`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `SCENARIO-05` 确定性帧同步与格斗回滚

以帧输入、时钟/种子和模拟确定性为核心，编码协议本身不替代同步规则。

- **典型流程：** 匹配并固定玩法版本/随机种子 → 收集带序号输入帧 → 按锁步或回滚规则推进 → 产出快照/回放 → 校验并封存最终结果
- **垂直能力：** `CAP.MATCHMAKING`、`CAP.ROOM_LIFECYCLE`、`CAP.DETERMINISTIC_SYNC`、`CAP.REALTIME_AUTHORITY`、`CAP.BOT_SIMULATION`
- **配方：** `RECIPE-07`
- **技术主题：** `03`、`04`、`05`、`06`、`07`、`10`、`11`、`12`、`13`、`14`、`15`、`16`、`20`
- **失败场景：** 迟到/重复帧、固定时钟漂移、跨端模拟不同步和回滚窗口超限。
- **恢复场景：** 按协议显式补帧/冻结/回滚/终止；由确定性检查点重放已确认输入。
- **验收关注：** 固定输入重跑状态摘要一致；迟到边界和窗口外输入均有断言；结果报告明确模拟器范围。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#确定性帧同步`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `SCENARIO-06` MMO/RPG 常驻世界与副本

大区、角色、世界/场景、社交和副本职责可独立建模并交接状态 owner。

- **典型流程：** 登录并选择区域/角色 → 路由到世界场景 owner → AOI 内交互与持久状态更新 → 进入副本并执行玩法 → 返回世界/迁移场景 → 保存检查点并断线恢复
- **垂直能力：** `CAP.IDENTITY_ACCESS`、`CAP.REALM_ROUTING`、`CAP.PLAYER_PROFILE`、`CAP.SOCIAL_GUILD_CHAT`、`CAP.WORLD_SCENE_AOI`、`CAP.RECONNECT_RECOVERY`、`CAP.PERSISTENCE_DURABILITY`
- **配方：** `RECIPE-10`、`RECIPE-11`
- **技术主题：** `01`、`02`、`03`、`04`、`05`、`06`、`07`、`09`、`10`、`11`、`12`、`13`、`14`、`15`、`16`、`18`、`19`、`20`、`21`
- **失败场景：** AOI 热点、迁移双 owner、场景失联、持久化积压和副本返回结果未知。
- **恢复场景：** 迁移时冻结旧 owner 写；从检查点恢复场景；玩家通过目录查询当前 owner。
- **验收关注：** 跨场景迁移不存在双写；AOI 不广播未授权实体；持久化积压能触发报警与排空门禁。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#MMO/RPG 大区大服`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `SCENARIO-07` SLG、城建与持续赛季世界

请求型操作与长时任务并存，围绕地图分片、离线推进和赛季结算处理持久状态。

- **典型流程：** 登录并选世界/赛季 → 读取基地与联盟状态 → 提交建造/行军命令 → 持久任务按时间推进 → 计算战斗/赛季结果 → 通知并幂等发奖
- **垂直能力：** `CAP.REALM_ROUTING`、`CAP.PLAYER_PROFILE`、`CAP.ECONOMY_INVENTORY`、`CAP.SOCIAL_GUILD_CHAT`、`CAP.LONG_RUNNING_SCHEDULE`、`CAP.PERSISTENCE_DURABILITY`、`CAP.NOTIFICATION_DELIVERY`
- **配方：** `RECIPE-12`
- **技术主题：** `02`、`03`、`04`、`09`、`10`、`11`、`12`、`13`、`14`、`15`、`16`、`17`、`18`、`20`、`21`
- **失败场景：** 跨玩家并发、调度重复执行、时钟变更、联盟/地图跨域操作和赛季切换失败。
- **恢复场景：** 任务以实体版本和幂等键续跑；部分完成批次可查询并按补偿规则结清。
- **验收关注：** 重复行军命令不重复扣费；赛季边界可重放；到期任务重启后准确恢复或报告过期处理。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#SLG/持续世界`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `SCENARIO-08` 社交大厅与多玩法共享资产

公共身份/社交/经济与多个玩法实例组合，每个共享资产写入必须有唯一 owner。

- **典型流程：** 登录并加载好友/公会/队伍 → 选择一种玩法并分配实例 → 玩法产生结果事件 → 资产服务校验与幂等提交 → 返回大厅并刷新跨玩法状态
- **垂直能力：** `CAP.IDENTITY_ACCESS`、`CAP.SOCIAL_LOBBY`、`CAP.SOCIAL_GUILD_CHAT`、`CAP.ECONOMY_INVENTORY`、`CAP.SECURITY_ANTICHEAT`、`CAP.ADMIN_OPERATIONS`
- **配方：** `RECIPE-13`
- **技术主题：** `01`、`02`、`03`、`04`、`05`、`06`、`07`、`09`、`10`、`13`、`14`、`15`、`16`、`17`、`18`、`20`
- **失败场景：** 玩法端重复上报、资产 owner 暂时不可用、权限失效和跨区事件延迟。
- **恢复场景：** 先查询资产命令状态再重试；事件消费者按版本/幂等键去重并暴露待对账记录。
- **验收关注：** 两个玩法并发奖励时资产不超发；未授权玩法不能写共享数据；重放事件不重复变更。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#社交大厅 + 多玩法`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

## 游戏垂直能力清单

### `CAP.ADMIN_OPERATIONS` GM、运营审批、BI 与对账

独立管理面，按权限、审批、dry-run、审计、批量部分失败和断点续跑设计运维能力。

- **关联配方：** `RECIPE-18`、`RECIPE-20`
- **覆盖主题：** `03`、`04`、`05`、`07`、`10`、`11`、`14`、`15`、`16`、`17`、`19`、`20`、`21`
- **正常场景：** 有权限的操作者预览变更、审批后执行并取得审计关联 ID。
- **失败场景：** 越权、审批过期、批处理部分成功、重复执行和审计出口不可用。
- **恢复场景：** 逐项查询任务状态并续跑；高风险操作在审计可用前拒绝或进入明确隔离状态。
- **验收关注：** 未授权写操作被拒；dry-run 不改业务状态；批处理可逐项核对并安全续跑。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#17`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.BOT_SIMULATION` 机器人、批量模拟与可复现玩法验证

提供假时钟、固定随机源、模拟客户端、批量场景驱动和状态不变量检查。

- **关联配方：** `RECIPE-04`、`RECIPE-05`、`RECIPE-07`、`RECIPE-19`
- **覆盖主题：** `05`、`07`、`10`、`11`、`12`、`13`、`14`、`15`、`16`、`19`、`20`
- **正常场景：** 测试驱动提交标准协议消息并记录种子、版本、输入序列和状态摘要。
- **失败场景：** 确定性漂移、模拟器崩溃、虚拟时钟推进竞态和压力预算耗尽。
- **恢复场景：** 按场景检查点继续或稳定复现；失败证据绑定可重放输入。
- **验收关注：** 同种子重跑摘要一致；非法输入和不变量违例可定位到步骤；负载报告说明边界。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-19`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.CONTENT_CONFIGURATION` 游戏配置、内容包与版本生效

管理配置来源、类型转换、交叉引用、整包校验、原子发布、局/实例固定版本和回滚。

- **关联配方：** `RECIPE-01`、`RECIPE-03`、`RECIPE-10`、`RECIPE-12`、`RECIPE-14`
- **覆盖主题：** `08`、`09`、`10`、`13`、`18`、`19`、`20`、`21`
- **正常场景：** 服务加载已校验配置版本，新任务或新局引用不可变版本。
- **失败场景：** 字段类型错误、跨表引用缺失、部分发布、节点加载失败和旧版本仍被引用。
- **恢复场景：** 原子切换到上一有效版本；保留在途对象引用的版本直到释放。
- **验收关注：** 坏包不部分生效；新旧局引用版本可查询；回滚后配置摘要可核对。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#09`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.DETERMINISTIC_SYNC` 帧同步、锁步、回滚与回放

显式描述帧时钟、输入序列、迟到策略、固定种子、模拟确定性、回滚窗口和回放证据。

- **关联配方：** `RECIPE-07`
- **覆盖主题：** `05`、`06`、`07`、`10`、`11`、`12`、`13`、`20`
- **正常场景：** 各参与方按帧提交输入，服务端按选定语义聚合、转发或权威裁决。
- **失败场景：** 迟到帧、缺失输入、时钟偏差、重复帧、跨端模拟漂移。
- **恢复场景：** 依据明确窗口补帧/回滚或生成裁决结果；从确定性检查点恢复回放。
- **验收关注：** 固定种子和输入在受支持环境产生一致结果；越窗数据有确定且可观测处理。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-07`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.ECONOMY_INVENTORY` 货币、背包、交易与奖励

把资产 owner、账本流水、扣发幂等、限额、交易状态和可审计补偿建立为业务能力。

- **关联配方：** `RECIPE-01`、`RECIPE-03`、`RECIPE-10`、`RECIPE-12`、`RECIPE-13`
- **覆盖主题：** `03`、`04`、`07`、`10`、`11`、`13`、`14`、`15`、`17`、`20`
- **正常场景：** 合法命令在玩家资产 owner 内完成校验并记录唯一业务流水。
- **失败场景：** 重复领奖、余额不足、并发消费、外部支付回调乱序和结果未知。
- **恢复场景：** 按业务流水查询对账；补偿具备唯一 owner、幂等键、期限和审批来源。
- **验收关注：** 重复请求只产生一笔资产变化；总量守恒不变量通过；未确认外部结果不会盲目重发。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#13`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.EXTERNAL_ENGINE` 外部 headless 引擎协作

为外部引擎进程、RPC/消息桥、协议版本、二进制/许可来源和故障隔离建立明确契约。

- **关联配方：** `RECIPE-22`
- **覆盖主题：** `03`、`04`、`05`、`07`、`10`、`12`、`14`、`15`、`16`、`17`、`19`、`20`、`21`
- **正常场景：** Java 控制面通过版本化桥接契约将对局命令交给外部引擎并确认结果。
- **失败场景：** 引擎崩溃、桥接超时、协议版本不匹配、结果未知和许可/二进制缺失。
- **恢复场景：** 查询引擎任务状态或按安全边界终止并重建；不由控制面伪造模拟结果。
- **验收关注：** 外部组件版本和许可可核验；桥接成功/失败/超时可驱动；缺少引擎时报告阻塞。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-22`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.IDENTITY_ACCESS` 账号、认证与会话接入

把渠道身份、账号映射、认证步骤、会话撤销、接入票据和准入决策连成可审计流程。

- **关联配方：** `RECIPE-01`、`RECIPE-03`、`RECIPE-15`、`RECIPE-16`
- **覆盖主题：** `01`、`04`、`06`、`07`、`10`、`13`、`14`、`17`
- **正常场景：** 新用户完成 guest/渠道/OIDC 身份映射并取得有期限会话。
- **失败场景：** 渠道超时、重复回调、票据重放、会话撤销与多端并发登录。
- **恢复场景：** 认证结果未知时按幂等键查询；重连重新校验代际、撤销状态和 owner。
- **验收关注：** 无效或过期票据被拒绝；重复回调不创建重复账号；撤销后旧会话不能恢复。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#01`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.LEADERBOARD_RANKING` 排行榜、赛季排名与结算

定义计分事实来源、排序/并列规则、窗口刷新、快照版本及领奖幂等。

- **关联配方：** `RECIPE-10`、`RECIPE-12`、`RECIPE-18`、`RECIPE-20`
- **覆盖主题：** `03`、`04`、`09`、`10`、`11`、`13`、`14`、`15`、`16`、`20`
- **正常场景：** 符合资格的业务事件更新指定榜单，并按固定规则查询排名快照。
- **失败场景：** 重复积分事件、并行窗口关闭、刷新落后和领奖结果未知。
- **恢复场景：** 从事实事件重建或对账快照；赛季切换带版本，奖励按榜单用户幂等发放。
- **验收关注：** 并列规则确定；窗口边界可重放；重复领奖不产生第二次资产变化。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#13`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.LONG_RUNNING_SCHEDULE` 长时任务、离线推进与赛季结算

对长时 deadline、可信时间、重复执行、租约、补偿、暂停恢复和时区/日历规则建模。

- **关联配方：** `RECIPE-02`、`RECIPE-12`、`RECIPE-14`、`RECIPE-20`、`RECIPE-21`
- **覆盖主题：** `02`、`03`、`04`、`09`、`10`、`11`、`12`、`13`、`14`、`15`、`16`、`18`、`20`
- **正常场景：** 持久任务按业务时间到期，由唯一执行 owner 推进实体状态。
- **失败场景：** 重复触发、worker 崩溃、时钟跳变、租约过期和长时间积压。
- **恢复场景：** 按唯一任务键和期限续跑；过期策略明确跳过、补算、取消或人工处理。
- **验收关注：** 重复执行不重复发奖；时间边界测试覆盖时区/夏令时约束；恢复后积压可核对。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#11`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.MATCHMAKING` 匹配队列与对局分配

接收匹配请求、队列分组、取消与超时、建立对局以及将结果关联回队伍。

- **关联配方：** `RECIPE-03`、`RECIPE-04`、`RECIPE-05`、`RECIPE-06`、`RECIPE-18`
- **覆盖主题：** `02`、`03`、`04`、`06`、`07`、`10`、`11`、`12`、`13`、`16`、`20`
- **正常场景：** 满足规则的队伍进入队列并被分配到带容量与区域约束的实例。
- **失败场景：** 取消与匹配同时发生、分配失败、队列积压及实例启动超时。
- **恢复场景：** 匹配任务具有幂等 ID；实例未 ready 时释放预留并重试到期任务。
- **验收关注：** 不会产生双重匹配；取消后不会收到有效新对局票据；满载实例拒绝分配。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#13`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.MULTI_REGION` 多区域接入、数据驻留与故障切换

逐类数据声明主区域、复制语义、跨区路由、驻留约束、故障切换门槛和恢复目标。

- **关联配方：** `RECIPE-10`、`RECIPE-11`、`RECIPE-12`、`RECIPE-15`
- **覆盖主题：** `02`、`03`、`04`、`05`、`06`、`07`、`10`、`11`、`12`、`14`、`15`、`16`、`17`、`18`、`19`、`21`
- **正常场景：** 用户被路由到允许的数据主区域，跨区调用遵守声明的一致性与驻留政策。
- **失败场景：** 区域网络分区、复制延迟、控制面失联、区域容量不足和合规边界冲突。
- **恢复场景：** 依据每域故障策略提升备用区域或保持只读；恢复后对账并重新接管 owner。
- **验收关注：** 演练验证切换/回切与数据差异；不会对不同主区域作未声明的强一致承诺。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-15`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.NOTIFICATION_DELIVERY` 站内信、邮件与外部推送

把通知目标、模板版本、投递渠道、退避期限、退订、去重和最终状态查询拆开处理。

- **关联配方：** `RECIPE-10`、`RECIPE-12`、`RECIPE-15`、`RECIPE-17`、`RECIPE-20`
- **覆盖主题：** `04`、`06`、`09`、`10`、`11`、`14`、`15`、`16`、`17`、`20`
- **正常场景：** 业务事件创建通知记录并发送到允许的一个或多个渠道。
- **失败场景：** 供应商超时、限流、重复回调、无效地址和退订竞争。
- **恢复场景：** 按投递状态和期限退避重试；最终状态可查询，超期进入可审计终态。
- **验收关注：** 同一事件不重复创建奖励/通知副作用；退订立即阻止后续可控投递。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#17`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.OBSERVABILITY` 运行日志、指标、追踪与健康诊断

以请求/对局/任务关联追踪失败边界，配置指标、健康探针、告警、保留和敏感字段控制。

- **关联配方：** `RECIPE-01`、`RECIPE-05`、`RECIPE-10`、`RECIPE-15`、`RECIPE-19`、`RECIPE-20`
- **覆盖主题：** `03`、`04`、`12`、`14`、`15`、`16`、`18`、`19`、`20`、`21`
- **正常场景：** 请求、任务和业务操作能关联到结构化运行证据与服务健康信息。
- **失败场景：** 采集后端不可用、标签基数爆炸、敏感值误入日志和告警风暴。
- **恢复场景：** 按有界缓冲与丢弃策略恢复采集；本地健康与业务流量健康分层判断。
- **验收关注：** 关键失败可由关联 ID 定位；日志不含凭据；指标预算与保留策略经过检查。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#15`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.P2P_HOSTING` 玩家主机、P2P 信令与主机迁移

把服务端信令/票据、NAT 穿透或中继、房间目录、主机可信度与迁移单独表达。

- **关联配方：** `RECIPE-08`、`RECIPE-09`
- **覆盖主题：** `01`、`02`、`03`、`04`、`05`、`06`、`07`、`10`、`13`、`14`、`16`、`17`、`20`、`21`
- **正常场景：** 服务端认证参与方并签发限时连接票据，按选择建立直连或中继路径。
- **失败场景：** 主机离线、NAT 穿透失败、恶意主机、票据泄露和中继容量耗尽。
- **恢复场景：** 按设计迁移 host 或终止房间；服务端结果校验与玩家模拟可信度明确分离。
- **验收关注：** 过期票据不能加入；中继失败可切换或明确失败；非权威主机结果不进入官方资产。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-08`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.PERSISTENCE_DURABILITY` 数据域、存档耐久与故障恢复

逐数据域定义唯一事实来源、事务/日志边界、写策略、幂等、备份与恢复目标。

- **关联配方：** `RECIPE-01`、`RECIPE-10`、`RECIPE-12`、`RECIPE-14`、`RECIPE-15`
- **覆盖主题：** `02`、`03`、`04`、`09`、`10`、`11`、`12`、`14`、`15`、`16`、`18`、`20`、`21`
- **正常场景：** 关键状态经过所声明耐久边界提交后才返回已确认结果。
- **失败场景：** 事务冲突、写入超时且结果未知、存储不可用、刷盘积压与损坏。
- **恢复场景：** 通过幂等查询、日志重放、校验备份或明确隔离损坏域恢复。
- **验收关注：** 关键资产重启后满足耐久要求；恢复演练记录数据校验、RPO/RTO 和未恢复项。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#10`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.PLAYER_PROFILE` 玩家档案、角色与跨设备存档

定义玩家和角色身份、档案字段、主数据归属、并发修改与跨设备读取边界。

- **关联配方：** `RECIPE-01`、`RECIPE-10`、`RECIPE-13`
- **覆盖主题：** `01`、`02`、`03`、`10`、`13`、`18`、`20`
- **正常场景：** 登录后读取档案、创建角色并在不同设备继续游戏。
- **失败场景：** 旧版本写入、并发设备修改、存档损坏、读写超时及结果未知。
- **恢复场景：** 按版本比较或冲突策略恢复；从已验证备份恢复并保留审计记录。
- **验收关注：** 并发写按约定拒绝或合并；重启后读取已确认版本；恢复前后校验不变量。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-01`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.REALM_ROUTING` 大区、区服、频道与实例路由

表示用户选区、区域和频道目录、对局/场景分配、owner 定向路由及迁服合服。

- **关联配方：** `RECIPE-05`、`RECIPE-06`、`RECIPE-10`、`RECIPE-11`、`RECIPE-12`、`RECIPE-15`
- **覆盖主题：** `02`、`03`、`04`、`06`、`10`、`12`、`18`、`19`、`21`
- **正常场景：** 按数据主区域与当前容量将玩家路由到明确区服、场景或对局 owner。
- **失败场景：** 目录过期、目标满载、owner 失联、分配竞争和迁移中重复请求。
- **恢复场景：** 刷新目录、重新分配未提交任务；迁移使用租约/代际拒绝旧 owner 写入。
- **验收关注：** 同一实体不会同时被两个 owner 接受写入；迁移中断后可查询并继续或回滚。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#02`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.REALTIME_AUTHORITY` 实时权威模拟与输入校验

接收玩家输入、验证时序与权限、推进服务端状态并输出快照或增量。

- **关联配方：** `RECIPE-04`、`RECIPE-05`、`RECIPE-06`
- **覆盖主题：** `03`、`05`、`06`、`07`、`11`、`12`、`13`、`14`、`16`、`20`
- **正常场景：** 实例 owner 在约定 tick 或事件边界应用合法输入并广播可见状态。
- **失败场景：** 迟到/越权输入、慢客户端、队列过载、tick 超时和网络丢失。
- **恢复场景：** 按业务选择快照重同步、有限补发或终止当前对局；恢复窗口有明确上限。
- **验收关注：** 无效输入不改变权威状态；压力上限触发可观测过载策略；测量证据记录实际 tick。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-05`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.RECONNECT_RECOVERY` 断线重连、席位恢复与状态快照

将身份、会话代际、owner、恢复票据、序列位置、快照和恢复期限绑定。

- **关联配方：** `RECIPE-03`、`RECIPE-04`、`RECIPE-05`、`RECIPE-10`、`RECIPE-17`
- **覆盖主题：** `01`、`02`、`03`、`04`、`06`、`07`、`10`、`12`、`13`、`14`、`20`
- **正常场景：** 客户端在有效窗口内带票据恢复正确会话和状态版本。
- **失败场景：** 过期/重复票据、旧连接回写、owner 已迁移、恢复期间状态继续推进。
- **恢复场景：** 校验代际与序列后恢复；超窗时按业务规则重新加入或明确终止。
- **验收关注：** 旧连接写被拒；票据重复使用不创建双会话；快照与增量拼接后状态版本连续。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#06`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.ROOM_LIFECYCLE` 房间、回合与结算生命周期

从创建、加入、准备、开始、运行、结束、结算到释放完整追踪房间状态和所有权。

- **关联配方：** `RECIPE-02`、`RECIPE-03`、`RECIPE-04`、`RECIPE-05`、`RECIPE-06`、`RECIPE-07`
- **覆盖主题：** `03`、`04`、`05`、`06`、`07`、`10`、`11`、`12`、`13`、`14`、`20`
- **正常场景：** 房间按合法状态迁移，所有命令在单一 owner 上串行处理。
- **失败场景：** 重复命令、超时行动、owner 崩溃、结算持久化未知及关闭时仍有玩家。
- **恢复场景：** 从快照/事件重建或明确终止；结算按 matchId 查询和幂等对账。
- **验收关注：** 非法状态迁移被拒绝；同一房间只结算一次；重启后能恢复或明确报告不可恢复。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-03`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.SECURITY_ANTICHEAT` 授权、限流、风控与反作弊边界

逐链路声明认证、授权、速率限制、敏感操作审计、数据最小暴露和外部风控集成。

- **关联配方：** `RECIPE-05`、`RECIPE-06`、`RECIPE-07`、`RECIPE-08`、`RECIPE-18`、`RECIPE-20`
- **覆盖主题：** `01`、`04`、`05`、`06`、`07`、`10`、`13`、`14`、`15`、`16`、`17`、`20`、`21`
- **正常场景：** 每个命令在绑定身份、角色、作用域与业务状态下做授权判断。
- **失败场景：** 伪造输入、重放、滥用速率、依赖不可用和信息侧信道。
- **恢复场景：** 按声明的 fail-open/fail-closed 策略隔离外部风控；审计事件可补查。
- **验收关注：** 跨用户访问被拒；限流边界有正反例；敏感输出最小化并通过日志扫描。
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md#13`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.SERVERLESS_ADAPTATION` 低流量按需唤醒与托管服务适配

表达冷启动、执行时限、无状态入口、托管身份/数据、消息 worker 和常驻实时实例边界。

- **关联配方：** `RECIPE-01`、`RECIPE-16`、`RECIPE-21`
- **覆盖主题：** `01`、`03`、`04`、`05`、`06`、`09`、`10`、`11`、`12`、`14`、`16`、`17`、`18`、`19`、`20`、`21`
- **正常场景：** 短请求在平台时限内完成，需长任务通过持久队列转交 worker。
- **失败场景：** 冷启动超预算、函数重试造成重复副作用、连接被平台中断和定时不可靠。
- **恢复场景：** 幂等任务从持久状态续跑；长连接/实时房间交由明确的常驻 provider。
- **验收关注：** 请求超时后状态可查询；平台重试不重复扣发；实时能力缺少常驻绑定时显示缺口。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-21`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.SOCIAL_GUILD_CHAT` 好友、公会、社交关系与聊天

支持社交关系、成员权限、持久公会状态、在线路由、聊天分发与审计/保留策略。

- **关联配方：** `RECIPE-10`、`RECIPE-12`、`RECIPE-13`、`RECIPE-14`
- **覆盖主题：** `02`、`03`、`04`、`05`、`06`、`07`、`10`、`11`、`13`、`14`、`15`、`16`、`17`
- **正常场景：** 玩家创建关系或发送消息，按关系权限和目标在线状态完成投递。
- **失败场景：** 重复邀请、成员并发修改、离线目标、敏感内容和跨区路由失败。
- **恢复场景：** 持久关系在重启后恢复；消息投递记录可查询并按保留策略清理。
- **验收关注：** 非成员不能执行受限操作；重复邀请幂等；被拒消息不会泄露到其他收件人。
- **来源：** `docs/prototype/options/scenarios.zh-CN.md#社交大厅`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.SOCIAL_LOBBY` 大厅、队伍与准备状态

管理邀请、组队、成员权限、准备状态、队伍转移和大厅到玩法实例的交接。

- **关联配方：** `RECIPE-03`、`RECIPE-04`、`RECIPE-08`、`RECIPE-13`
- **覆盖主题：** `01`、`03`、`04`、`06`、`07`、`10`、`12`、`13`、`20`
- **正常场景：** 玩家创建队伍、邀请成员、全员准备并进入玩法实例。
- **失败场景：** 邀请重复、成员掉线、队长离开、队伍满员和进入实例结果未知。
- **恢复场景：** 恢复成员席位和队伍代际；交接通过可查询票据确认目标实例。
- **验收关注：** 并发入队不会超过人数限制；过期邀请不可用；交接重放只创建一个玩法会话。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-03`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.TOURNAMENT_SPECTATOR` 赛事编排、裁判、观战与回放分发

关联赛程、参赛资格、专用对局、裁判仲裁、结果封存、延迟观战和回放权限。

- **关联配方：** `RECIPE-05`、`RECIPE-06`、`RECIPE-07`、`RECIPE-18`
- **覆盖主题：** `02`、`03`、`04`、`05`、`06`、`07`、`10`、`11`、`13`、`14`、`15`、`16`、`17`、`20`
- **正常场景：** 赛事阶段按规则启动对局并向有权限观众延迟分发公开状态。
- **失败场景：** 选手掉线、裁判并发判定、重赛/取消、回放缺块和隐藏信息泄漏。
- **恢复场景：** 结果进入封存待查状态；重赛决策带审批记录；回放可校验并继续分发。
- **验收关注：** 未授权观众不能读取实时隐藏信息；赛事结果可审计；重赛不会重复结算。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-18`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.TURN_BASED_PLAY` 异步回合、棋类与卡牌规则

对回合顺序、合法操作、玩家时限、超时托管、重放保护和长期待决状态进行建模。

- **关联配方：** `RECIPE-02`、`RECIPE-03`、`RECIPE-07`
- **覆盖主题：** `03`、`06`、`07`、`10`、`11`、`12`、`13`、`20`
- **正常场景：** 当前行动者提交合法操作，状态版本推进并通知其他成员。
- **失败场景：** 过期轮次提交、并发操作、期限任务重复触发和长时间离线。
- **恢复场景：** 从持久回合状态恢复 deadline；超时策略由业务规则单一 owner 执行。
- **验收关注：** 非当前行动者不能改变状态；重复动作不重复扣费或结算；超时行为可重放验证。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-02`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.UGC_SANDBOX` UGC、脚本隔离与内容审核

管理用户内容版本、脚本执行隔离、CPU/内存/IO 配额、审核状态、权限和回滚。

- **关联配方：** `RECIPE-14`
- **覆盖主题：** `03`、`07`、`08`、`09`、`10`、`11`、`12`、`13`、`14`、`15`、`16`、`17`、`19`、`20`、`21`
- **正常场景：** 已审核内容在限定运行时与资源预算内执行，并保留内容版本。
- **失败场景：** 脚本超额、沙箱逃逸尝试、恶意内容、依赖版本撤回和内容加载失败。
- **恢复场景：** 终止超额任务并隔离内容版本；回退到上一审核版本并保留取证摘要。
- **验收关注：** 沙箱资源上限可验证；审核外内容不可公开；脚本失败不破坏宿主进程状态。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-14`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

### `CAP.WORLD_SCENE_AOI` 常驻世界、场景分片与 AOI

描述世界分区、实体 owner、兴趣范围订阅、边界迁移、热点和持久化检查点。

- **关联配方：** `RECIPE-10`、`RECIPE-11`、`RECIPE-12`、`RECIPE-14`
- **覆盖主题：** `02`、`03`、`04`、`05`、`06`、`07`、`10`、`11`、`12`、`13`、`16`、`18`、`19`、`21`
- **正常场景：** 实体在明确分片内更新，并只向当前 AOI 订阅者发送允许的信息。
- **失败场景：** 热点过载、边界交接并发、实体双 owner、订阅积压和分片失联。
- **恢复场景：** 交接按代际冻结旧写、载入新 owner 后恢复订阅；从检查点重建。
- **验收关注：** 迁移窗口无双写；不可见实体数据不会广播；积压恢复符合声明上限。
- **来源：** `docs/prototype/options/solution-recipes.zh-CN.md#RECIPE-11`
- **四维状态：** 设计=`pending`；工具=`browsable`；实现=`absent`；生成验收=`generatable`

## 01–22 垂直能力域与选项族

### 01 登录流程

**垂直能力：** 身份提供者、认证步骤、账号映射、会话、接入网关、票据与准入控制。

**能力选项族：** 13 个；此主题来自完整设计目录，未实现项继续保留。

#### `AUTH.SOURCE` · `M/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 本地模拟（无账号）；LAN（无账号）；demo；guest；账号密码；邮箱 OTP；手机 OTP；Passkey/WebAuthn；设备密钥证明；渠道 SDK；OIDC；OAuth 票据兑换；平台游戏票据；SAML；企业 SSO；服务账号/mTLS
- **目录原文：** 本地模拟（无账号）、LAN（无账号）、demo、guest、账号密码、邮箱 OTP、手机 OTP、Passkey/WebAuthn、设备密钥证明、渠道 SDK、OIDC、OAuth 票据兑换、平台游戏票据、SAML、企业 SSO、服务账号/mTLS
- **适用场景/限制：** 可同时启用多个身份提供者；每个提供者内部只选一种验证机制。设备 ID 不是凭据；无账号不等于允许伪造联网资产身份
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.ACCOUNT` · `S/P`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单身份账户；多身份账户
- **目录原文：** 单身份账户、多身份账户
- **适用场景/限制：** 单选账户结构：单身份账户只绑定一个登录身份，换渠道需要迁移或新建；多身份账户允许一个账号绑定多个登录身份，需定义主身份、绑定验证、解绑和冲突规则。账号运营能力在 GM 后台的“GM 账号运营能力”中多选
- **配置字段族：** `auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.STEP` · `G/P`

- **候选语义：** 流程节点（`workflow`）
- **候选选项：** 凭据验证；账号映射；风险挑战；区服列表；选服；选角；接入票据；连接绑定
- **目录原文：** 凭据验证、账号映射、风险挑战、区服列表、选服、选角、接入票据、连接绑定
- **适用场景/限制：** 默认顺序为凭据验证→账号映射→风险挑战→区服列表→选服/选角→接入票据→连接绑定；允许跳过不需要的步骤。`global/admin` 可能需要区域/租户选择；步骤必须有可观察失败状态
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.SERVER` · `R(S)/DU`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 同进程；独立 Login；公共 Identity；渠道适配层；外部 IdP + 本地映射；无服务器验证函数
- **目录原文：** 同进程、独立 Login、公共 Identity、渠道适配层、外部 IdP + 本地映射、无服务器验证函数
- **适用场景/限制：** 无状态认证可水平扩展；本地会话需共享状态或粘性
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.SESSION` · `R(S)/DA`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 内存 opaque；Redis opaque；关系库 opaque；短期签名 Token；访问+刷新双 Token；混合 session index
- **目录原文：** 内存 opaque、Redis opaque、关系库 opaque、短期签名 Token、访问+刷新双 Token、混合 session index
- **适用场景/限制：** 选择撤销、轮换、密钥版本、跨实例校验；签名 Token 不自动支持立即撤销
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.GATEWAY` · `S/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 直连逻辑；L4；L7 HTTP；游戏长连接网关；控制面/数据面双网关；边缘接入
- **目录原文：** 直连逻辑、L4、L7 HTTP、游戏长连接网关、控制面/数据面双网关、边缘接入
- **适用场景/限制：** 每个接入端点只选一种网关形态；网关可只转发，也可拥有连接状态，必须定义可信代理与源地址
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.BALANCE` · `S/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 轮询；加权；最少连接；最少负载；账号哈希
- **目录原文：** 轮询、加权、最少连接、最少负载、账号哈希
- **适用场景/限制：** 每个登录链路选一种主要分配算法；按区域、最低延迟、owner 和租户范围在“登录路由范围”中多选。有状态 session/玩家必须配粘性、共享状态或 owner 路由
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.BALANCE.SCOPE` · `M/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 按区域；最低延迟；owner 定向；租户隔离
- **目录原文：** 按区域、最低延迟、owner 定向、租户隔离
- **适用场景/限制：** 选中的范围共同约束登录路由；owner 定向用于有状态 session，租户隔离用于多租户或社区部署
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.REPEAT` · `S/RL`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 拒绝后来者；踢旧连接；多端共存
- **目录原文：** 拒绝后来者、踢旧连接、多端共存
- **适用场景/限制：** 每个账号选一种重复登录策略；设备/渠道限额在“多端与限额”中多选；管理端强制下线属于“登录拦截与名单”。使用 session generation，防止旧连接关闭回调解绑新会话
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.REPEAT.LIMIT` · `M/RL`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 按设备限额；按渠道限额
- **目录原文：** 按设备限额、按渠道限额
- **适用场景/限制：** 多端共存时限制同时在线数量；设备标识可被重置，不能单独作为封禁依据
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.TICKET` · `R(S)/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 一次性接入票据；短期连接票据；设备证明；恢复票据；服务间票据
- **目录原文：** 一次性接入票据、短期连接票据、设备证明、恢复票据、服务间票据
- **适用场景/限制：** 需原子消费、audience、nonce、过期和重放检测
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.ADMISSION` · `M/EP`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** IP 限流；账号限流；设备限流；登录队列；验证码
- **目录原文：** IP 限流、账号限流、设备限流、登录队列、验证码
- **适用场景/限制：** 认证前只能使用可信输入；这些是速率、排队和人机校验，封禁与名单在“登录拦截与名单”中单独选择。限流存储失败时放行/拒绝必须明确
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `AUTH.ADMISSION.CONTROL` · `M/EP`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 封禁；维护准入；区域黑白名单；风险评分；管理端强制下线
- **目录原文：** 封禁、维护准入、区域黑白名单、风险评分、管理端强制下线
- **适用场景/限制：** 每项控制需要定义作用范围、触发证据、到期时间和审计；封禁账号与强制下线连接分别处理
- **配置字段族：** `auth.providers[].kind`、`auth.providers[].issuer`、`auth.providers[].clientId`、`auth.providers[].credentialRef`、`auth.providers[].redirectUris[]`、`auth.providers[].validation`、`auth.providers[].timeout`、`auth.password.hashProfile`、`auth.otp.window`、`auth.accounts.identityKey`、`auth.accounts.linkPolicyRef`、`auth.sessions[].credentialKind`、`auth.sessions[].storeRef`、`auth.sessions[].ttl`、`auth.sessions[].refresh`、`auth.sessions[].keyRef`、`auth.sessions[].duplicatePolicyRef`、`auth.tickets[].targetRefs[]`、`auth.admission.rules[]`
- **策略引用：** `AUTH-P01`、`AUTH-P02`、`AUTH-P03`、`AUTH-P04`、`AUTH-P05`、`AUTH-P06`、`AUTH-P07`、`AUTH-P08`、`AUTH-P09`、`AUTH-P10`、`POL-01-01`、`POL-01-02`、`POL-01-03`、`POL-01-04`、`POL-01-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

### 02 区服类型

**垂直能力：** 大区、逻辑服、频道、世界分片、对局实例、路由、目录、生命周期和迁服合服。

**能力选项族：** 14 个；此主题来自完整设计目录，未实现项继续保留。

#### `REALM.MODEL` · `R(S)/RL`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单逻辑世界；大区+独立逻辑服；大区大服+频道；区域接入+全球账号；按局分配；副本；混合常驻+副本；租户/社区独立世界
- **目录原文：** 单逻辑世界、大区+独立逻辑服、大区大服+频道、区域接入+全球账号、按局分配、副本、混合常驻+副本、租户/社区独立世界
- **适用场景/限制：** 所有；`mmo/slg` 常驻，`realtime/room` 按局，`global` 区域接入
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.REGION` · `R(S)/RL`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单区域；主写+只读区域；按地理区域
- **目录原文：** 单区域、主写+只读区域、按地理区域
- **适用场景/限制：** `global/mobile/console`；每个区服选一种区域拓扑，延迟、合规和租户隔离要求在“区域隔离要求”中多选。复制延迟和主写归属必须显式
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.REGION.ISOLATION` · `R(M)/RL`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 按延迟；合规隔离；租户隔离
- **目录原文：** 按延迟、合规隔离、租户隔离
- **适用场景/限制：** 这些是区域选择约束，可以和区域拓扑同时存在；合规隔离需要明确数据驻留和跨境限制
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.CHANNEL` · `R(S)/RL`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 无频道；固定频道；动态频道
- **目录原文：** 无频道、固定频道、动态频道
- **适用场景/限制：** `mmo/realtime/slg`；每个区服选一种频道模式，地图/场景分片和实例池在“分片方式”中多选。频道不等于逻辑服
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.CHANNEL.PARTITION` · `R(M)/RL`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 地图分片；场景分片；兴趣区域；实例池
- **目录原文：** 地图分片、场景分片、兴趣区域、实例池
- **适用场景/限制：** 分片方式可以组合；需要定义边界、跨分片可见性和迁移时的状态交接
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.MATCH` · `R(S)/RO`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 无匹配；队列匹配；房间匹配
- **目录原文：** 无匹配、队列匹配、房间匹配
- **适用场景/限制：** `room/realtime/frame`；每个区服选一种匹配模式，专用实例、临时副本和赛事实例在“对局实例分配”中多选
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.MATCH.INSTANCE` · `R(M)/RO`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 专用对局实例；临时副本；赛事实例
- **目录原文：** 专用对局实例、临时副本、赛事实例
- **适用场景/限制：** 实例类型可以组合；需要定义容量上限、回收、观战和结果保存边界
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.CATALOG` · `R(S)/RO`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 本地清单；数据库；注册中心；编排服务；配置中心；边缘缓存
- **目录原文：** 本地清单、数据库、注册中心、编排服务、配置中心、边缘缓存
- **适用场景/限制：** 目录可见性与实例健康分离
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.STATE` · `S/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 字段租户；schema；独立库；分库分表
- **目录原文：** 字段租户、schema、独立库、分库分表
- **适用场景/限制：** `recovery/global/slg`；每个数据域选一种隔离边界，世界分片、复制和快照在“区服数据复制”中多选。合服不能只改路由
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.STATE.REPLICATION` · `R(M)/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 世界分片；复制；快照
- **目录原文：** 世界分片、复制、快照
- **适用场景/限制：** 复制和快照可以组合；需要定义主写区域、复制延迟、快照版本和恢复顺序
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.ROUTE` · `G/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 静态；目录查询；按区域；最低延迟；队伍亲和；owner；容量；哈希；活动规则
- **目录原文：** 静态、目录查询、按区域、最低延迟、队伍亲和、owner、容量、哈希、活动规则
- **适用场景/限制：** 选服、组队和重连可用不同规则
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.LIFECYCLE` · `G/RL`

- **候选语义：** 流程节点（`workflow`）
- **候选选项：** 准备；开放；满载排队；维护；排空；关闭；迁移中；只读
- **目录原文：** 准备、开放、满载排队、维护、排空、关闭、迁移中、只读
- **适用场景/限制：** 所有；状态转移需审计和通知
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.MERGE` · `M/RL`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 不合服；映射合服；数据合并；角色迁移
- **目录原文：** 不合服、映射合服、数据合并、角色迁移
- **适用场景/限制：** `mmo/slg/social`；合服和角色迁移需要 ID/排行/社交/交易冲突计划。跨服活动在“跨服活动”中单独选择
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `REALM.CROSS` · `M/RL`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 跨服活动；临时跨服
- **目录原文：** 跨服活动、临时跨服
- **适用场景/限制：** 跨服活动需要定义目标区服、角色数据复制范围、结算归属和失败回滚；临时跨服不改变角色永久归属
- **配置字段族：** `realms[].model`、`realms[].regionRef`、`realms[].logicalId`、`realms[].catalogRef`、`realms[].capacity`、`realms[].selectionPolicyRef`、`realms[].isolation`、`realms[].calendarZone`、`realms[].partition`、`realms[].mergePlanRef`
- **策略引用：** `POL-02-01`、`POL-02-02`、`POL-02-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

### 03 服务器职责

**垂直能力：** 逻辑职责、拓扑组合、状态 owner、协调、扩缩容、部署边界。

**能力选项族：** 7 个；此主题来自完整设计目录，未实现项继续保留。

#### `ROLE.CORE` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 单逻辑；网关；认证；区服目录；中心协调；大厅；玩家；匹配；房间；场景；世界；副本；社交；公会；经济；排行；调度；GM；BI；回放；聊天；推送
- **目录原文：** 单逻辑、网关、认证、区服目录、中心协调、大厅、玩家、匹配、房间、场景、世界、副本、社交、公会、经济、排行、调度、GM、BI、回放、聊天、推送
- **适用场景/限制：** 可同时选择多个逻辑职责；每个职责仍需定义状态 owner、入口、生命周期、容量和数据域
- **配置字段族：** `roles[].kind`、`roles[].authorityMode`、`roles[].stateDomainRefs[]`、`roles[].ownership`、`roles[].placement`、`roles[].routingPolicyRef`、`roles[].replication`、`deployments[].roleRefs[]`、`deployments[].replicas`、`deployments[].runtimeBudget`
- **策略引用：** `POL-03-01`、`POL-03-02`、`POL-03-03`、`POL-03-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `ROLE.TOPOLOGY` · `S/P`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单进程合并；网关+逻辑；中心+实例；按业务拆分；Actor 分区；无状态 API；状态实例水平扩展；混合
- **目录原文：** 单进程合并、网关+逻辑、中心+实例、按业务拆分、Actor 分区、无状态 API、状态实例水平扩展、混合
- **适用场景/限制：** 项目选一种主要职责拓扑；合并矩阵、边界、路由和扩缩容仍需分别确认
- **配置字段族：** `roles[].kind`、`roles[].authorityMode`、`roles[].stateDomainRefs[]`、`roles[].ownership`、`roles[].placement`、`roles[].routingPolicyRef`、`roles[].replication`、`deployments[].roleRefs[]`、`deployments[].replicas`、`deployments[].runtimeBudget`
- **策略引用：** `POL-03-01`、`POL-03-02`、`POL-03-03`、`POL-03-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `ROLE.OWNER` · `S/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单 owner；租约 owner；分片 owner；房间 owner；玩家 owner；共享不可变快照；无状态
- **目录原文：** 单 owner、租约 owner、分片 owner、房间 owner、玩家 owner、共享不可变快照、无状态
- **适用场景/限制：** owner key、epoch/fencing、迁移、激活/卸载
- **配置字段族：** `roles[].kind`、`roles[].authorityMode`、`roles[].stateDomainRefs[]`、`roles[].ownership`、`roles[].placement`、`roles[].routingPolicyRef`、`roles[].replication`、`deployments[].roleRefs[]`、`deployments[].replicas`、`deployments[].runtimeBudget`
- **策略引用：** `POL-03-01`、`POL-03-02`、`POL-03-03`、`POL-03-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `ROLE.SCALE` · `S/RO`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 静态实例；手动扩容；自动扩容
- **目录原文：** 静态实例、手动扩容、自动扩容
- **适用场景/限制：** 每个逻辑职责选一种扩缩容策略；按区服、房间、热点和队伍亲和扩容在“扩缩容维度”中多选。容量、权重、排空、再均衡仍需定义
- **配置字段族：** `roles[].kind`、`roles[].authorityMode`、`roles[].stateDomainRefs[]`、`roles[].ownership`、`roles[].placement`、`roles[].routingPolicyRef`、`roles[].replication`、`deployments[].roleRefs[]`、`deployments[].replicas`、`deployments[].runtimeBudget`
- **策略引用：** `POL-03-01`、`POL-03-02`、`POL-03-03`、`POL-03-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `ROLE.SCALE.DIMENSION` · `M/RO`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 按区服；按房间；按热点；按队伍亲和
- **目录原文：** 按区服、按房间、按热点、按队伍亲和
- **适用场景/限制：** 扩容维度可以组合；需要定义权重、排空、再均衡和容量上限
- **配置字段族：** `roles[].kind`、`roles[].authorityMode`、`roles[].stateDomainRefs[]`、`roles[].ownership`、`roles[].placement`、`roles[].routingPolicyRef`、`roles[].replication`、`deployments[].roleRefs[]`、`deployments[].replicas`、`deployments[].runtimeBudget`
- **策略引用：** `POL-03-01`、`POL-03-02`、`POL-03-03`、`POL-03-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `ROLE.COORDINATION` · `S/RO`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 无中心；单 leader；选主；外部协调；中心只维护目录；中心分配任务；事件协调
- **目录原文：** 无中心、单 leader、选主、外部协调、中心只维护目录、中心分配任务、事件协调
- **适用场景/限制：** 选主、租约、失联语义、恢复
- **配置字段族：** `roles[].kind`、`roles[].authorityMode`、`roles[].stateDomainRefs[]`、`roles[].ownership`、`roles[].placement`、`roles[].routingPolicyRef`、`roles[].replication`、`deployments[].roleRefs[]`、`deployments[].replicas`、`deployments[].runtimeBudget`
- **策略引用：** `POL-03-01`、`POL-03-02`、`POL-03-03`、`POL-03-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `ROLE.DEPLOYMENT` · `R(M)/DU`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 同 JVM 多职责；每角色进程；每实例独立工程；sidecar/代理；外部托管
- **目录原文：** 同 JVM 多职责、每角色进程、每实例独立工程、sidecar/代理、外部托管
- **适用场景/限制：** 端口、资源、关闭顺序、制品
- **配置字段族：** `roles[].kind`、`roles[].authorityMode`、`roles[].stateDomainRefs[]`、`roles[].ownership`、`roles[].placement`、`roles[].routingPolicyRef`、`roles[].replication`、`deployments[].roleRefs[]`、`deployments[].replicas`、`deployments[].runtimeBudget`
- **策略引用：** `POL-03-01`、`POL-03-02`、`POL-03-03`、`POL-03-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

### 04 服务器间通信

**垂直能力：** 服务间调用、事件、同步语义、服务发现、超时治理和服务身份。

**能力选项族：** 6 个；此主题来自完整设计目录，未实现项继续保留。

#### `COMM.CALL` · `R(S)/LK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 同进程调用；同进程消息；HTTP/REST；gRPC；Dubbo；Thrift；GraphQL 内部接口；自定义 RPC；函数调用
- **目录原文：** 同进程调用、同进程消息、HTTP/REST、gRPC、Dubbo、Thrift、GraphQL 内部接口、自定义 RPC、函数调用
- **适用场景/限制：** unary/stream、同步/异步、鉴权、deadline、取消
- **配置字段族：** `links[].sourceRef`、`links[].targetRef`、`links[].purpose`、`links[].provider`、`links[].discovery`、`links[].loadPolicyRef`、`links[].deadline`、`links[].connectTimeout`、`links[].retryPolicyRef`、`links[].maxInflight`、`links[].delivery`、`links[].security`
- **策略引用：** `POL-04-01`、`POL-04-02`、`POL-04-03`、`POL-04-04`、`POL-04-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `COMM.EVENT` · `R(S)/LK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** Kafka；RabbitMQ；NATS/JetStream；Redis Streams；数据库 outbox；内存总线；文件消息；批消息
- **目录原文：** Kafka、RabbitMQ、NATS/JetStream、Redis Streams、数据库 outbox、内存总线、文件消息、批消息
- **适用场景/限制：** topic/queue、分区、顺序、确认、重投、死信
- **配置字段族：** `links[].sourceRef`、`links[].targetRef`、`links[].purpose`、`links[].provider`、`links[].discovery`、`links[].loadPolicyRef`、`links[].deadline`、`links[].connectTimeout`、`links[].retryPolicyRef`、`links[].maxInflight`、`links[].delivery`、`links[].security`
- **策略引用：** `POL-04-01`、`POL-04-02`、`POL-04-03`、`POL-04-04`、`POL-04-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `COMM.SEMANTIC` · `S/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** request-response；oneway；通知；广播；发布订阅；流；批量；工作队列；补偿查询
- **目录原文：** request-response、oneway、通知、广播、发布订阅、流、批量、工作队列、补偿查询
- **适用场景/限制：** correlation、reply、幂等、未知结果
- **配置字段族：** `links[].sourceRef`、`links[].targetRef`、`links[].purpose`、`links[].provider`、`links[].discovery`、`links[].loadPolicyRef`、`links[].deadline`、`links[].connectTimeout`、`links[].retryPolicyRef`、`links[].maxInflight`、`links[].delivery`、`links[].security`
- **策略引用：** `POL-04-01`、`POL-04-02`、`POL-04-03`、`POL-04-04`、`POL-04-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `COMM.DISCOVERY` · `G/LK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 静态；DNS；注册中心；配置中心；编排 API；目录服务
- **目录原文：** 静态、DNS、注册中心、配置中心、编排 API、目录服务
- **适用场景/限制：** 注册、健康、权重、租约、版本
- **配置字段族：** `links[].sourceRef`、`links[].targetRef`、`links[].purpose`、`links[].provider`、`links[].discovery`、`links[].loadPolicyRef`、`links[].deadline`、`links[].connectTimeout`、`links[].retryPolicyRef`、`links[].maxInflight`、`links[].delivery`、`links[].security`
- **策略引用：** `POL-04-01`、`POL-04-02`、`POL-04-03`、`POL-04-04`、`POL-04-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `COMM.GOVERNANCE` · `M/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 超时；重试；断路；舱壁；限流；优先级；背压；灰度
- **目录原文：** 超时、重试、断路、舱壁、限流、优先级、背压、灰度
- **适用场景/限制：** 可同时启用多项治理；每项需定义作用链路、预算和失败动作
- **配置字段族：** `links[].sourceRef`、`links[].targetRef`、`links[].purpose`、`links[].provider`、`links[].discovery`、`links[].loadPolicyRef`、`links[].deadline`、`links[].connectTimeout`、`links[].retryPolicyRef`、`links[].maxInflight`、`links[].delivery`、`links[].security`
- **策略引用：** `POL-04-01`、`POL-04-02`、`POL-04-03`、`POL-04-04`、`POL-04-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `COMM.SECURITY` · `M/LK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** mTLS；服务 Token；签名消息；网络隔离；ACL；租户身份
- **目录原文：** mTLS、服务 Token、签名消息、网络隔离、ACL、租户身份
- **适用场景/限制：** 密钥引用、轮换、审计、重放
- **配置字段族：** `links[].sourceRef`、`links[].targetRef`、`links[].purpose`、`links[].provider`、`links[].discovery`、`links[].loadPolicyRef`、`links[].deadline`、`links[].connectTimeout`、`links[].retryPolicyRef`、`links[].maxInflight`、`links[].delivery`、`links[].security`
- **策略引用：** `POL-04-01`、`POL-04-02`、`POL-04-03`、`POL-04-04`、`POL-04-05`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

### 05 网络实现

**垂直能力：** 每个监听端点独立选择传输、框架、IO 后端、网络面、安全和帧编码。

**能力选项族：** 6 个；此主题来自完整设计目录，未实现项继续保留。

#### `NET.TRANSPORT` · `R(S)/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** TCP；UDP；KCP；WebSocket；HTTP/1.1；HTTP/2；QUIC/HTTP3；Unix domain；命名管道；loopback
- **目录原文：** TCP、UDP、KCP、WebSocket、HTTP/1.1、HTTP/2、QUIC/HTTP3、Unix domain、命名管道、loopback
- **适用场景/限制：** 传输与协议编码分开；浏览器不能直连原生 TCP/KCP
- **配置字段族：** `endpoints[].transport`、`endpoints[].framework`、`endpoints[].ioBackend`、`endpoints[].bind`、`endpoints[].socketOptions`、`endpoints[].frame`、`endpoints[].websocket`、`endpoints[].udp`、`endpoints[].kcp`、`endpoints[].tls`、`endpoints[].proxyTrust`、`endpoints[].peerTraversal`
- **策略引用：** `POL-05-01`、`POL-05-02`、`POL-05-03`、`POL-05-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `NET.FRAMEWORK` · `S/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** Netty；JDK Channel/Selector；Vert.x；Spring MVC；Spring WebFlux；Jetty；Undertow；原生阻塞；虚拟线程
- **目录原文：** Netty、JDK Channel/Selector、Vert.x、Spring MVC、Spring WebFlux、Jetty、Undertow、原生阻塞、虚拟线程
- **适用场景/限制：** 框架不等于 IO 后端；监听所有权唯一
- **配置字段族：** `endpoints[].transport`、`endpoints[].framework`、`endpoints[].ioBackend`、`endpoints[].bind`、`endpoints[].socketOptions`、`endpoints[].frame`、`endpoints[].websocket`、`endpoints[].udp`、`endpoints[].kcp`、`endpoints[].tls`、`endpoints[].proxyTrust`、`endpoints[].peerTraversal`
- **策略引用：** `POL-05-01`、`POL-05-02`、`POL-05-03`、`POL-05-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `NET.IO` · `S/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** NIO Selector；AIO；epoll；kqueue；io_uring（研究）；阻塞线程；虚拟线程
- **目录原文：** NIO Selector、AIO、epoll、kqueue、io_uring（研究）、阻塞线程、虚拟线程
- **适用场景/限制：** 平台能力、关闭和调度需验证
- **配置字段族：** `endpoints[].transport`、`endpoints[].framework`、`endpoints[].ioBackend`、`endpoints[].bind`、`endpoints[].socketOptions`、`endpoints[].frame`、`endpoints[].websocket`、`endpoints[].udp`、`endpoints[].kcp`、`endpoints[].tls`、`endpoints[].proxyTrust`、`endpoints[].peerTraversal`
- **策略引用：** `POL-05-01`、`POL-05-02`、`POL-05-03`、`POL-05-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `NET.ROLE` · `M/EP`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 控制面；游戏数据面；管理面；指标面；内部面；边缘面
- **目录原文：** 控制面、游戏数据面、管理面、指标面、内部面、边缘面
- **适用场景/限制：** TLS、认证、限流和暴露范围分别配置
- **配置字段族：** `endpoints[].transport`、`endpoints[].framework`、`endpoints[].ioBackend`、`endpoints[].bind`、`endpoints[].socketOptions`、`endpoints[].frame`、`endpoints[].websocket`、`endpoints[].udp`、`endpoints[].kcp`、`endpoints[].tls`、`endpoints[].proxyTrust`、`endpoints[].peerTraversal`
- **策略引用：** `POL-05-01`、`POL-05-02`、`POL-05-03`、`POL-05-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `NET.SECURITY` · `M/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** TLS/WSS；mTLS；UDP 握手票据；消息 MAC；代理信任；Origin/Host 校验
- **目录原文：** TLS/WSS、mTLS、UDP 握手票据、消息 MAC、代理信任、Origin/Host 校验
- **适用场景/限制：** 控制面加密不代表 UDP 数据面安全
- **配置字段族：** `endpoints[].transport`、`endpoints[].framework`、`endpoints[].ioBackend`、`endpoints[].bind`、`endpoints[].socketOptions`、`endpoints[].frame`、`endpoints[].websocket`、`endpoints[].udp`、`endpoints[].kcp`、`endpoints[].tls`、`endpoints[].proxyTrust`、`endpoints[].peerTraversal`
- **策略引用：** `POL-05-01`、`POL-05-02`、`POL-05-03`、`POL-05-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `NET.CODEC` · `G/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 长度帧；分隔符；固定头；压缩；分片；批量
- **目录原文：** 长度帧、分隔符、固定头、压缩、分片、批量
- **适用场景/限制：** 这些是帧与编解码能力；流控在“连接流量限制”和“队列超限处理”中定义。最大帧、半包/粘包和异常关闭仍需确认
- **配置字段族：** `endpoints[].transport`、`endpoints[].framework`、`endpoints[].ioBackend`、`endpoints[].bind`、`endpoints[].socketOptions`、`endpoints[].frame`、`endpoints[].websocket`、`endpoints[].udp`、`endpoints[].kcp`、`endpoints[].tls`、`endpoints[].proxyTrust`、`endpoints[].peerTraversal`
- **策略引用：** `POL-05-01`、`POL-05-02`、`POL-05-03`、`POL-05-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

### 06 连接管理

**垂直能力：** 连接形态、认证绑定、心跳、重连、粘性路由、队列与异常连接处理。

**能力选项族：** 9 个；此主题来自完整设计目录，未实现项继续保留。

#### `CONN.SHAPE` · `S/EP`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 短连接；keepalive；玩家长连接；服务连接池；UDP 无连接+逻辑会话；流；批连接
- **目录原文：** 短连接、keepalive、玩家长连接、服务连接池、UDP 无连接+逻辑会话、流、批连接
- **适用场景/限制：** 
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `CONN.LIFECYCLE` · `G/EP`

- **候选语义：** 流程节点（`workflow`）
- **候选选项：** new；handshake；authenticated；online；paused；draining；closed；quarantined
- **目录原文：** new、handshake、authenticated、online、paused、draining、closed、quarantined
- **适用场景/限制：** 
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `CONN.BINDING` · `S/EP`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单端绑定；多端绑定；设备绑定
- **目录原文：** 单端绑定、多端绑定、设备绑定
- **适用场景/限制：** 每个端点选一种绑定模式；绑定链为 connection→session→account→role→player。连接代际是必需机制，不是绑定模式；需要定义解绑、代际递增和旧连接回调保护
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `CONN.HEARTBEAT` · `M/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 应用 ping；传输 keepalive；空闲超时；读写超时；服务探针；无心跳协议
- **目录原文：** 应用 ping、传输 keepalive、空闲超时、读写超时、服务探针、无心跳协议
- **适用场景/限制：** 
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `CONN.RECONNECT` · `G/EP`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 重新登录；恢复票据；快照；增量；重放；重建房间；连接迁移；重连重选；拒绝恢复
- **目录原文：** 重新登录、恢复票据、快照、增量、重放、重建房间、连接迁移、重连重选、拒绝恢复
- **适用场景/限制：** 
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `CONN.FLOW` · `M/EP`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** IP 限流；账号限流；会话限流；最大在途；出站队列
- **目录原文：** IP 限流、账号限流、会话限流、最大在途、出站队列
- **适用场景/限制：** 这些是流量上限；队列超限后丢弃、合并、断开或按优先级处理在“队列超限处理”中单独选择，并定义慢客户端隔离
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `CONN.FLOW.OVERFLOW` · `M/EP`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 丢弃；合并；断开；优先级
- **目录原文：** 丢弃、合并、断开、优先级
- **适用场景/限制：** 每种超限动作需要定义适用消息类别、队列上限和可观察计数；丢弃关键消息前必须确认业务可接受
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `CONN.STICKY` · `S/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 网关粘性；owner 路由；无状态均衡
- **目录原文：** 网关粘性、owner 路由、无状态均衡
- **适用场景/限制：** 每个链路选一种粘性策略；连接迁移和重连重选属于断线恢复，在“断线重连”中多选
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `CONN.ABNORMAL` · `M/EP`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 慢读；半开；畸形；重复；NAT 改变；重连风暴；代理断开
- **目录原文：** 慢读、半开、畸形、重复、NAT 改变、重连风暴、代理断开
- **适用场景/限制：** 
- **配置字段族：** `connections[].endpointRef`、`connections[].maxConnections`、`connections[].handshakeTimeout`、`connections[].authenticationTimeout`、`connections[].heartbeat`、`connections[].requestBudget`、`connections[].outboundBudget`、`connections[].overflowPolicyRef`、`connections[].recovery`、`connections[].drain`
- **策略引用：** `POL-06-01`、`POL-06-02`、`POL-06-03`、`POL-06-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

### 07 协议

**垂直能力：** 序列化、消息族、同步语义、版本兼容、跨语言生成和错误 envelope。

**能力选项族：** 7 个；此主题来自完整设计目录，未实现项继续保留。

#### `PROTO.SERIALIZATION` · `S/LK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 自定义二进制；自定义文本；JSON；Protobuf；MessagePack；FlatBuffers；CBOR；Avro；XML；表单编码
- **目录原文：** 自定义二进制、自定义文本、JSON、Protobuf、MessagePack、FlatBuffers、CBOR、Avro、XML、表单编码
- **适用场景/限制：** schema、字段 ID、版本、未知字段、枚举、null、精度；SQL 属于查询语言，不作为通用网络 codec
- **配置字段族：** `protocols[].linkRefs[]`、`protocols[].schemaSource`、`protocols[].codec`、`protocols[].messageIds`、`protocols[].valueMapping`、`protocols[].envelope`、`protocols[].limits`、`protocols[].compatibility`、`protocols[].codegenTargets[]`、`sync[].tickRate`、`sync[].snapshot`、`sync[].inputTimeline`、`sync[].prediction`
- **策略引用：** `POL-07-01`、`POL-07-02`、`POL-07-03`、`POL-07-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `PROTO.MESSAGE` · `M/LK`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** command；response；push；event；snapshot；delta；input frame；replay；batch；stream
- **目录原文：** command、response、push、event、snapshot、delta、input frame、replay、batch、stream
- **适用场景/限制：** correlation、幂等键、优先级、压缩
- **配置字段族：** `protocols[].linkRefs[]`、`protocols[].schemaSource`、`protocols[].codec`、`protocols[].messageIds`、`protocols[].valueMapping`、`protocols[].envelope`、`protocols[].limits`、`protocols[].compatibility`、`protocols[].codegenTargets[]`、`sync[].tickRate`、`sync[].snapshot`、`sync[].inputTimeline`、`sync[].prediction`
- **策略引用：** `POL-07-01`、`POL-07-02`、`POL-07-03`、`POL-07-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `PROTO.SYNC` · `S/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 请求响应；状态快照；增量；事件流；帧同步；锁步；客户端预测/服务器校正；回放
- **目录原文：** 请求响应、状态快照、增量、事件流、帧同步、锁步、客户端预测/服务器校正、回放
- **适用场景/限制：** 编码格式不能代替同步语义
- **配置字段族：** `protocols[].linkRefs[]`、`protocols[].schemaSource`、`protocols[].codec`、`protocols[].messageIds`、`protocols[].valueMapping`、`protocols[].envelope`、`protocols[].limits`、`protocols[].compatibility`、`protocols[].codegenTargets[]`、`sync[].tickRate`、`sync[].snapshot`、`sync[].inputTimeline`、`sync[].prediction`
- **策略引用：** `POL-07-01`、`POL-07-02`、`POL-07-03`、`POL-07-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `PROTO.VERSION` · `G/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 开发破坏式；字段向后兼容；双读；双写；版本协商；能力探测；灰度
- **目录原文：** 开发破坏式、字段向后兼容、双读、双写、版本协商、能力探测、灰度
- **适用场景/限制：** 协议 ID、弃用窗口、回滚
- **配置字段族：** `protocols[].linkRefs[]`、`protocols[].schemaSource`、`protocols[].codec`、`protocols[].messageIds`、`protocols[].valueMapping`、`protocols[].envelope`、`protocols[].limits`、`protocols[].compatibility`、`protocols[].codegenTargets[]`、`sync[].tickRate`、`sync[].snapshot`、`sync[].inputTimeline`、`sync[].prediction`
- **策略引用：** `POL-07-01`、`POL-07-02`、`POL-07-03`、`POL-07-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `PROTO.GEN` · `S/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 构建期生成；运行时反射；手写映射
- **目录原文：** 构建期生成、运行时反射、手写映射
- **适用场景/限制：** 选择代码产物的生成方式；目标语言和生成目录在“生成目标”中多选，所有权、编译器版本和摘要仍需确认
- **配置字段族：** `protocols[].linkRefs[]`、`protocols[].schemaSource`、`protocols[].codec`、`protocols[].messageIds`、`protocols[].valueMapping`、`protocols[].envelope`、`protocols[].limits`、`protocols[].compatibility`、`protocols[].codegenTargets[]`、`sync[].tickRate`、`sync[].snapshot`、`sync[].inputTimeline`、`sync[].prediction`
- **策略引用：** `POL-07-01`、`POL-07-02`、`POL-07-03`、`POL-07-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `PROTO.GEN.TARGET` · `M/P`

- **候选语义：** 预算 / 目标维度（`dimension`）
- **候选选项：** Java；C#；Dart；TypeScript；Go；Rust
- **目录原文：** Java、C#、Dart、TypeScript、Go、Rust
- **适用场景/限制：** 可同时生成多个目标语言；每种语言需确认生成目录、编译器版本和产物所有权
- **配置字段族：** `protocols[].codegenTargets[]`、`protocols[].schemaSource`、`protocols[].compatibility`
- **策略引用：** `POL-07-01`、`POL-07-02`、`POL-07-03`、`POL-07-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `PROTO.ERROR` · `M/LK`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 统一 envelope；稳定错误码；字段错误；重试提示；未知提交标记；trace 关联
- **目录原文：** 统一 envelope、稳定错误码、字段错误、重试提示、未知提交标记、trace 关联
- **适用场景/限制：** 可同时启用多个错误字段；客户端可见和内部诊断分开，字段是否可空和何时出现分别定义
- **配置字段族：** `protocols[].linkRefs[]`、`protocols[].schemaSource`、`protocols[].codec`、`protocols[].messageIds`、`protocols[].valueMapping`、`protocols[].envelope`、`protocols[].limits`、`protocols[].compatibility`、`protocols[].codegenTargets[]`、`sync[].tickRate`、`sync[].snapshot`、`sync[].inputTimeline`、`sync[].prediction`
- **策略引用：** `POL-07-01`、`POL-07-02`、`POL-07-03`、`POL-07-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

### 08 热更

**垂直能力：** 变更对象、应用时机、分发、失败回滚、审批和审计。

**能力选项族：** 6 个；此主题来自完整设计目录，未实现项继续保留。

#### `HOT.SCOPE` · `R(M)/ENV`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 数值配置；运行参数；活动；脚本；插件；服务 handler；代理方法；协议；数据 schema；资源
- **目录原文：** 数值配置、运行参数、活动、脚本、插件、服务 handler、代理方法、协议、数据 schema、资源
- **适用场景/限制：** 协议/字段结构通常需要重启或迁移；可同时选择多个热更范围，但每个范围需要独立生效与回滚策略
- **配置字段族：** `updates[].targetRefs[]`、`updates[].mechanism`、`updates[].artifact`、`updates[].activation`、`updates[].rollout`、`updates[].timeout`、`updates[].rollback`、`updates[].sandbox`、`updates[].auditPolicyRef`
- **策略引用：** `POL-08-01`、`POL-08-02`、`POL-08-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `HOT.METHOD` · `S/TK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 快照切换；ClassLoader 插件；脚本引擎；Instrumentation/代理替换
- **目录原文：** 快照切换、ClassLoader 插件、脚本引擎、Instrumentation/代理替换
- **适用场景/限制：** 每个变更对象只选一种热更机制；滚动/重启是热更失败或结构变更时的退路，不列在热更机制中。核心代码和状态结构需要限制；配置中心、管理 API 和制品仓库属于发布分发渠道
- **配置字段族：** `updates[].targetRefs[]`、`updates[].mechanism`、`updates[].artifact`、`updates[].activation`、`updates[].rollout`、`updates[].timeout`、`updates[].rollback`、`updates[].sandbox`、`updates[].auditPolicyRef`
- **策略引用：** `POL-08-01`、`POL-08-02`、`POL-08-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `HOT.APPLY` · `G/TK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 立即；Tick；安全点；下一局；逐服灰度；滚动；维护窗口；对局固定版本；对局动态版本
- **目录原文：** 立即、Tick、安全点、下一局、逐服灰度、滚动、维护窗口、对局固定版本、对局动态版本
- **适用场景/限制：** 生效时机需要说明对在线对局的影响；固定版本与动态版本分别定义
- **配置字段族：** `updates[].targetRefs[]`、`updates[].mechanism`、`updates[].artifact`、`updates[].activation`、`updates[].rollout`、`updates[].timeout`、`updates[].rollback`、`updates[].sandbox`、`updates[].auditPolicyRef`
- **策略引用：** `POL-08-01`、`POL-08-02`、`POL-08-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `HOT.DISTRIBUTE` · `G/TK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 本地 watch；通知拉取；轮询；中心发布；节点确认；制品分发
- **目录原文：** 本地 watch、通知拉取、轮询、中心发布、节点确认、制品分发
- **适用场景/限制：** 通知可能丢失，需要补偿；节点确认和制品分发需要幂等
- **配置字段族：** `updates[].targetRefs[]`、`updates[].mechanism`、`updates[].artifact`、`updates[].activation`、`updates[].rollout`、`updates[].timeout`、`updates[].rollback`、`updates[].sandbox`、`updates[].auditPolicyRef`
- **策略引用：** `POL-08-01`、`POL-08-02`、`POL-08-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `HOT.FAIL` · `G/TK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 保旧；回滚；停止推进；隔离节点；暂停进入；人工修复；重启
- **目录原文：** 保旧、回滚、停止推进、隔离节点、暂停进入、人工修复、重启
- **适用场景/限制：** 不可逆数据变更不能假设自动回滚；失败动作需要与数据变更类型匹配
- **配置字段族：** `updates[].targetRefs[]`、`updates[].mechanism`、`updates[].artifact`、`updates[].activation`、`updates[].rollout`、`updates[].timeout`、`updates[].rollback`、`updates[].sandbox`、`updates[].auditPolicyRef`
- **策略引用：** `POL-08-01`、`POL-08-02`、`POL-08-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `HOT.AUDIT` · `M/TK`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 权限；审批；dry-run；摘要；签名；操作者/IP；前后版本；影响范围
- **目录原文：** 权限、审批、dry-run、摘要、签名、操作者/IP、前后版本、影响范围
- **适用场景/限制：** 关键变更需要耐久审计；审计记录不可与发布制品分离
- **配置字段族：** `updates[].targetRefs[]`、`updates[].mechanism`、`updates[].artifact`、`updates[].activation`、`updates[].rollout`、`updates[].timeout`、`updates[].rollback`、`updates[].sandbox`、`updates[].auditPolicyRef`
- **策略引用：** `POL-08-01`、`POL-08-02`、`POL-08-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

### 09 游戏业务配置

**垂直能力：** 游戏配置来源、表格格式、类型映射、加载、发现、原子发布和读取缓存。

**能力选项族：** 8 个；此主题来自完整设计目录，未实现项继续保留。

#### `CFG.SOURCE` · `R(S)/DA`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** CSV；JSON；YAML/TOML；SQL 表/视图；Excel 导出；classpath；对象存储；HTTP；配置中心；远程 Git；内嵌资源
- **目录原文：** CSV、JSON、YAML/TOML、SQL 表/视图、Excel 导出、classpath、对象存储、HTTP、配置中心、远程 Git、内嵌资源
- **适用场景/限制：** 
- **配置字段族：** `configSets[].sources[]`、`configSets[].manifest`、`configSets[].encoding`、`configSets[].csv.headerRows[]`、`configSets[].csv.dialect`、`configSets[].schema`、`configSets[].keys`、`configSets[].references[]`、`configSets[].mapping`、`configSets[].loadPolicyRef`、`configSets[].discovery`、`configSets[].publication`、`configSets[].retention`
- **策略引用：** `POL-09-01`、`POL-09-02`、`POL-09-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `CFG.CSV` · `S/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单字段头；多行头（字段/类型/可见性/说明）；外部 schema
- **目录原文：** 单字段头、多行头（字段/类型/可见性/说明）、外部 schema
- **适用场景/限制：** 表头模式单选；每张表可以选择不同的表头模式
- **配置字段族：** `configSets[].sources[]`、`configSets[].manifest`、`configSets[].encoding`、`configSets[].csv.headerRows[]`、`configSets[].csv.dialect`、`configSets[].schema`、`configSets[].keys`、`configSets[].references[]`、`configSets[].mapping`、`configSets[].loadPolicyRef`、`configSets[].discovery`、`configSets[].publication`、`configSets[].retention`
- **策略引用：** `POL-09-01`、`POL-09-02`、`POL-09-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `CFG.CSV.PARSER` · `M/DA`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 自定义分隔符；引号转义；BOM；多行单元格；完整 CSV 解析
- **目录原文：** 自定义分隔符、引号转义、BOM、多行单元格、完整 CSV 解析
- **适用场景/限制：** 可同时启用多项解析能力；不允许用简单 split 代替完整 CSV 解析
- **配置字段族：** `configSets[].sources[]`、`configSets[].manifest`、`configSets[].encoding`、`configSets[].csv.headerRows[]`、`configSets[].csv.dialect`、`configSets[].schema`、`configSets[].keys`、`configSets[].references[]`、`configSets[].mapping`、`configSets[].loadPolicyRef`、`configSets[].discovery`、`configSets[].publication`、`configSets[].retention`
- **策略引用：** `POL-09-01`、`POL-09-02`、`POL-09-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `CFG.MAPPING` · `M/DA`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 强类型 record/POJO；不可变快照；动态 map；生成 cache；统一 registry；领域聚合视图；每表索引；引用完整性；版本不可变
- **目录原文：** 强类型 record/POJO、不可变快照、动态 map、生成 cache、统一 registry、领域聚合视图、每表索引、引用完整性、版本不可变
- **适用场景/限制：** 可同时启用多项映射能力；每张表需要确认键、引用和版本边界
- **配置字段族：** `configSets[].sources[]`、`configSets[].manifest`、`configSets[].encoding`、`configSets[].csv.headerRows[]`、`configSets[].csv.dialect`、`configSets[].schema`、`configSets[].keys`、`configSets[].references[]`、`configSets[].mapping`、`configSets[].loadPolicyRef`、`configSets[].discovery`、`configSets[].publication`、`configSets[].retention`
- **策略引用：** `POL-09-01`、`POL-09-02`、`POL-09-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `CFG.LOAD` · `G/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 启动全量；分组；首次访问；预热；手动刷新；按依赖拓扑加载
- **目录原文：** 启动全量、分组、首次访问、预热、手动刷新、按依赖拓扑加载
- **适用场景/限制：** 必需表缺失和加载预算需要显式处理
- **配置字段族：** `configSets[].sources[]`、`configSets[].manifest`、`configSets[].encoding`、`configSets[].csv.headerRows[]`、`configSets[].csv.dialect`、`configSets[].schema`、`configSets[].keys`、`configSets[].references[]`、`configSets[].mapping`、`configSets[].loadPolicyRef`、`configSets[].discovery`、`configSets[].publication`、`configSets[].retention`
- **策略引用：** `POL-09-01`、`POL-09-02`、`POL-09-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `CFG.DISCOVERY` · `M/DA`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 显式 manifest；目录扫描；版本目录；通知；轮询；watch；配置中心订阅
- **目录原文：** 显式 manifest、目录扫描、版本目录、通知、轮询、watch、配置中心订阅
- **适用场景/限制：** 需要检测版本倒退和丢通知；可同时启用多个发现方式
- **配置字段族：** `configSets[].sources[]`、`configSets[].manifest`、`configSets[].encoding`、`configSets[].csv.headerRows[]`、`configSets[].csv.dialect`、`configSets[].schema`、`configSets[].keys`、`configSets[].references[]`、`configSets[].mapping`、`configSets[].loadPolicyRef`、`configSets[].discovery`、`configSets[].publication`、`configSets[].retention`
- **策略引用：** `POL-09-01`、`POL-09-02`、`POL-09-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `CFG.PUBLISH` · `G/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单表原子；配置包原子；跨表快照；按区服；按节点；按对局固定版本
- **目录原文：** 单表原子、配置包原子、跨表快照、按区服、按节点、按对局固定版本
- **适用场景/限制：** 发布前必须完成解析和引用校验；不同范围可以组合
- **配置字段族：** `configSets[].sources[]`、`configSets[].manifest`、`configSets[].encoding`、`configSets[].csv.headerRows[]`、`configSets[].csv.dialect`、`configSets[].schema`、`configSets[].keys`、`configSets[].references[]`、`configSets[].mapping`、`configSets[].loadPolicyRef`、`configSets[].discovery`、`configSets[].publication`、`configSets[].retention`
- **策略引用：** `POL-09-01`、`POL-09-02`、`POL-09-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `CFG.CACHE` · `M/DA`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** `ItemConfigCache`；`ConfigRegistry<T>`；本地只读索引；共享缓存；快照句柄
- **目录原文：** `ItemConfigCache`、`ConfigRegistry<T>`、本地只读索引、共享缓存、快照句柄
- **适用场景/限制：** 配置缓存不等于玩家业务缓存；需要定义失效、版本和内存上限
- **配置字段族：** `configSets[].sources[]`、`configSets[].manifest`、`configSets[].encoding`、`configSets[].csv.headerRows[]`、`configSets[].csv.dialect`、`configSets[].schema`、`configSets[].keys`、`configSets[].references[]`、`configSets[].mapping`、`configSets[].loadPolicyRef`、`configSets[].discovery`、`configSets[].publication`、`configSets[].retention`
- **策略引用：** `POL-09-01`、`POL-09-02`、`POL-09-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

### 10 缓存/数据库/持久化

**垂直能力：** 按数据域决定事实来源、存储、访问、分布、缓存、写策略、一致性和恢复。

**能力选项族：** 9 个；此主题来自完整设计目录，未实现项继续保留。

#### `DATA.DOMAIN` · `R(S)/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 账号；角色；玩家档案；背包；货币；任务；对局；房间；世界；社交；公会；排行；聊天；审计；配置；指标；回放
- **目录原文：** 账号、角色、玩家档案、背包、货币、任务、对局、房间、世界、社交、公会、排行、聊天、审计、配置、指标、回放
- **适用场景/限制：** 
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `DATA.STORE` · `R(S)/DA`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 内存；SQLite；H2；PostgreSQL；MySQL；MongoDB；Redis；对象存储；时序库；搜索库；事件日志
- **目录原文：** 内存、SQLite、H2、PostgreSQL、MySQL、MongoDB、Redis、对象存储、时序库、搜索库、事件日志
- **适用场景/限制：** 每个数据域可以不同，不默认全项目单库；需要确认事实来源、耐久性和恢复边界
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `DATA.ACCESS` · `R(S)/DA`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** JDBC/SQL；MyBatis；JPA；文档映射；Repository；事件存储；手写查询；批接口
- **目录原文：** JDBC/SQL、MyBatis、JPA、文档映射、Repository、事件存储、手写查询、批接口
- **适用场景/限制：** 每个数据域只选一种主要访问方式；事务和线程边界另行确认
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `DATA.DISTRIBUTION` · `M/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单库；多 schema；按租户；按区服；按玩家；分库分表；读写分离；主从；区域主写
- **目录原文：** 单库、多 schema、按租户、按区服、按玩家、分库分表、读写分离、主从、区域主写
- **适用场景/限制：** 需要定义路由、迁移和跨分片查询；可同时启用多个分布维度
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `DATA.CACHE` · `G/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 无缓存；L1；本地+Redis L2；Redis 结构；负缓存；只读索引；热 key 分片
- **目录原文：** 无缓存、L1、本地+Redis L2、Redis 结构、负缓存、只读索引、热 key 分片
- **适用场景/限制：** 需要定义 TTL、失效、版本和容量；可同时组合多个缓存层
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `DATA.WRITE` · `G/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 事务提交；cache-aside；read/write-through；write-behind；事件追加+快照；CQRS/outbox
- **目录原文：** 事务提交、cache-aside、read/write-through、write-behind、事件追加+快照、CQRS/outbox
- **适用场景/限制：** 需要说明事实来源和丢失窗口；多个写入策略组合时必须定义顺序与补偿
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `DATA.CONSISTENCY` · `M/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单 owner；乐观版本 CAS；悲观锁；事务；幂等键；补偿；对账
- **目录原文：** 单 owner、乐观版本 CAS、悲观锁、事务、幂等键、补偿、对账
- **适用场景/限制：** 需要处理旧 owner、未知提交和重复副作用；可同时启用多个一致性手段
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `DATA.FAILURE` · `G/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 直接失败；有限退避；断路；只读；暂停玩法；内存保留；有界持久队列；人工对账
- **目录原文：** 直接失败、有限退避、断路、只读、暂停玩法、内存保留、有界持久队列、人工对账
- **适用场景/限制：** 不允许无限重试或无限攒内存；需要定义退出条件和恢复入口
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `DATA.RECOVERY` · `G/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 备份恢复；快照；重放；检查点；迁移；重建缓存；数据修复
- **目录原文：** 备份恢复、快照、重放、检查点、迁移、重建缓存、数据修复
- **适用场景/限制：** RPO/RTO 由场景确认；可组合多种恢复手段，但需要定义恢复顺序
- **配置字段族：** `dataDomains[].truthSourceRef`、`dataDomains[].ownerRef`、`stores[].provider`、`stores[].connection`、`stores[].pool`、`stores[].timeouts`、`stores[].durability`、`dataDomains[].partitioning`、`dataDomains[].persistence`、`dataDomains[].dirtyFlush`、`dataDomains[].concurrency`、`caches[].layers[]`、`caches[].capacity`、`caches[].ttl`、`caches[].invalidation`、`dataDomains[].recovery`
- **策略引用：** `POL-10-01`、`POL-10-02`、`POL-10-03`、`POL-10-04`、`POL-10-05`、`POL-10-06`、`POL-10-07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

### 11 定时任务

**垂直能力：** 时钟、任务调度、持久化、分布式执行、并发重叠和失败重试。

**能力选项族：** 7 个；此主题来自完整设计目录，未实现项继续保留。

#### `SCHED.CLOCK` · `R(S)/ENV`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** wall clock；monotonic；业务日历；UTC；区域时区；可控假时钟
- **目录原文：** wall clock、monotonic、业务日历、UTC、区域时区、可控假时钟
- **适用场景/限制：** 
- **配置字段族：** `tasks[].trigger`、`tasks[].clockRef`、`tasks[].calendar`、`tasks[].targetRef`、`tasks[].overlapPolicyRef`、`tasks[].misfirePolicyRef`、`tasks[].lease`、`tasks[].executionBudget`、`tasks[].deduplication`、`tasks[].persistenceRef`
- **策略引用：** `POL-11-01`、`POL-11-02`、`POL-11-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `SCHED.LOCAL` · `R(S)/TK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** fixed-rate；fixed-delay；一次性；延迟队列；时间轮；cron；业务 Tick
- **目录原文：** fixed-rate、fixed-delay、一次性、延迟队列、时间轮、cron、业务 Tick
- **适用场景/限制：** 
- **配置字段族：** `tasks[].trigger`、`tasks[].clockRef`、`tasks[].calendar`、`tasks[].targetRef`、`tasks[].overlapPolicyRef`、`tasks[].misfirePolicyRef`、`tasks[].lease`、`tasks[].executionBudget`、`tasks[].deduplication`、`tasks[].persistenceRef`
- **策略引用：** `POL-11-01`、`POL-11-02`、`POL-11-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `SCHED.PERSIST` · `S/TK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 内存；数据库；事件日志
- **目录原文：** 内存、数据库、事件日志
- **适用场景/限制：** 这些是任务状态存储；Quartz、XXL-JOB 等调度器实现在“调度器实现”中选择
- **配置字段族：** `tasks[].trigger`、`tasks[].clockRef`、`tasks[].calendar`、`tasks[].targetRef`、`tasks[].overlapPolicyRef`、`tasks[].misfirePolicyRef`、`tasks[].lease`、`tasks[].executionBudget`、`tasks[].deduplication`、`tasks[].persistenceRef`
- **策略引用：** `POL-11-01`、`POL-11-02`、`POL-11-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `SCHED.DISTRIBUTED` · `S/TK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** leader；租约抢占；分片；队列 worker
- **目录原文：** leader、租约抢占、分片、队列 worker
- **适用场景/限制：** 这些是分布式协调方式；具体调度器产品在“调度器实现”中选择
- **配置字段族：** `tasks[].trigger`、`tasks[].clockRef`、`tasks[].calendar`、`tasks[].targetRef`、`tasks[].overlapPolicyRef`、`tasks[].misfirePolicyRef`、`tasks[].lease`、`tasks[].executionBudget`、`tasks[].deduplication`、`tasks[].persistenceRef`
- **策略引用：** `POL-11-01`、`POL-11-02`、`POL-11-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `SCHED.PRODUCT` · `S/TK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** Quartz；XXL-JOB；ElasticJob；Kubernetes CronJob；外部调度器
- **目录原文：** Quartz、XXL-JOB、ElasticJob、Kubernetes CronJob、外部调度器
- **适用场景/限制：** 每个任务选一种调度器实现；协调方式、持久化和重试策略分别定义
- **配置字段族：** `tasks[].trigger`、`tasks[].clockRef`、`tasks[].calendar`、`tasks[].targetRef`、`tasks[].overlapPolicyRef`、`tasks[].misfirePolicyRef`、`tasks[].lease`、`tasks[].executionBudget`、`tasks[].deduplication`、`tasks[].persistenceRef`
- **策略引用：** `POL-11-01`、`POL-11-02`、`POL-11-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `SCHED.OVERLAP` · `S/TK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 禁止重叠；合并；跳过；排队；并行；按 key 串行
- **目录原文：** 禁止重叠、合并、跳过、排队、并行、按 key 串行
- **适用场景/限制：** 
- **配置字段族：** `tasks[].trigger`、`tasks[].clockRef`、`tasks[].calendar`、`tasks[].targetRef`、`tasks[].overlapPolicyRef`、`tasks[].misfirePolicyRef`、`tasks[].lease`、`tasks[].executionBudget`、`tasks[].deduplication`、`tasks[].persistenceRef`
- **策略引用：** `POL-11-01`、`POL-11-02`、`POL-11-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

#### `SCHED.RETRY` · `G/TK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 不重试；有限退避；死信；人工重跑；补偿任务；结果对账
- **目录原文：** 不重试、有限退避、死信、人工重跑、补偿任务、结果对账
- **适用场景/限制：** 
- **配置字段族：** `tasks[].trigger`、`tasks[].clockRef`、`tasks[].calendar`、`tasks[].targetRef`、`tasks[].overlapPolicyRef`、`tasks[].misfirePolicyRef`、`tasks[].lease`、`tasks[].executionBudget`、`tasks[].deduplication`、`tasks[].persistenceRef`
- **策略引用：** `POL-11-01`、`POL-11-02`、`POL-11-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`task`；目标实现=`absent`；生成验收=`generatable`

### 12 线程模型与线程池

**垂直能力：** 执行模型、执行域、key 绑定、线程池、异步回 owner 和资源预算。

**能力选项族：** 7 个；此主题来自完整设计目录，未实现项继续保留。

#### `EXEC.MODEL` · `R(S)/RO`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 统一单线程；key/lane；Actor mailbox；共享并发；请求池；虚拟线程；事件循环；计算池；数据流
- **目录原文：** 统一单线程、key/lane、Actor mailbox、共享并发、请求池、虚拟线程、事件循环、计算池、数据流
- **适用场景/限制：** 
- **配置字段族：** `executionDomains[].model`、`executionDomains[].bindingKey`、`executionDomains[].poolRef`、`pools[].kind`、`pools[].workers`、`pools[].queue`、`pools[].concurrencyLimit`、`executionDomains[].callbackTarget`、`executionDomains[].taskBudget`、`executionDomains[].contextPropagation`
- **策略引用：** `POL-12-01`、`POL-12-02`、`POL-12-03`、`POL-12-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `EXEC.DOMAIN` · `R(S)/RO`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** Net IO；业务 owner；RPC 回调；阻塞 IO；数据库；计算；定时触发；日志/监控；管理
- **目录原文：** Net IO、业务 owner、RPC 回调、阻塞 IO、数据库、计算、定时触发、日志/监控、管理
- **适用场景/限制：** 
- **配置字段族：** `executionDomains[].model`、`executionDomains[].bindingKey`、`executionDomains[].poolRef`、`pools[].kind`、`pools[].workers`、`pools[].queue`、`pools[].concurrencyLimit`、`executionDomains[].callbackTarget`、`executionDomains[].taskBudget`、`executionDomains[].contextPropagation`
- **策略引用：** `POL-12-01`、`POL-12-02`、`POL-12-03`、`POL-12-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `EXEC.BOUND` · `S/RO`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 玩家；房间；场景；区服；服务；请求；分片；无状态
- **目录原文：** 玩家、房间、场景、区服、服务、请求、分片、无状态
- **适用场景/限制：** 需要定义 key 到执行域的映射，以及迁移时的暂停、交接和失败回退
- **配置字段族：** `executionDomains[].model`、`executionDomains[].bindingKey`、`executionDomains[].poolRef`、`pools[].kind`、`pools[].workers`、`pools[].queue`、`pools[].concurrencyLimit`、`executionDomains[].callbackTarget`、`executionDomains[].taskBudget`、`executionDomains[].contextPropagation`
- **策略引用：** `POL-12-01`、`POL-12-02`、`POL-12-03`、`POL-12-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `EXEC.POOL` · `R(S)/DU`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 固定大小池；弹性池；虚拟线程池
- **目录原文：** 固定大小池、弹性池、虚拟线程池
- **适用场景/限制：** 每个部署单元只选一种池机制；队列、优先级、拒绝、共享/隔离、命名、指标和关闭在配置页分别设置
- **配置字段族：** `executionDomains[].model`、`executionDomains[].bindingKey`、`executionDomains[].poolRef`、`pools[].kind`、`pools[].workers`、`pools[].queue`、`pools[].concurrencyLimit`、`executionDomains[].callbackTarget`、`executionDomains[].taskBudget`、`executionDomains[].contextPropagation`
- **策略引用：** `POL-12-01`、`POL-12-02`、`POL-12-03`、`POL-12-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `EXEC.CALLBACK` · `S/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 回原 owner；专用 callback；消息投递
- **目录原文：** 回原 owner、专用 callback、消息投递
- **适用场景/限制：** 每个执行域选一种回调目标；取消语义在“取消语义”中单独选择。Future 完成线程不能隐式修改状态
- **配置字段族：** `executionDomains[].model`、`executionDomains[].bindingKey`、`executionDomains[].poolRef`、`pools[].kind`、`pools[].workers`、`pools[].queue`、`pools[].concurrencyLimit`、`executionDomains[].callbackTarget`、`executionDomains[].taskBudget`、`executionDomains[].contextPropagation`
- **策略引用：** `POL-12-01`、`POL-12-02`、`POL-12-03`、`POL-12-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `EXEC.CANCEL` · `S/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 可中断取消；不可中断取消
- **目录原文：** 可中断取消、不可中断取消
- **适用场景/限制：** 选择异步任务被取消时的语义；不可中断取消仍需在安全点检查结果是否被接受
- **配置字段族：** `executionDomains[].model`、`executionDomains[].bindingKey`、`executionDomains[].poolRef`、`pools[].kind`、`pools[].workers`、`pools[].queue`、`pools[].concurrencyLimit`、`executionDomains[].callbackTarget`、`executionDomains[].taskBudget`、`executionDomains[].contextPropagation`
- **策略引用：** `POL-12-01`、`POL-12-02`、`POL-12-03`、`POL-12-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `EXEC.BUDGET` · `M/RO`

- **候选语义：** 预算 / 目标维度（`dimension`）
- **候选选项：** CPU；任务数；队列；内存；阻塞时长；最大在途；数据库连接
- **目录原文：** CPU、任务数、队列、内存、阻塞时长、最大在途、数据库连接
- **适用场景/限制：** 可同时选择多个预算维度；需要汇总并校验全进程和多实例总预算
- **配置字段族：** `executionDomains[].model`、`executionDomains[].bindingKey`、`executionDomains[].poolRef`、`pools[].kind`、`pools[].workers`、`pools[].queue`、`pools[].concurrencyLimit`、`executionDomains[].callbackTarget`、`executionDomains[].taskBudget`、`executionDomains[].contextPropagation`
- **策略引用：** `POL-12-01`、`POL-12-02`、`POL-12-03`、`POL-12-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

### 13 常见业务支撑

**垂直能力：** 身份绑定、防护、玩家生命周期、匹配、经济、玩法状态机和重连。

**能力选项族：** 9 个；此主题来自完整设计目录，未实现项继续保留。

#### `BIZ.IDENTITY` · `M/RL`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** session/账号/角色/玩家绑定；在线目录；多端；generation；踢旧；离线生命周期
- **目录原文：** session/账号/角色/玩家绑定、在线目录、多端、generation、踢旧、离线生命周期
- **适用场景/限制：** 
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `BIZ.PROTECTION` · `M/EP`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** IP 限流；账号限流；设备限流；玩家限流；协议限流；并发；报文预算
- **目录原文：** IP 限流、账号限流、设备限流、玩家限流、协议限流、并发、报文预算
- **适用场景/限制：** 这些是访问频率、并发和报文预算；验证码、封禁、异常行为探测和反作弊接口在“风险拦截”中单独选择
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `BIZ.PROTECTION.RISK` · `M/EP`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 验证码；封禁；异常行为探测；反作弊接口
- **目录原文：** 验证码、封禁、异常行为探测、反作弊接口
- **适用场景/限制：** 风险拦截需要定义证据、人工复核和申诉入口；探测结果不能直接等同于反作弊结论
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `BIZ.RECONNECT` · `G/RL`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 无恢复；重进；快照；增量；有限重放；房间席位保留；世界迁移
- **目录原文：** 无恢复、重进、快照、增量、有限重放、房间席位保留、世界迁移
- **适用场景/限制：** 
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `BIZ.PLAYER` · `M/RL`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 注册；建角；选角；资料；加载；保存；登出；删除；合规导出
- **目录原文：** 注册、建角、选角、资料、加载、保存、登出、删除、合规导出
- **适用场景/限制：** 
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`realm`；目标实现=`absent`；生成验收=`generatable`

#### `BIZ.MATCH` · `M/RO`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 房间；组队；匹配；准备；开始；超时；取消；结算；重赛；赛事
- **目录原文：** 房间、组队、匹配、准备、开始、超时、取消、结算、重赛、赛事
- **适用场景/限制：** 
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `BIZ.ECONOMY` · `M/DA`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 背包；货币；邮件；交易；支付；奖励；排行榜；活动
- **目录原文：** 背包、货币、邮件、交易、支付、奖励、排行榜、活动
- **适用场景/限制：** 经济与资产边界；社交、公会和聊天在“社交与聊天”中单独选择
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `BIZ.SOCIAL` · `M/RO`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 好友；私聊；频道聊天；公会；邮件社交；举报与屏蔽
- **目录原文：** 好友、私聊、频道聊天、公会、邮件社交、举报与屏蔽
- **适用场景/限制：** 需要定义社交图、消息留存、举报处理和跨区可见性
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

#### `BIZ.GAMEPLAY` · `M/RO`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 状态机；技能；战斗；AI；掉落；任务；成就；回放；观战
- **目录原文：** 状态机、技能、战斗、AI、掉落、任务、成就、回放、观战
- **适用场景/限制：** 
- **配置字段族：** `features[].kind`、`players.lifecycle`、`players.sessionBinding`、`protection.rules[]`、`rooms.rules`、`matchmaking.rules`、`worlds.spatial`、`economy.operations`、`progression.rulesRef`、`social.channels`、`replays.policy`
- **策略引用：** `POL-13-01`、`POL-13-02`、`POL-13-03`、`POL-13-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

### 14 异常体系

**垂直能力：** 异常分类、跨边界表达、失败动作、公开信息和稳定错误码。

**能力选项族：** 6 个；此主题来自完整设计目录，未实现项继续保留。

#### `ERR.REPRESENTATION` · `M/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** typed Result；业务异常；系统异常；统一 envelope；批量 partial result
- **目录原文：** typed Result、业务异常、系统异常、统一 envelope、批量 partial result
- **适用场景/限制：** 
- **配置字段族：** `errors.codes[]`、`errors.boundaries[]`、`errors.publicDetails`、`errors.retryOwnership`、`errors.cancellation`、`errors.partialResult`、`errors.supervisionPolicyRef`、`errors.reporting`
- **策略引用：** `POL-14-01`、`POL-14-02`、`POL-14-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `ERR.CLASS` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 输入；业务拒绝；认证失败；权限拒绝；协议；资源耗尽；依赖不可用；超时；取消；冲突；未知提交；内部故障；数据损坏
- **目录原文：** 输入、业务拒绝、认证失败、权限拒绝、协议、资源耗尽、依赖不可用、超时、取消、冲突、未知提交、内部故障、数据损坏
- **适用场景/限制：** 错误类别可以同时存在；认证失败和权限拒绝分别处理
- **配置字段族：** `errors.codes[]`、`errors.boundaries[]`、`errors.publicDetails`、`errors.retryOwnership`、`errors.cancellation`、`errors.partialResult`、`errors.supervisionPolicyRef`、`errors.reporting`
- **策略引用：** `POL-14-01`、`POL-14-02`、`POL-14-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `ERR.BOUNDARY` · `R(S)/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 客户端；RPC；任务；持久化；插件；启动；关闭；管理；外部回调
- **目录原文：** 客户端、RPC、任务、持久化、插件、启动、关闭、管理、外部回调
- **适用场景/限制：** 
- **配置字段族：** `errors.codes[]`、`errors.boundaries[]`、`errors.publicDetails`、`errors.retryOwnership`、`errors.cancellation`、`errors.partialResult`、`errors.supervisionPolicyRef`、`errors.reporting`
- **策略引用：** `POL-14-01`、`POL-14-02`、`POL-14-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `ERR.ACTION` · `G/P`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 返回；重试；断路；降级；排队；拒绝；断连；隔离；停止节点；人工对账
- **目录原文：** 返回、重试、断路、降级、排队、拒绝、断连、隔离、停止节点、人工对账
- **适用场景/限制：** 
- **配置字段族：** `errors.codes[]`、`errors.boundaries[]`、`errors.publicDetails`、`errors.retryOwnership`、`errors.cancellation`、`errors.partialResult`、`errors.supervisionPolicyRef`、`errors.reporting`
- **策略引用：** `POL-14-01`、`POL-14-02`、`POL-14-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `ERR.EXPOSURE` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 公开消息；脱敏诊断；内部栈；trace 关联；错误帮助链接
- **目录原文：** 公开消息、脱敏诊断、内部栈、trace 关联、错误帮助链接
- **适用场景/限制：** 可同时定义多个暴露层级；公开信息与内部诊断分离
- **配置字段族：** `errors.codes[]`、`errors.boundaries[]`、`errors.publicDetails`、`errors.retryOwnership`、`errors.cancellation`、`errors.partialResult`、`errors.supervisionPolicyRef`、`errors.reporting`
- **策略引用：** `POL-14-01`、`POL-14-02`、`POL-14-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `ERR.CODE` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 领域段；稳定 code；用户文案键；可重试标志；未知结果标志；版本
- **目录原文：** 领域段、稳定 code、用户文案键、可重试标志、未知结果标志、版本
- **适用场景/限制：** 错误码组成部分可以同时启用；版本变化需要保持旧码可解释
- **配置字段族：** `errors.codes[]`、`errors.boundaries[]`、`errors.publicDetails`、`errors.retryOwnership`、`errors.cancellation`、`errors.partialResult`、`errors.supervisionPolicyRef`、`errors.reporting`
- **策略引用：** `POL-14-01`、`POL-14-02`、`POL-14-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

### 15 日志与业务埋点

**垂直能力：** 日志门面、业务/审计事件、上下文、采集出口、可靠性和保留期限。

**能力选项族：** 8 个；此主题来自完整设计目录，未实现项继续保留。

#### `LOG.FACADE` · `M/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** SLF4J；领域日志门面；结构化事件 API
- **目录原文：** SLF4J、领域日志门面、结构化事件 API
- **适用场景/限制：** 项目选一种主要日志门面；系统日志与业务事件是否双入口由日志事件和出口配置决定
- **配置字段族：** `logging.systemBackend`、`logging.levels`、`events.schemas[]`、`logging.contextFields[]`、`logging.sinks[]`、`logging.queueBudget`、`logging.rotation`、`logging.redaction`、`audit.commitPolicyRef`
- **策略引用：** `POL-15-01`、`POL-15-02`、`POL-15-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `LOG.BACKEND` · `S/DU`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** Logback；Log4j2；JUL
- **目录原文：** Logback、Log4j2、JUL
- **适用场景/限制：** 每个部署单元选一种日志后端；stdout、文件和异步队列属于后端配置与日志出口，不在后端选择里重复
- **配置字段族：** `logging.systemBackend`、`logging.levels`、`events.schemas[]`、`logging.contextFields[]`、`logging.sinks[]`、`logging.queueBudget`、`logging.rotation`、`logging.redaction`、`audit.commitPolicyRef`
- **策略引用：** `POL-15-01`、`POL-15-02`、`POL-15-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `LOG.EVENT` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 业务事件；玩家行为；经济；战斗；性能；错误；安全；审计；变更
- **目录原文：** 业务事件、玩家行为、经济、战斗、性能、错误、安全、审计、变更
- **适用场景/限制：** 事件类别可以同时启用；每类需要定义 schema、保留和出口
- **配置字段族：** `logging.systemBackend`、`logging.levels`、`events.schemas[]`、`logging.contextFields[]`、`logging.sinks[]`、`logging.queueBudget`、`logging.rotation`、`logging.redaction`、`audit.commitPolicyRef`
- **策略引用：** `POL-15-01`、`POL-15-02`、`POL-15-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `LOG.SINK` · `M/ENV`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 本地文件；stdout collector；OTel；Fluent Bit/Vector；Kafka；对象存储；分析仓库
- **目录原文：** 本地文件、stdout collector、OTel、Fluent Bit/Vector、Kafka、对象存储、分析仓库
- **适用场景/限制：** 可以同时配置多个日志出口；每个出口定义自己的可靠性、保留和脱敏策略
- **配置字段族：** `logging.systemBackend`、`logging.levels`、`events.schemas[]`、`logging.contextFields[]`、`logging.sinks[]`、`logging.queueBudget`、`logging.rotation`、`logging.redaction`、`audit.commitPolicyRef`
- **策略引用：** `POL-15-01`、`POL-15-02`、`POL-15-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `LOG.DURABILITY` · `G/DA`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 可丢调试；有限采样；可靠队列；耐久审计后执行；磁盘缓冲；阻塞拒绝
- **目录原文：** 可丢调试、有限采样、可靠队列、耐久审计后执行、磁盘缓冲、阻塞拒绝
- **适用场景/限制：** 
- **配置字段族：** `logging.systemBackend`、`logging.levels`、`events.schemas[]`、`logging.contextFields[]`、`logging.sinks[]`、`logging.queueBudget`、`logging.rotation`、`logging.redaction`、`audit.commitPolicyRef`
- **策略引用：** `POL-15-01`、`POL-15-02`、`POL-15-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`dataDomain`；目标实现=`absent`；生成验收=`generatable`

#### `LOG.CONTEXT` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** service/instance/region/realm；trace；request；player/account（脱敏）；任务/协议
- **目录原文：** service/instance/region/realm、trace、request、player/account（脱敏）、任务/协议
- **适用场景/限制：** 
- **配置字段族：** `logging.systemBackend`、`logging.levels`、`events.schemas[]`、`logging.contextFields[]`、`logging.sinks[]`、`logging.queueBudget`、`logging.rotation`、`logging.redaction`、`audit.commitPolicyRef`
- **策略引用：** `POL-15-01`、`POL-15-02`、`POL-15-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `LOG.RETENTION` · `M/ENV`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 按时间；按大小；按事件
- **目录原文：** 按时间、按大小、按事件
- **适用场景/限制：** 这些是保留触发条件；冷热分层、删除、合规保留和访问审计在“日志到期处理”中多选。删除和合规保留冲突时需要明确优先级
- **配置字段族：** `logging.systemBackend`、`logging.levels`、`events.schemas[]`、`logging.contextFields[]`、`logging.sinks[]`、`logging.queueBudget`、`logging.rotation`、`logging.redaction`、`audit.commitPolicyRef`
- **策略引用：** `POL-15-01`、`POL-15-02`、`POL-15-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `LOG.RETENTION.ACTION` · `M/ENV`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 冷热分层；删除；合规保留；访问审计
- **目录原文：** 冷热分层、删除、合规保留、访问审计
- **适用场景/限制：** 到期动作可以组合；合规保留优先于普通删除，访问审计需要记录查询者和用途
- **配置字段族：** `logging.systemBackend`、`logging.levels`、`events.schemas[]`、`logging.contextFields[]`、`logging.sinks[]`、`logging.queueBudget`、`logging.rotation`、`logging.redaction`、`audit.commitPolicyRef`
- **策略引用：** `POL-15-01`、`POL-15-02`、`POL-15-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

### 16 系统监控

**垂直能力：** 指标、追踪、健康探针、告警、诊断信息和服务目标。

**能力选项族：** 10 个；此主题来自完整设计目录，未实现项继续保留。

#### `OBS.METRIC` · `R(M)/DU`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** Prometheus/Micrometer；OTel metrics；JMX
- **目录原文：** Prometheus/Micrometer、OTel metrics、JMX
- **适用场景/限制：** 每个部署单元选一种主要指标实现；运行时、业务和队列覆盖在“指标覆盖”中多选
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.METRIC.SCOPE` · `R(M)/DU`

- **候选语义：** 预算 / 目标维度（`dimension`）
- **候选选项：** 运行时/JVM；业务/玩法；队列/池/数据
- **目录原文：** 运行时/JVM、业务/玩法、队列/池/数据
- **适用场景/限制：** 覆盖范围可以组合；标签必须保持低基数，玩家 ID 不作为常规指标标签
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.TRACE` · `R(M)/DU`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 手动 span；库集成；agent
- **目录原文：** 手动 span、库集成、agent
- **适用场景/限制：** 每个部署单元选一种主要埋点方式；导出、采样和跨组件关联在“追踪导出与采样”中多选
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.TRACE.EXPORT` · `R(M)/DU`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** OTLP；头部采样；尾采样；跨 RPC/DB/MQ 关联
- **目录原文：** OTLP、头部采样、尾采样、跨 RPC/DB/MQ 关联
- **适用场景/限制：** 导出和采样可以组合；采样预算和跨组件关联需要和日志、指标使用同一 trace ID
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.HEALTH` · `M/DU`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** liveness；readiness；startup
- **目录原文：** liveness、readiness、startup
- **适用场景/限制：** 每个部署单元选择需要暴露的健康探针；依赖、排空、维护和容量检查在“运行状态检查”中多选
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.HEALTH.OPERATIONAL` · `M/DU`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 依赖健康；排空；维护；容量；配置版本
- **目录原文：** 依赖健康、排空、维护、容量、配置版本
- **适用场景/限制：** 这些检查可以组合；可恢复依赖失败不应自动反复杀进程
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.ALERT` · `R(M)/ENV`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 阈值；错误率；延迟；积压；资源；业务异常
- **目录原文：** 阈值、错误率、延迟、积压、资源、业务异常
- **适用场景/限制：** 这些是告警信号；恢复通知、抑制和合并策略在“告警行为”中多选
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.ALERT.BEHAVIOR` · `R(M)/ENV`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 恢复通知；抑制；合并
- **目录原文：** 恢复通知、抑制、合并
- **适用场景/限制：** 告警行为可以组合；恢复通知和抑制规则需要定义作用窗口和升级路径
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.DIAG` · `M/ENV`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** JFR；线程 dump；堆 dump；慢任务；火焰图；请求采样；运行画像
- **目录原文：** JFR、线程 dump、堆 dump、慢任务、火焰图、请求采样、运行画像
- **适用场景/限制：** 
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `OBS.SLO` · `M/ENV`

- **候选语义：** 预算 / 目标维度（`dimension`）
- **候选选项：** 延迟；成功率；在线人数；结算时限；数据保存目标
- **目录原文：** 延迟、成功率、在线人数、结算时限、数据保存目标
- **适用场景/限制：** 可同时定义多个服务目标；仅在有负载证据后确认具体阈值
- **配置字段族：** `observability.metrics`、`observability.labels`、`observability.traces`、`health.checks[]`、`health.dependencyPolicy`、`alerts.rules[]`、`diagnostics.permissions`、`serviceObjectives[]`
- **策略引用：** `POL-16-01`、`POL-16-02`、`POL-16-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

### 17 对外第三方接口

**垂直能力：** GM、BI、支付、平台、Webhook、秘密引用和外部副作用幂等。

**能力选项族：** 10 个；此主题来自完整设计目录，未实现项继续保留。

#### `EXT.GM` · `R(M)/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 独立 GM；同进程管理端点；内部 RPC；CLI
- **目录原文：** 独立 GM、同进程管理端点、内部 RPC、CLI
- **适用场景/限制：** 每个管理入口选一种通道；审批流、dry-run、RBAC 和 IP 白名单在“GM 访问控制”中单独选择
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `EXT.GM.CONTROL` · `M/EP`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 审批流；dry-run；RBAC；IP 白名单
- **目录原文：** 审批流、dry-run、RBAC、IP 白名单
- **适用场景/限制：** 这些控制适用于所有 GM 入口；高风险操作需要审批和审计，dry-run 不能替代真实权限校验
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `ADMIN.ACCOUNT.CAPABILITY` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 游客升级；账号找回；账号合并；家庭组；组织成员；封禁；申诉；账号注销；数据导出
- **目录原文：** 游客升级、账号找回、账号合并、家庭组、组织成员、封禁、申诉、账号注销、数据导出
- **适用场景/限制：** 这些是 GM 后台的账号运营能力，不是玩家登录方式。可同时启用多项；每项需定义触发条件、所有权证明、审批/审计和数据生命周期
- **配置字段族：** `integrations[].authorization`、`integrations[].credentials`、`integrations[].delivery`、`auth.accounts.linkPolicyRef`、`protection.rules[]`、`audit.commitPolicyRef`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `EXT.BI` · `R(S)/LK`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 事件流；HTTP；批文件；数据仓库；对象存储；实时分析；离线分析
- **目录原文：** 事件流、HTTP、批文件、数据仓库、对象存储、实时分析、离线分析
- **适用场景/限制：** 
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `EXT.PAY` · `R(M)/LK`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 渠道回调；主动查询；补单；对账；退款；订单状态机
- **目录原文：** 渠道回调、主动查询、补单、对账、退款、订单状态机
- **适用场景/限制：** 同一个支付渠道可以同时启用回调、查询、补单、对账和退款；订单状态机是共同契约
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `EXT.PLATFORM` · `R(M)/LK`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 登录；成就；排行榜；社交；推送；应用商店；主机服务
- **目录原文：** 登录、成就、排行榜、社交、推送、应用商店、主机服务
- **适用场景/限制：** 同一个平台可以同时提供多种能力；每项能力仍需单独的凭证、授权和失败边界
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `EXT.WEBHOOK` · `R(S)/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 入站订阅；出站通知
- **目录原文：** 入站订阅、出站通知
- **适用场景/限制：** 每个 Webhook 端点选一个方向；签名、时间窗、重试和死信在“Webhook 校验与投递”中单独选择
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `EXT.WEBHOOK.DELIVERY` · `M/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 签名；时间窗；重试；死信
- **目录原文：** 签名、时间窗、重试、死信
- **适用场景/限制：** 入站和出站可以配置不同的校验与投递策略；死信需要人工重放入口和保留期
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

#### `EXT.SECRET` · `R(S)/ENV`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 环境变量；文件引用；密钥服务；证书文件
- **目录原文：** 环境变量、文件引用、密钥服务、证书文件
- **适用场景/限制：** 轮换、最小权限和访问审计在通用“密钥治理”中定义；外部接口只选来源
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `EXT.IDEMPOTENCY` · `M/LK`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** request key；订单号；事件 ID；去重表；状态查询；人工补偿
- **目录原文：** request key、订单号、事件 ID、去重表、状态查询、人工补偿
- **适用场景/限制：** 可同时使用多种幂等手段；需要定义键作用域、保留期和未知结果查询
- **配置字段族：** `integrations[].direction`、`integrations[].contractRef`、`integrations[].credentials`、`integrations[].authorization`、`integrations[].quota`、`integrations[].requestBudget`、`integrations[].webhookValidation`、`payments.orderLifecycle`、`integrations[].delivery`
- **策略引用：** `POL-17-01`、`POL-17-02`、`POL-17-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`link`；目标实现=`absent`；生成验收=`generatable`

### 18 默认参数

**垂直能力：** 默认值、类型/单位、继承来源、覆盖权限、环境作用域和总预算。

**能力选项族：** 10 个；此主题来自完整设计目录，未实现项继续保留。

#### `DEF.PROJECT` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** Java 21；Maven Wrapper；包名 com.example.game
- **目录原文：** Java 21、Maven Wrapper、包名 com.example.game
- **适用场景/限制：** 工程名和输出目录必填；这些是建议默认项，实际值在配置页确认
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.ENDPOINT` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** 监听地址 127.0.0.1；API 8080；TCP 7000；WS 7001；KCP 7002；admin 9000；metrics 9090
- **目录原文：** 监听地址 127.0.0.1、API 8080、TCP 7000、WS 7001、KCP 7002、admin 9000、metrics 9090
- **适用场景/限制：** 仅生成已选端点；按地址族和传输检查冲突
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.AUTH` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** 会话 15min；票据 30s；握手 5s；心跳间隔 10s；心跳超时 30s；重连 60s
- **目录原文：** 会话 15min、票据 30s、握手 5s、心跳间隔 10s、心跳超时 30s、重连 60s
- **适用场景/限制：** 仅在对应能力启用；撤销与多端另配
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.FLOW` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** 1000 连接；32 在途；64KiB 消息；出站队列 256 条；出站字节 1MiB
- **目录原文：** 1000 连接、32 在途、64KiB 消息、出站队列 256 条、出站字节 1MiB
- **适用场景/限制：** 保护起点，不是容量证明；总字节预算必须校验
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.RPC` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** deadline 3s；连接 1s；关闭重试；幂等时最多 3 次；每目标在途 128
- **目录原文：** deadline 3s、连接 1s、关闭重试、幂等时最多 3 次、每目标在途 128
- **适用场景/限制：** 预算不能超过总期限；单层重试
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.EXEC` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** lane 1–4；队列 1024；阻塞 IO 核心 8；阻塞 IO 最大 64；虚拟线程关闭
- **目录原文：** lane 1–4、队列 1024、阻塞 IO 核心 8、阻塞 IO 最大 64、虚拟线程关闭
- **适用场景/限制：** 由模型和 CPU/连接预算推导
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.DATA` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** SQL 连接 8；普通查询 2s；本地缓存 10000 条；本地缓存 TTL 300s；保存 5s
- **目录原文：** SQL 连接 8、普通查询 2s、本地缓存 10000 条、本地缓存 TTL 300s、保存 5s
- **适用场景/限制：** 每数据域确认；关键资产不能默认 write-behind
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.SCHED` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** 触发线程 1；禁止重叠；优雅关闭 10s
- **目录原文：** 触发线程 1、禁止重叠、优雅关闭 10s
- **适用场景/限制：** 结算任务必须持久/幂等
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.OBS` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** INFO；结构化控制台；指标 15s；local 全采样
- **目录原文：** INFO、结构化控制台、指标 15s、local 全采样
- **适用场景/限制：** 敏感脱敏；无 exporter 不生成假配置
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEF.SECURITY` · `M/ENV`

- **候选语义：** 建议默认值（`value`）
- **候选选项：** GM 关闭；热更关闭；远程调试关闭
- **目录原文：** GM 关闭、热更关闭、远程调试关闭
- **适用场景/限制：** 开启必须有身份、授权、审计和关闭策略
- **配置字段族：** `profiles[].id`、`profiles[].assignments`、`profiles[].conflicts`、`environmentOverrides[]`、`derivedValues[].formula`、`resolvedValues[].provenance`、`budgets.sizingInputs`、`budgets.validation`
- **策略引用：** `DEF-P01`、`DEF-P02`、`DEF-P03`、`DEF-P04`、`DEF-P05`、`DEF-P06`、`DEF-P07`、`POL-18-01`、`POL-18-02`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

### 19 项目构建组织

**垂直能力：** Java 工程容器、构建系统、模块依赖、进程入口、质量门禁和文件所有权。

**能力选项族：** 9 个；此主题来自完整设计目录，未实现项继续保留。

#### `BUILD.SYSTEM` · `S/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** Maven；Gradle
- **目录原文：** Maven、Gradle
- **适用场景/限制：** 构建工具单选；Wrapper、离线镜像和依赖锁定在“构建可复现性”中单独选择
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.containers[]`、`build.modules[]`、`build.repositories[]`、`build.dependencies[]`、`build.generators[]`、`build.packaging`、`build.fileOwnership[]`、`build.qualityGates[]`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `BUILD.REPRODUCIBILITY` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** Wrapper；离线镜像；依赖锁定；可重复构建
- **目录原文：** Wrapper、离线镜像、依赖锁定、可重复构建
- **适用场景/限制：** 可同时启用多项可复现措施；需要记录工具版本、仓库和校验摘要
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.repositories[]`、`build.dependencies[]`、`build.packaging`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `BUILD.WEB` · `S/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 无 HTTP；Servlet；Spring MVC；WebFlux；Netty HTTP
- **目录原文：** 无 HTTP、Servlet、Spring MVC、WebFlux、Netty HTTP
- **适用场景/限制：** 项目选一种 Web 运行时；独立管理服务属于 GM/运营入口，不在 Web 层重复选择
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.containers[]`、`build.modules[]`、`build.repositories[]`、`build.dependencies[]`、`build.generators[]`、`build.packaging`、`build.fileOwnership[]`、`build.qualityGates[]`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

#### `BUILD.CONTAINER` · `S/DU`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 原生 Java 显式组合；Spring Context；Spring Boot；Micronaut；Quarkus
- **目录原文：** 原生 Java 显式组合、Spring Context、Spring Boot、Micronaut、Quarkus
- **适用场景/限制：** 是否包含 Web 容器在“Web 层”独立决定；容器选择不代表 Web 运行时已启用
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.containers[]`、`build.modules[]`、`build.repositories[]`、`build.dependencies[]`、`build.generators[]`、`build.packaging`、`build.fileOwnership[]`、`build.qualityGates[]`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `BUILD.MODULE` · `S/P`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单模块分包；多模块契约/业务/适配/启动；按服务独立工程；共享 BOM
- **目录原文：** 单模块分包、多模块契约/业务/适配/启动、按服务独立工程、共享 BOM
- **适用场景/限制：** 项目选一种主要模块结构；模块划分、依赖方向和构建边界仍需逐项确认
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.containers[]`、`build.modules[]`、`build.repositories[]`、`build.dependencies[]`、`build.generators[]`、`build.packaging`、`build.fileOwnership[]`、`build.qualityGates[]`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `BUILD.DEPENDENCY` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** Maven Central；私服；随工程源码；锁定摘要；许可证清单；SBOM
- **目录原文：** Maven Central、私服、随工程源码、锁定摘要、许可证清单、SBOM
- **适用场景/限制：** 仓库来源和供应链证据可以同时启用；需要记录解析范围和许可证来源
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.containers[]`、`build.modules[]`、`build.repositories[]`、`build.dependencies[]`、`build.generators[]`、`build.packaging`、`build.fileOwnership[]`、`build.qualityGates[]`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `BUILD.PROCESS` · `R(S)/DU`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 单 main；多入口；每职责进程；sidecar；测试替身进程
- **目录原文：** 单 main、多入口、每职责进程、sidecar、测试替身进程
- **适用场景/限制：** 
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.containers[]`、`build.modules[]`、`build.repositories[]`、`build.dependencies[]`、`build.generators[]`、`build.packaging`、`build.fileOwnership[]`、`build.qualityGates[]`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`deployment`；目标实现=`absent`；生成验收=`generatable`

#### `BUILD.QUALITY` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** JUnit；Checkstyle；PMD；SpotBugs；JaCoCo；依赖检查；格式化；JMH
- **目录原文：** JUnit、Checkstyle、PMD、SpotBugs、JaCoCo、依赖检查、格式化、JMH
- **适用场景/限制：** 
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.containers[]`、`build.modules[]`、`build.repositories[]`、`build.dependencies[]`、`build.generators[]`、`build.packaging`、`build.fileOwnership[]`、`build.qualityGates[]`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `BUILD.OWNERSHIP` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 生成文件；用户文件；模板文件；手写区域；合并标记；冲突保护
- **目录原文：** 生成文件、用户文件、模板文件、手写区域、合并标记、冲突保护
- **适用场景/限制：** 可同时声明多类文件所有权；合并标记和冲突保护需要覆盖重生成流程
- **配置字段族：** `project.coordinates`、`build.toolchain`、`build.containers[]`、`build.modules[]`、`build.repositories[]`、`build.dependencies[]`、`build.generators[]`、`build.packaging`、`build.fileOwnership[]`、`build.qualityGates[]`
- **策略引用：** `BUILD-P01`、`BUILD-P02`、`BUILD-P03`、`BUILD-P04`、`BUILD-P05`、`BUILD-P06`、`BUILD-P07`、`POL-19-01`、`POL-19-02`、`POL-19-03`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

### 20 测试、模拟与开发支持

**垂直能力：** 协议客户端、测试级别、依赖替身、故障注入、性能/确定性和交付证据。

**能力选项族：** 9 个；此主题来自完整设计目录，未实现项继续保留。

#### `TEST.CLIENT` · `M/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** CLI；脚本；机器人；浏览器；移动/主机替身；协议回放
- **目录原文：** CLI、脚本、机器人、浏览器、移动/主机替身、协议回放
- **适用场景/限制：** 
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `TEST.LEVEL` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 单元；组件；协议契约；集成；端到端；场景；回归；性能；长稳；恢复
- **目录原文：** 单元、组件、协议契约、集成、端到端、场景、回归、性能、长稳、恢复
- **适用场景/限制：** 
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `TEST.DEPENDENCY` · `M/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** fake；mock；stub；Testcontainers；Docker；本地受控服务；共享测试环境
- **目录原文：** fake、mock、stub、Testcontainers、Docker、本地受控服务、共享测试环境
- **适用场景/限制：** 
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `TEST.FAULT` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 延迟；断连；超时；重复；乱序；丢包；数据库故障；进程退出；磁盘满
- **目录原文：** 延迟、断连、超时、重复、乱序、丢包、数据库故障、进程退出、磁盘满
- **适用场景/限制：** 
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `TEST.PERF` · `M/P`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 微基准；协议吞吐；并发机器人；长稳
- **目录原文：** 微基准、协议吞吐、并发机器人、长稳
- **适用场景/限制：** 这些是性能测试类型；p95/p99、内存、队列和 GC 等指标在“性能指标”中多选
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `TEST.PERF.METRIC` · `M/P`

- **候选语义：** 预算 / 目标维度（`dimension`）
- **候选选项：** p95/p99；内存；队列；GC
- **目录原文：** p95/p99、内存、队列、GC
- **适用场景/限制：** 性能指标可以组合；结果必须记录环境、预热、负载和错误率
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `TEST.DETERMINISM` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 假时钟；固定随机；单步 Tick；事件记录/回放；快照比较
- **目录原文：** 假时钟、固定随机、单步 Tick、事件记录/回放、快照比较
- **适用场景/限制：** 
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `TEST.DELIVERY` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** smoke；自检；失败复现包；启动指南；命令退出码；未执行清单
- **目录原文：** smoke、自检、失败复现包、启动指南、命令退出码、未执行清单
- **适用场景/限制：** 
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `TEST.CONSOLE` · `R(S)/EP`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** stdin；CLI；独立调试服务；管理端点；受控命令 DSL
- **目录原文：** stdin、CLI、独立调试服务、管理端点、受控命令 DSL
- **适用场景/限制：** 每个调试入口选一种主要通道；补全、权限和审计在入口配置中定义
- **配置字段族：** `verification.scenarios[]`、`verification.environmentRef`、`verification.clockAndSeed`、`verification.clients[]`、`verification.faults[]`、`verification.load`、`verification.oracles[]`、`verification.artifacts`、`debugConsole`、`verification.cleanup`
- **策略引用：** `POL-20-01`、`POL-20-02`、`POL-20-03`、`TEST-P01`、`TEST-P02`、`TEST-P03`、`TEST-P04`、`TEST-P05`、`TEST-P06`、`TEST-P07`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`endpoint`；目标实现=`absent`；生成验收=`generatable`

### 21 补充候选

**垂直能力：** 工具项目元数据、资源目录、ID/秘密、部署/恢复和生成生命周期等补充维度。

**能力选项族：** 13 个；此主题来自完整设计目录，未实现项继续保留。

#### `TOOL.PROJECT` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 蓝图；草稿；导入导出；目录版本；离线目录；决策记录；变更历史
- **目录原文：** 蓝图、草稿、导入导出、目录版本、离线目录、决策记录、变更历史
- **适用场景/限制：** 
- **配置字段族：** `deploymentTargets[]`、`releasePlans[]`、`recoveryPlans[]`、`idNamespaces[]`、`secrets.sources[]`、`blueprint.catalogVersion`、`blueprint.requirementRefs[]`、`resources.sources[]`、`generation.output`、`generation.tasks[]`、`generation.processes[]`、`customCapabilities[]`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `RESOURCE.SOURCE` · `R(S)/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 内置素材；本地素材；远程素材
- **目录原文：** 内置素材、本地素材、远程素材
- **适用场景/限制：** 每种资源来源单独声明版本、摘要和许可；远程来源只保存引用，不下载内容
- **配置字段族：** `resources.sources[]`、`resources.version`、`resources.digest`、`resources.license`、`resources.adapter`、`resources.extensionPackages[]`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `RESOURCE.CATALOG` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** schema；摘要；版本；许可；适配器；扩展包
- **目录原文：** schema、摘要、版本、许可、适配器、扩展包
- **适用场景/限制：** 资源目录治理项可以同时启用；来源在“资源来源”中单独选择
- **配置字段族：** `resources.sources[]`、`resources.version`、`resources.digest`、`resources.license`、`resources.adapter`、`resources.extensionPackages[]`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `IDENTIFIER.SUBJECT` · `M/P`

- **候选语义：** 预算 / 目标维度（`dimension`）
- **候选选项：** 账号 ID；玩家 ID；角色 ID；会话 ID；服务器 ID；房间 ID；订单 ID；事件 ID
- **目录原文：** 账号 ID、玩家 ID、角色 ID、会话 ID、服务器 ID、房间 ID、订单 ID、事件 ID
- **适用场景/限制：** 可同时声明多个 ID 对象；每个对象需要独立命名空间和唯一性范围
- **配置字段族：** `idNamespaces[].subject`、`idNamespaces[].format`、`idNamespaces[].clock`、`idNamespaces[].timeZone`、`idNamespaces[].seed`、`idNamespaces[].prefix`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `IDENTIFIER.MODE` · `S/P`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 雪花；UUID；数据库序列；租户前缀
- **目录原文：** 雪花、UUID、数据库序列、租户前缀
- **适用场景/限制：** 每个 ID 命名空间只选一种主要格式；组合格式需要说明前缀和后缀
- **配置字段族：** `idNamespaces[].subject`、`idNamespaces[].format`、`idNamespaces[].clock`、`idNamespaces[].timeZone`、`idNamespaces[].seed`、`idNamespaces[].prefix`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `IDENTIFIER.DETERMINISM` · `M/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 时钟；时区；随机种子
- **目录原文：** 时钟、时区、随机种子
- **适用场景/限制：** 可同时声明多个确定性输入；需要记录回放和迁移时的取值
- **配置字段族：** `idNamespaces[].subject`、`idNamespaces[].format`、`idNamespaces[].clock`、`idNamespaces[].timeZone`、`idNamespaces[].seed`、`idNamespaces[].prefix`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `SECRET.MODE` · `R(S)/ENV`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 环境变量；文件引用；密钥服务；证书文件
- **目录原文：** 环境变量、文件引用、密钥服务、证书文件
- **适用场景/限制：** 每个环境只选一种主要密钥来源；具体密钥值不写入蓝图
- **配置字段族：** `secrets.sources[]`、`secrets.rotation`、`secrets.redaction`、`secrets.minimumPrivilege`、`secrets.auditPolicyRef`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `SECRET.GOVERNANCE` · `M/ENV`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 证书轮换；脱敏；最小权限；访问审计
- **目录原文：** 证书轮换、脱敏、最小权限、访问审计
- **适用场景/限制：** 治理项可以同时启用；轮换和审计需要绑定到具体来源
- **配置字段族：** `secrets.sources[]`、`secrets.rotation`、`secrets.redaction`、`secrets.minimumPrivilege`、`secrets.auditPolicyRef`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEPLOY.MODE` · `R(S)/ENV`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 本地进程；Compose；容器；Kubernetes；VM；托管服务
- **目录原文：** 本地进程、Compose、容器、Kubernetes、VM、托管服务
- **适用场景/限制：** 每个环境选择部署目标；发布策略在“发布策略”中单独选择
- **配置字段族：** `deploymentTargets[].kind`、`deploymentTargets[].environmentRef`、`deploymentTargets[].replicas`、`releasePlans[].strategy`、`releasePlans[].rollback`、`recoveryPlans[]`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `DEPLOY.STRATEGY` · `S/ENV`

- **候选语义：** 方案选择（`strategy`）
- **候选选项：** 一次性替换；滚动更新；蓝绿切换；金丝雀发布
- **目录原文：** 一次性替换、滚动更新、蓝绿切换、金丝雀发布
- **适用场景/限制：** 每个发布计划只选一种主要策略；回滚动作单独定义
- **配置字段族：** `deploymentTargets[].kind`、`deploymentTargets[].environmentRef`、`releasePlans[].strategy`、`releasePlans[].rollback`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `RECOVERY.MODE` · `G/ENV`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 检查点；备份；快照；重放；租约/fencing；合服；迁服；schema 升级；演练
- **目录原文：** 检查点、备份、快照、重放、租约/fencing、合服、迁服、schema 升级、演练
- **适用场景/限制：** 
- **配置字段族：** `deploymentTargets[]`、`releasePlans[]`、`recoveryPlans[]`、`idNamespaces[]`、`secrets.sources[]`、`blueprint.catalogVersion`、`blueprint.requirementRefs[]`、`resources.sources[]`、`generation.output`、`generation.tasks[]`、`generation.processes[]`、`customCapabilities[]`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`environment`；目标实现=`absent`；生成验收=`generatable`

#### `GEN.LIFECYCLE` · `G/P`

- **候选语义：** 能力 / 职责项（`capability`）
- **候选选项：** 预览；staging；事务写入；重生成；用户文件保护；冲突；回滚；清理
- **目录原文：** 预览、staging、事务写入、重生成、用户文件保护、冲突、回滚、清理
- **适用场景/限制：** 
- **配置字段族：** `deploymentTargets[]`、`releasePlans[]`、`recoveryPlans[]`、`idNamespaces[]`、`secrets.sources[]`、`blueprint.catalogVersion`、`blueprint.requirementRefs[]`、`resources.sources[]`、`generation.output`、`generation.tasks[]`、`generation.processes[]`、`customCapabilities[]`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`project`；目标实现=`absent`；生成验收=`generatable`

#### `GAME.RULES` · `R(M)/RO`

- **候选语义：** 候选实现（`implementation`）
- **候选选项：** 状态机；规则 DSL；脚本；玩法配方
- **目录原文：** 状态机、规则 DSL、脚本、玩法配方
- **适用场景/限制：** 需求→验收追踪和扩展点在组合审查中维护，不是玩法规则表达方式
- **配置字段族：** `deploymentTargets[]`、`releasePlans[]`、`recoveryPlans[]`、`idNamespaces[]`、`secrets.sources[]`、`blueprint.catalogVersion`、`blueprint.requirementRefs[]`、`resources.sources[]`、`generation.output`、`generation.tasks[]`、`generation.processes[]`、`customCapabilities[]`
- **策略引用：** `EXT21-P01`、`EXT21-P02`、`EXT21-P03`、`EXT21-P04`、`EXT21-P05`、`EXT21-P06`、`EXT21-P07`、`POL-21-01`、`POL-21-02`、`POL-21-03`、`POL-21-04`
- **组合关系：** requires=无目录内显式关系；excludes=无目录内显式关系；implies=无目录内显式关系
- **来源：** `docs/prototype/options/catalog-complete.zh-CN.md`；作用域=`role`；目标实现=`absent`；生成验收=`generatable`

### 22 未命名扩展槽

**垂直能力：** 保留给未来经用户命名的主题；不放置默认候选或占位 provider。

**能力选项族：** 0 个；此主题来自完整设计目录，未实现项继续保留。

此项保持未命名和空白，直到用户明确增加主题；不生成空功能模块。

## 四个完整组合样例

来源文档还给出四套按 01–21 每项逐行对照的方案：离线成长 API、回合房间、实时权威对局、常驻世界 + 副本。逐项映射保留在 [`solution-recipes.zh-CN.md`](../../../docs/prototype/options/solution-recipes.zh-CN.md#四个可审查的完整组合)，未把这四套样例扩展为新的默认配方。

## 设计资料和规则来源

- [`docs/prototype/options/catalog-complete.zh-CN.md`](../../../docs/prototype/options/catalog-complete.zh-CN.md)
- [`docs/prototype/options/composition-rules.zh-CN.md`](../../../docs/prototype/options/composition-rules.zh-CN.md)
- [`docs/prototype/options/configuration-dictionary.zh-CN.md`](../../../docs/prototype/options/configuration-dictionary.zh-CN.md)
- [`docs/prototype/options/policy-decisions.zh-CN.md`](../../../docs/prototype/options/policy-decisions.zh-CN.md)
- [`docs/prototype/options/solution-recipes.zh-CN.md`](../../../docs/prototype/options/solution-recipes.zh-CN.md)
- [`docs/prototype/options/scenarios.zh-CN.md`](../../../docs/prototype/options/scenarios.zh-CN.md)
- [`docs/prototype/options/defaults.zh-CN.md`](../../../docs/prototype/options/defaults.zh-CN.md)
- [`docs/prototype/options/tool-contracts.zh-CN.md`](../../../docs/prototype/options/tool-contracts.zh-CN.md)
