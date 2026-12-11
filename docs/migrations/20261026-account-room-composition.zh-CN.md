# 0.x 迁移：账号/房间组合的启动配置与进程内监控（2026-10-26）

## 影响范围

新增两个固定组合 profile，既有 profile 输出不变：

| profile | 形状 | 与本迁移的关系 |
| --- | --- | --- |
| `account-room-monitor-v1` | 账号 + 房间 + 游戏进程内 JVM 监控 | 新增 |
| `account-room-config-monitor-v1` | 上者 + `config.room` 启动配置表 | 新增 |
| `account-postgresql-redis-room-v1` | 账号 + 房间（双进程） | 输出不变 |
| `config.csv-startup-v1` | 独立配置工程 | 输出不变 |
| `monitor.jvm-local-v1` | 独立监控工程 | 输出不变 |

顶层蓝图 schema 仍为 `1.2.0`，quick start 版本不变，不需要迁移器。
组合只使用 `requirements`、`roles`、`components`、`configSets`、`bindings`、`artifacts` 与 `configuration`（仅 `auth.sessions[].ttl`），不引入新字段。

## 蓝图形状

组合需求节点固定为 `account-room.runtime`，并且必须叠在既有的 `identity.account` 与 `room.lifecycle` 两项需求之上：

- 角色：`role.login-owner`、`role.room-owner`、`role.account-room-root`（无状态组合根）。
- 组件：`account-room.jvm-monitor`（`kind: observability`，内联监控 schema）。
- 配置表（仅含配置变体）：`config.room` → `config/roomrules.csv`，主键 `mode`，字段 `maxPlayers`（int32，2–8）与 `reconnectWindowMillis`（int32，1000–3600000）。
- 绑定：三项契约共用一份本地工作树快照；组合绑定 `contract.account-room.runtime` 的模块为 `zero-monitor`。

任何额外角色、组件、配置表、选择、契约、来源、验收或配置路径都会在写入前阻断。

## 生成物变化（仅组合 profile）

相对 `account-postgresql-redis-room-v1` 增量：

- `monitor-schema.json`、`src/main/java/group/zn/zero/prototype/monitor/GameMonitor.java`、`observability/*`。
- `config-schema.json`、`config/roomrules.csv`、`config/GameConfig.java`、`config/ConfigReferences.java`、`config/RoomRow.java`、`config/RoomRowCsv.java`、`config/RoomRulesTable.java`（仅含配置变体）。
- `config/RoomRules.java`、`StartupFailure.java`、`src/test/.../RoomCapacityTest.java`、`src/test/.../RoomReconnectTest.java`、`src/test/.../monitor/GameMonitorContractTest.java`。
- `reports/account-room-composition-manifest.json`。
- 被替换：`PrototypeServer.java`（配置/监控/关闭顺序）、`RoomService.java`（容量 + 双人结算 + 断线登记）、`Room.java`（容量判定、`capacity` 快照字段、断线保留与恢复）、`README.md`、`configuration/runtime-profile.json`、`verification/minimal-protocol-client-plan.json`、`contracts/identity-access.json`。
- POM 只为配置变体追加 `commons-csv` 与 `zero-hot-update`；本批**不**包含 `quality` profile（该门禁随后由[生成工程质量迁移](20261026-account-room-generated-quality.zh-CN.md)补齐）。

## 行为变化（组合 profile 内）

1. `room.*` 响应新增 `capacity` 字段；这是给客户端的增量字段，旧客户端忽略即可。
2. 新建房间的成员上限来自 `roomrules.csv` 的 `default` 行；已存在房间保留创建时容量。
3. 持久结算仍要求恰好两名参与者；三名及以上参与者时 `room.finish` 返回 `SETTLEMENT_REQUIRES_TWO`，不再提交双人结算。
4. 游戏进程先绑定监控再绑定业务端口；监控失败整进程退出。
5. 关闭顺序为 `endpoint → monitor → rooms → owner → auth → tokens → persistence`，与基线账号 profile 的顺序不同（C6 决定不同步修改旧 profile）。

### 断线保留与窗口内重连（切片 R）

6. `room.*` 响应新增 `disconnected` 数组（当前保留席位的断线成员，字典序）；本次执行了恢复时响应带 `resumed: true`。只增字段，不改消息类型。
7. 连接关闭后在 owner 内登记断线：席位保留，`room.join` 由其他玩家执行时按容量拒绝；同一账号在窗口内执行任一 `room.*` 命令即恢复成员身份。
8. 断线保留窗口取值：配置变体读 `reconnectWindowMillis`（1000–3600000），非配置变体固定 30000 ms。
9. 到期清扫是惰性的（下一次 owner 命令），只对候场房间释放席位；对局进行中的断线只标记座位，不自动判负（收尾规则见下面的切片 T）。
10. 恢复只还原成员身份，准备状态需要客户端重新提交；`zero-room` 源码与公共 API 未改动。

### 对局结算门禁（切片 T）

11. `room.finish` 新增前置判定：对手断线且仍在重连窗口内时返回 `OPPONENT_RECONNECTING`，房态、结算记录都不变（此前窗口内的连接抖动可以直接把对手结算成败方）。
12. 窗口过期后在线参与者再次提交 `room.finish` 才完成结算；结算结果仍是 `finished`——持久层 `PersistentSettlements.commit` 只接受该值。「对手未归」不是独立结果字面量，只能由窗口已过与 `disconnected` 快照表达。
13. 判定是单一函数 `Room.settlementRejection(player, now)`：胶合层 `finish` 与持久结算前置共用它；`zero-room` 仍不知道「弃权」这个概念。
14. 3 人房间仍先返回 `SETTLEMENT_REQUIRES_TWO`（先判参与者数量，再判断线门禁）。
15. 没有服务端定时判负，也不自动结算；双方都掉线且不再发命令的房间不会自动收尾（如实保留缺口）。
16. 修复组合工程的既有缺陷：持久结算成功后重新绑定连接时传的是空 token，导致结算方连接上随后任何一次推送校验都以 `SESSION_UNAVAILABLE` 失败并被解绑。现在复用该命令已认证的 token 重新绑定；旧 `account-postgresql-redis-room-v1` 的实现未改。

## 未纳入本迁移

- 刷新/重跑不保留断线席位：窗口状态在进程内存中，重启即丢失（与房间状态一致）。
- 业务指标、远程监控暴露（TLS/RBAC）、多进程聚合。
- 质量门禁：本页发布时 POM 不含 Checkstyle/PMD/SpotBugs/JaCoCo；该缺口已由[生成工程质量迁移](20261026-account-room-generated-quality.zh-CN.md)在两个组合的新输出中补齐，旧工程需重新生成才会获得 `quality` profile。
- 房间重启恢复、跨区/多实例、集群配置发布。

## 回滚

删除组合需求节点与其角色/组件/配置表，或直接改回 `account-postgresql-redis-room-v1` 蓝图重新生成到新目录。
生成目录受 ownership 保护：已登记文件被手改后再生成会被拒绝，需先恢复文件或换目录，不会静默覆盖。
