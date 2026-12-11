# 0.x 迁移：账号/房间按蓝图能力装配

日期：2026-10-28。用户已批准四种组合及其资源生命周期契约。

## 变化与入口

Flutter“账号/房间能力装配”提供独立的启动 CSV 配置、JVM 监控开关，点击
“应用账号/房间组合”后统一生成。首次选择默认两项开启；导入已有组合时恢复
其选择。CLI `tool/generate_account_room_composition.dart` 接收以下变体：

| CLI | 配置 | 监控 | profile |
| --- | --- | --- | --- |
| core | 关 | 关 | account-room-core-v1 |
| config-only | 开 | 关 | account-room-config-v1 |
| monitor | 关 | 开 | account-room-monitor-v1 |
| config | 开 | 开 | account-room-config-monitor-v1 |

`config` 保留既有“配置与监控均开启”的含义。全部组合由同一应用计划、来源
选择、renderer 和资源 owner 装配；profile 用于追踪交付，不复制四套业务实现。

## 行为与边界

- 基础仍为独立登录进程、PostgreSQL 账号、Redis token、游戏房间和 Mongo
  档案/持久结算。配置关闭时固定双人房间、30 秒重连窗口。
- 配置开启沿用 `config.room` 启动 CSV：容量 2–8、重连窗口 1000–3600000ms；
  监听前校验。容量可大于 2，但持久结算继续要求恰好两名参与者。
- 监控关闭不生成监控实现、指标桥接、端点或 Prometheus/Grafana 资产；不创建
  监控线程/监听、不读取监控凭据。开启时沿用认证回环端点和既有 JVM/接入指标。
- 配置模块可传递引入 `zero-monitor` 源码依赖；源码存在不代表运行资源被启用。
- 房间状态不跨进程恢复；宽限期内允许重连，超时由下一条 owner 命令处理。
  独立旧账号 profile 不自动改用本组合的重连语义。

## 继续生成与迁移

没有新增蓝图 schema、网络协议、存储格式或公共运行时 SPI，无运行数据迁移。
已有两个组合仍按其精确契约读取。相同选择保持现有来源绑定；改变选择时，
共享 `configure` 用例先验证当前设计，再使组合所属来源/绑定失效，生成时重建
经审查的来源。用户改写的未知组合设计不会被开关操作静默抹去。

再生成只移除哈希未变的旧受管文件，保留用户文件，补回缺失文件；被手改的
待覆盖/待删除文件导致拒绝。同名用户文件不会被新受管文件接管。关闭能力后的
构建请执行 `clean`，清理上次编译留下的旧类文件。

本轮不开放任意目录混装、网关、跨实例路由、钱包联动、配置热重载或生产发布。

## 验证

执行明细、独立构建、真实依赖和剩余边界见
[任务验证](../../tasks/archive/20261028-blueprint-account-room-assembly/VERIFY.md)。
所有组合沿用生成胶合聚合 LINE ≥ 60%、BRANCH ≥ 50% 以及
Checkstyle/PMD/SpotBugs quality 门禁，未降低阈值。
