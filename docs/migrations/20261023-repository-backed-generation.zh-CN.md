# 2026-10-24 仓库源码生成与账号登录

适用于 0.x 开发工作树，未发布版本。原有未提交修改不被整体提交或重置。

## 生成 API 与行为

- GeneratePrototypeProjectUseCase 构造改为 renderers: Map<profileId, ProjectRendererPort>，移除独立 renderer/identityRenderer 参数。生成时重新组合并核对传入计划，旧计划不能授权改动后的蓝图。
- 桌面先选择 zeroServer 源码根目录，再选输出目录。来源必须包含 LICENSE、根/parent/BOM/module POM 与模块生产源码。读取当前工作树，包含未提交源码；摘要与原始 POM 一并交付。
- 独立输出采用一个 Maven 应用编译 vendor 中各模块源目录，原始 POM 仅溯源，不继承父工程插件。不是复制原仓库 Reactor，也不依赖本机已安装的 zero-* 制品。
- 显式未支持的选择、配置、部署图、组件图、自定义结构契约与过期/阻断计划不能生成固定运行配方，仍可保存蓝图或导出 plan-only。
- 旧示例的 room.lifecycle/identity.session 状态与约束引用应改为 state.* / constraint.* 的合法符号形式；可重新添加示例。不能靠忽略诊断迁移。
- 新增源码也归生成器所有；用户修改后必须处理重生成冲突，工具不会覆盖。

## 新账号方案

“账号登录 + Redis token + 房间”生成 account-postgresql-redis-room-v1，明确为两个 Java 进程。
已有 guest 需求不会自动转成账号需求；审查并移除旧身份需求后再添加。原房间及其他架构设计保留。

账号 Repository schema/codec v1：小写 ASCII 账号名为唯一键、CAS 版本、UUID 身份、版本化带盐密码哈希。
密码限制 12–128 字符，PBKDF2-SHA256 600000 次。已有 guest 身份和内存房间没有自动数据迁移。

Redis key 为应用命名空间 + token SHA256，值为身份和 Redis 时间到期点；原子 SET NX PX。
登录进程使用 ZERO_LOGIN_REDIS_URI，游戏进程使用 ZERO_GAME_REDIS_URI（GET-only ACL）。
PostgreSQL 凭据只传给登录进程。所有凭据在运行环境注入，不导出到蓝图、报告和源代码。

account.register/account.login/session.revoke 在登录端；session.status/room.* 在游戏端。
注册响应未知时可用密码登录确认；登录响应未知可重新登录，未收到的 token 自然过期。
多次登录产生独立 token，撤销只作用当前 token。Redis 故障关闭准入，已完成校验的在途命令可完成。
账号、有效 Redis token、玩家档案和已确认结算可跨服务进程重启；运行中的内存房间与房间命令缓存仍不跨游戏进程重启。

## B2b MongoDB 游戏主数据

- 游戏主数据使用独立 MongoDB 数据库和 `ZERO_MONGO_URI`/`ZERO_MONGO_DATABASE`。游戏进程拥有 Mongo client 与 Repository scope；所有 Mongo IO 走独立受管 IO 执行域。不要把账号/密码字段迁入游戏档案集合。
- 登录 principal（UUID 字符串）与 `PlayerProfile.uid`（long）通过两个唯一 CAS Repository 持久映射；既有无主或 guest UID 不会自动转换，档案首次创建按版本 1 写入，改名必须提交期望版本。
- `room.finish` 必须提供 UUID `matchId`。Mongo 以唯一 ID 保存一条结算事实；同一命令重放返回原命令响应，相同 matchId/结果可重复确认，冲突结果拒绝。`match.status` 只允许参与者查询。
- Mongo 写入失败/提交状态未知不能声称房间已结算；调用方按 matchId 查询确认。游戏服重启后档案与已确认结算可查，但运行中房间不会恢复。
- 本批不支持跨文档资产发放、封禁/账号状态同步、跨游戏服 owner 路由或多人对局恢复，不应在业务侧据此实现货币原子发放。

## 配置

当前固定配方消费工程级 startup auth.sessions[].ttl，默认 15 分钟，限定 1ms–24h。
duration 使用带单位字符串（如 3min），值写入运行源码、契约和 runtime-profile.json。
其他尚未适配的配置保留为阻断；不能用报告中的配置声明替代实际运行映射。

## 验证和下一步

验证见 tasks/active/20261023-repository-backed-generation/VERIFY.md。
账号新增模块及依赖通过 `-Pquality verify`；独立输出在受控隔离缓存中构建并通过真实 PostgreSQL/Redis/MongoDB 双进程验收。
完整结论与持久证据见 `tasks/active/20261023-repository-backed-generation/VERIFY.md` 与 `evidence/b2b-mongo-account-acceptance.json`。
目录 197 个选项族、1205 个候选不等于已实现；逐项清单见 docs/planning/repository-implementation-backlog.zh-CN.md。
