# 0.x 房间检查点与恢复基础（实施中）

日期：2026-10-29。当前仅运行时基础通过单元与质量检查；四组合恢复接入及真实数据库验收尚未完成，现有工具仍保持原恢复边界。不是发布公告。

## 当前接口与数据

- `LocalRoomService.restore(snapshot, stats, reconnectWindowMillis)` 在业务准入前恢复单房间；重复 ID、非法状态和统计失败。`RoomRecoveryState` 是唯一恢复不变量校验入口。
- 事件历史不持久化。恢复后 `events()` 为空，`eventHistory()` 仍返回已恢复的最新序号，对恢复前未消费历史报告 gap；后续事件继续递增。
- `GameRepositories.ROOMS` 定义 `game-room-checkpoints`，映射 namespace `game` / collection `room_checkpoint`，codec 名称 `game-room-checkpoint-v2`、版本 2。v2 新增显式 `checkpointAtMillis`，旧 v1 缺少时间依据而明确失败；没有自动迁移、猜测时间或删除历史数据。`recoveryState()` 将原在线成员转成检查点时间断线，已断线成员保留原时间，序号/统计保持。时间由调用方捕获候选时提供，确认持久后才可成为恢复依据；不是数据库提交时刻。
- `PersistentRooms.save` 使用 Repository CAS，返回确认的新版本。失败统一为 `ROOM_PERSISTENCE_UNAVAILABLE` 并保留原因，结果可能已提交；不自动重试，不宣称回滚数据库。
- `PersistentRooms.find(roomId)` 精确读取权威检查点，允许显式核对未知写结果；空结果与读取失败分开，校验 ID 和已持久版本。该接口不自动保存、不发布成功响应，运行时 owner 的协调仍待接入。
- `loadAll(pageSize, maximumRooms)` 返回按 roomId 排序的不可变完整列表；分页、数量、版本或重复校验失败时不返回部分列表。单进程静止启动读取，不承诺跨页事务快照。
- `zero-game-persistence` 增加对 `zero-room` 的依赖，Dart 来源闭包同步；来源摘要变化继续要求重新审查，禁止沿用旧绑定伪装成新来源。

## 通用信封兼容性修复

真实 Mongo 故障注入发现 `ZeroDataEntityCodec.decode` 遗漏 codecVersion 校验；现统一拒绝与当前 Repository 定义不一致的 codecVersion，绑定 READ_FAILED。此修复影响所有使用该解码入口的 provider，不仅房间。之前依赖“版本不同但强行按当前 payload 格式解码”的数据现在会明确失败；应使用匹配定义或经批准的数据迁移，不自动改写历史版本。

## 预算与剩余工作

当前持久检查点最大 1024 成员，身份最长 128 字符、结算结果最长 4096 字符；每页 1..100、恢复上限 1..10000。生成组合还需约束到既有业务容量 2..8，并明确启动预算。

下一步实现四组合启动加载、业务持久提交后发布、失败隔离、断线与结算协调，更新共享契约和 UI，再执行真实 Mongo 及独立工程验收。跨实例 owner、跨重启命令幂等、结算/房间原子事务仍不在本批承诺内。

当前证据与续接点见[任务验证](../../tasks/active/20261029-account-room-recovery/VERIFY.md)。
