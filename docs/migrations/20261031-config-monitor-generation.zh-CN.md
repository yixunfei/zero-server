# 2026-10-31 启动CSV与JVM监控组合（0.x，未发布）

新增profile `config.csv-monitor-local-v1` 与入口 `ConfigMonitorMain`；原独立CSV、monitor及含GM运维组合行为保持。无runtime API、数据格式、模块或Maven依赖变更。

旧独立两需求混合蓝图仍拒绝，不自动迁移。需要本组合时新建规范蓝图，或在Flutter明确切换合法独立设计；源码来源与绑定重新生成，不手工改profile ID。输出目录先保留用户修改：用户新文件可直接保留，受管修改需移入新业务文件后重新生成，writer拒绝冲突时不会覆盖。

组合增加monitor-schema、组合根及quality配置，移除失选能力的受管文件。仅CSV工程不读监控凭据/占端口；仅监控工程不读CSV。CSV加载失败无监听，监控绑定失败释放已取得资源。通过config()读取不可变快照，CSV变更重启生效。

操作与资源契约见[指南](../guides/config-monitor-generation.zh-CN.md)。验证：新仓库外工程在线quality、加入用户扩展并再生成后的离线quality通过；16项真实组合进程检查、独立CSV/monitor构建和运行通过；工具、守卫及失败记录见[plan008](../../plans/plan008-CSV启动配置与JVM监控无GM组合.md)。在线构建使用已有Maven缓存，不是全新缓存验收。无生产容量/Prometheus部署承诺，未提交或发布。
