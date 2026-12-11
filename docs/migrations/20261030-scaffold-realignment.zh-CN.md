# 2026-10-30 脚手架主线整理与依赖冲突拒绝

适用：当前 `0.1.2-SNAPSHOT` 工作树，未发布。运行时 API、协议和存储格式不变。

## 用户可见变化

- 当前入口为 Flutter/Dart `tools/prototype-builder/`，README、产品/架构、主路线、下一步和续接提示已重整；旧文本保存到 `docs/archive/20261030-scaffold-realignment/`。
- 优先补框架能力衔接与装配。已有玩法样本和未完成房间恢复保持原事实，不再自动驱动后续开发。
- 生成同一 Maven 外部坐标时，版本、来源属性或排除规则冲突现在统一抛出 `ProjectGenerationException`，列出冲突坐标与模块。原先部分 profile 可能按最后声明静默覆盖；这种输入不再接受。
- 相同声明去重；排除项顺序不同视为等价。合法输入的 profile、蓝图 schema 和输出结构保持不变。
- 架构守卫纳入 11 个已有模块，拒绝本地 Starter 隐式引入 Outbox Kafka、Redis auth 和 Nacos owner Adapter；没有新增驱动依赖。

## 监控关闭修复

独立工程复验发现 JDK HTTP 端点停止可能清除调用线程已有中断；现已在 `PrometheusHttpEndpoint.stop()` 边界恢复原有标记，确保后续执行器关闭仍能观察取消。公共签名、配置和停止顺序不变。运维生成测试增加受控在途任务，避免线程池已经终止导致断言依赖时序。新增端点回归已先复现失败，再随修复通过。

## 迁移步骤

1. 重装或盘符变化后运行 `./tools/prototype-builder/scripts/verify.ps1`；它在每个包执行 `pub get --enforce-lockfile`。无需删除整个 pub cache，不升级依赖。
2. 自定义来源遇到依赖冲突时，统一所选模块的版本、来源属性及排除规则，并重新审查来源；不要靠改变模块顺序绕过。
3. 当前工作入口改读 `docs/planning/prototype-roadmap.zh-CN.md` 和 `next-iteration.zh-CN.md`。旧任务与旧工具保留，不要求迁移既有用户工程。
4. 运行架构守卫核对真实依赖；清单更新不是跳过中立层、驱动边界或循环检查。

## 验证证据

精确命令、实际退出码、测试数量与未验证范围见[本轮 VERIFY](../../tasks/archive/20261030-scaffold-realignment/VERIFY.md)。自动验证包括工具完整回归、依赖冲突拒绝、架构守卫/正反例、相关运行时 quality、仓库外独立生成与构建。外部数据库/集群、全部 profile 的实际进程场景及生产容量不在本批验证范围。
