# 目录候选语义核对与拆分

适用版本：`prototype-builder` 未发布工作区变更（目录版本 `2026.10.21.1` → `2026.10.21.3`，目录 schema 从 `1.2.0` 提升为 `1.3.0`）。

## 变更原因

账号模型修复暴露出一组同类问题：候选把“实现选择”“建议值”“预算维度”“流程节点”和“适用边界”混在一起，导致用户无法判断一个标签是单选、多选、顺序关系还是参数建议。本次按同一标准核对全部目录：

- `；` 后的文字不再被拆成候选；适用边界进入 `scenarioSpecification`，并在候选区直接显示。
- 一个候选只表达一个可判断的选择；复合选项拆成独立选项族。
- 单选项不再承载整张清单；可组合维度改用多选。
- 选项增加显式 `candidateKind`：实现、能力/职责、策略、流程节点、建议默认值、预算/目标维度。选择关系只回答“能选几个”，候选语义回答“选的是什么”。
- 流程节点按目录顺序保存和展示，不再按字符排序；候选区显示步骤序号。
- 候选区按语义显示“候选实现”“能力 / 职责项”“方案选择”“流程节点”“建议默认值”“预算 / 目标维度”。

## 新增选项族

目录从 153 个选项族增至 162 个：

| 新 ID | 关系/作用域 | 用途 |
| --- | --- | --- |
| `PROTO.GEN.TARGET` | `M/P` | 选择 Java、C#、Dart、TypeScript、Go、Rust 生成目标 |
| `CFG.CSV.PARSER` | `M/DA` | 选择自定义分隔符、引号、BOM、多行单元格等解析能力 |
| `BIZ.SOCIAL` | `M/RO` | 好友、私聊、频道、公会、邮件社交、举报与屏蔽 |
| `BUILD.REPRODUCIBILITY` | `M/P` | Wrapper、离线镜像、依赖锁定、可重复构建 |
| `RESOURCE.SOURCE` | `R(S)/P` | 内置素材、本地素材、远程素材 |
| `SECRET.GOVERNANCE` | `M/ENV` | 证书轮换、脱敏、最小权限、访问审计 |
| `DEPLOY.STRATEGY` | `S/ENV` | 一次性替换、滚动、蓝绿、金丝雀 |
| `IDENTIFIER.SUBJECT` | `M/P` | 账号、玩家、角色、会话、服务器、房间、订单、事件 ID |
| `IDENTIFIER.DETERMINISM` | `M/P` | 时钟、时区、随机种子 |

第二轮继续把单选项和多选项中的独立决策拆开：

| 新 ID | 关系/作用域 | 用途 |
| --- | --- | --- |
| `AUTH.BALANCE.SCOPE` | `M/LK` | 登录路由的区域、延迟、owner 和租户范围 |
| `AUTH.REPEAT.LIMIT` | `M/RL` | 多端共存时的设备/渠道在线额度 |
| `AUTH.ADMISSION.CONTROL` | `M/EP` | 封禁、维护准入、区域名单、风险评分、强制下线 |
| `REALM.REGION.ISOLATION` | `R(M)/RL` | 延迟、合规和租户隔离要求 |
| `REALM.CHANNEL.PARTITION` | `R(M)/RL` | 地图、场景、兴趣区域、实例池分片 |
| `REALM.MATCH.INSTANCE` | `R(M)/RO` | 专用对局实例、临时副本、赛事实例 |
| `REALM.STATE.REPLICATION` | `R(M)/DA` | 世界分片、复制、快照 |
| `REALM.CROSS` | `M/RL` | 跨服活动、临时跨服 |
| `ROLE.SCALE.DIMENSION` | `M/RO` | 按区服、房间、热点、队伍亲和扩容 |
| `CONN.FLOW.OVERFLOW` | `M/EP` | 丢弃、合并、断开、优先级 |
| `EXEC.CANCEL` | `S/LK` | 可中断/不可中断取消 |
| `BIZ.PROTECTION.RISK` | `M/EP` | 验证码、封禁、异常行为探测、反作弊接口 |
| `LOG.RETENTION.ACTION` | `M/ENV` | 冷热分层、删除、合规保留、访问审计 |
| `EXT.GM.CONTROL` | `M/EP` | 审批流、dry-run、RBAC、IP 白名单 |
| `EXT.WEBHOOK.DELIVERY` | `M/LK` | 签名、时间窗、重试、死信 |
| `OBS.METRIC.SCOPE` | `R(M)/DU` | 运行时、业务、队列等指标覆盖 |
| `OBS.TRACE.EXPORT` | `R(M)/DU` | OTLP、头部/尾采样、跨组件关联 |
| `OBS.HEALTH.OPERATIONAL` | `M/DU` | 依赖、排空、维护、容量、配置版本检查 |
| `OBS.ALERT.BEHAVIOR` | `R(M)/ENV` | 恢复通知、抑制、合并 |
| `TEST.PERF.METRIC` | `M/P` | p95/p99、内存、队列、GC |
| `SCHED.PRODUCT` | `S/TK` | Quartz、XXL-JOB、ElasticJob、Kubernetes CronJob、外部调度器 |

目录从 162 个选项族增至 183 个。

## 关系修正

| 选项 | 旧关系 | 新关系 | 原因 |
| --- | --- | --- | --- |
| `AUTH.SOURCE` | `R(S)/P` | `M/P` | 多个身份提供者可以并存 |
| `AUTH.GATEWAY` | `G/EP` | `S/EP` | 每个接入端点只选一种网关形态 |
| `ROLE.CORE` | `R(S)/P` | `M/P` | 项目可以同时包含多个逻辑职责 |
| `ROLE.TOPOLOGY` | `G/P` | `S/P` | 项目只选一种主要职责拓扑 |
| `CONN.BINDING` | `G/EP` | `S/EP` | 绑定模式是单选项；连接代际是必需机制，不是候选值 |
| `CONN.FLOW` | `G/EP` | `M/EP` | 限流、在途和队列可以同时启用；超限动作移到 `CONN.FLOW.OVERFLOW` |
| `COMM.GOVERNANCE` | `G/LK` | `M/LK` | 超时、重试、断路等治理项可以组合 |
| `PROTO.GEN` | `R(S)/P` | `S/P` | 生成方式单选；目标语言移到 `PROTO.GEN.TARGET` |
| `PROTO.ERROR` | `V/LK` | `M/LK` | 错误 envelope 的组成字段可以同时启用 |
| `CFG.CSV` | `V/DA` | `S/DA` | 表头模式单选；解析细节移到 `CFG.CSV.PARSER` |
| `EXEC.BUDGET` | `V/RO` | `M/RO` | 预算维度可以多选 |
| `ERR.CLASS` | `V/P` | `M/P` | 错误类别可以同时存在 |
| `ERR.EXPOSURE` | `V/P` | `M/P` | 暴露层级可以同时启用 |
| `ERR.CODE` | `V/P` | `M/P` | 错误码组成可以同时启用 |
| `LOG.RETENTION` | `V/ENV` | `M/ENV` | 保留触发条件可以组合；到期动作移到 `LOG.RETENTION.ACTION` |
| `OBS.SLO` | `V/ENV` | `M/ENV` | 服务目标维度可以组合 |
| `EXT.IDEMPOTENCY` | `V/LK` | `M/LK` | 幂等手段可以组合 |
| `BUILD.MODULE` | `G/P` | `S/P` | 项目只选一种主要模块结构 |
| `OBS.HEALTH` | `G/DU` | `M/DU` | 健康探针是多项检查，不是流程节点 |
| `EXT.PAY` | `R(S)/LK` | `R(M)/LK` | 同一支付渠道可以同时启用回调、查询、补单、对账和退款 |
| `EXT.PLATFORM` | `R(S)/LK` | `R(M)/LK` | 同一平台可以同时提供多种能力 |
| `BUILD.OWNERSHIP` | `V/P` | `M/P` | 多类文件所有权可以同时声明 |
| `BUILD.DEPENDENCY` | `R(S)/P` | `M/P` | 仓库来源和供应链证据可以同时启用 |
| `DEF.*`（10 项） | 回退猜测 | `M/ENV` | 默认参数是建议默认值集合，不是实现单选 |
| `RESOURCE.CATALOG` | `R(S)/P` | `M/P` | 目录治理项可以组合；来源移到 `RESOURCE.SOURCE` |
| `IDENTIFIER.MODE` | `R(S)/P` | `S/P` | 每个命名空间只选一种主要格式 |

## 候选内容变化

- `AUTH.ACCOUNT.CAPABILITY`：`家庭/组织成员` → `家庭组`、`组织成员`。
- `AUTH.STEP`：整条登录链改为 8 个步骤候选，按目录顺序保存并显示序号。
- `AUTH.BALANCE`、`AUTH.ADMISSION`、`AUTH.REPEAT`、`REALM.REGION`、`REALM.CHANNEL`、`REALM.MATCH`、`REALM.STATE`、`REALM.MERGE`、`ROLE.SCALE`、`CONN.FLOW`、`EXEC.CALLBACK`、`BIZ.PROTECTION`、`LOG.RETENTION`、`EXT.GM`、`EXT.WEBHOOK` 等拆分复合标签；独立决策进入对应新选项。
- `CONN.BINDING`：删除“连接代际”；代际是必需机制，不是绑定模式。
- `HOT.METHOD`：删除“滚动/重启”；滚动/重启是热更失败或结构变更时的退路。
- `NET.CODEC`：删除“流控”；流控属于连接流量限制和超限处理。
- `BUILD.WEB`：删除“独立 admin 服务”；管理入口属于 GM/运营入口。
- `LOG.FACADE`：删除“系统与业务双入口”；入口结构由日志事件和出口配置决定。
- `LOG.BACKEND`：只保留 Logback、Log4j2、JUL；stdout、文件和异步队列属于后端配置与出口。
- `CONN.STICKY`：只保留粘性策略；连接迁移和重连重选移到 `CONN.RECONNECT`。
- `TEST.CONSOLE`：移除“补全/权限”；补全、权限和审计属于入口配置。
- `OBS.METRIC`、`OBS.TRACE`、`OBS.HEALTH`、`OBS.ALERT`、`TEST.PERF`：把实现/信号与覆盖/行为/指标拆开，分别进入新选项。
- `HOT.SCOPE`、`HOT.METHOD`、`HOT.APPLY`、`HOT.DISTRIBUTE`、`HOT.FAIL`、`HOT.AUDIT`：删除候选中的说明句，移入适用边界。
- `CFG.CSV`、`CFG.MAPPING`、`CFG.LOAD`、`CFG.DISCOVERY`、`CFG.PUBLISH`、`CFG.CACHE`：删除候选中的校验/失败说明。
- `DATA.STORE`、`DATA.ACCESS`、`DATA.DISTRIBUTION`、`DATA.CACHE`、`DATA.WRITE`、`DATA.CONSISTENCY`、`DATA.FAILURE`、`DATA.RECOVERY`：候选只保留方案，TTL、故障模式和 RPO/RTO 移入说明。
- `EXEC.POOL`：只保留固定大小池、弹性池、虚拟线程池；队列、优先级、拒绝和关闭策略移入配置说明。
- `DEF.*`：把复合数值拆成单项建议默认值，例如 `DEF.AUTH` 拆为会话 15min、票据 30s、握手 5s、心跳间隔 10s、心跳超时 30s、重连 60s；`DEF.FLOW`、`DEF.EXEC`、`DEF.DATA` 同理。
- `RESOURCE.CATALOG`、`SECRET.MODE`、`DEPLOY.MODE`、`IDENTIFIER.MODE`：来源/治理或目标/策略拆分，旧复合候选不再有效。

## 旧蓝图影响

旧蓝图仍可导入。若保存了被拆分或改写选项的旧候选值，选择解析会产生 `RULE-05` 类诊断，并在审查页显示为缺口。工具不会自动猜测旧值应迁移到哪个新选项，也不会静默丢弃。

## 迁移步骤

1. 导入旧蓝图并查看组合审查中的候选校验诊断。
2. 按诊断定位到对应主题页，重新选择拆分后的选项。
3. 重点检查 `AUTH.SOURCE`、`AUTH.GATEWAY`、`AUTH.BALANCE`、`AUTH.REPEAT`、`AUTH.ADMISSION`、`ROLE.CORE`、`ROLE.TOPOLOGY`、`ROLE.SCALE`、`BUILD.MODULE`、`PROTO.GEN`、`CFG.CSV`、`RESOURCE.CATALOG`、`SECRET.MODE`、`DEPLOY.MODE`、`IDENTIFIER.MODE`、`DEF.*`。
4. 重新导出目录快照或 plan-only 资料包，确认新目录版本为 `2026.10.21.3`。

## 兼容性

- 蓝图 schema、生成 profile、协议和 Java 输出未改变；目录 schema 从 `1.2.0` 提升为 `1.3.0`。
- 目录快照的 `options[]` 新增可选字段 `candidateKind`；旧快照没有该字段时按 `implementation` 读取，主版本仍为 `1`。
- 目录快照中的 `version` 已更新；外部消费者若缓存了旧版本，应重新读取。
- 新增选项只扩展目录，不改变已有运行 profile 的生成条件。

## 验证

- `prototype-catalog`：`dart analyze` 无问题；21 项测试通过，包含候选语义登记、拆分选项、默认值拆分、关系断言和 1.2 快照兼容。
- `app`：`flutter analyze` 无问题；29 项测试通过，包含账号能力拆分、候选语义文案、流程顺序和窄窗口布局。
- `docs/prototype/options/vertical-capability-catalog.zh-CN.md` 已由 Dart 导出器重新生成，目录版本与 183 个选项族一致。

