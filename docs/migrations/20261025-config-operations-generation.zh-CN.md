# 0.x：配置在线重载与本机运维组合

新增固定 ops.config-local-v1；原 config.csv-startup-v1、ops.local-v1、独立GM和监控不自动升级。需要在线发布时在空白蓝图中同时输入两份 schema 并生成新目录，审查业务读取改为一次操作捕获一个 ConfigView。不要逐表重新取得 current 来宣称跨表一致。

新的 configSet 策略为 managed-full-candidate / approved-collection-cas / current-and-one-candidate。固定 owner 为 role.config-ops、role.config-live；控制组件 ops.config-local.control；binding 为 contract.ops.config-local → repository.zero-ops.config-local，承载 zero-gm-rest。不要手工把旧 profile 标识替换成新标识。

共享 GameConfig 新增 loadOnManagedIo(Path) 装配接缝和 tables() 元数据枚举；旧 load(Path) 仍创建/关闭启动执行域。tables、loadOnManagedIo 成为 schema 保留标识符；重复 JSON 键现在被拒绝。既有 schema 若使用这些名称须重命名后重新生成，不提供兼容别名。

GmComponent 新增显式 GmCapability 注入，旧构造器使用空能力；MaintenanceState 提供短提交屏障。配置权限仅在新组合注入，旧端点不新增配置路由。GM 审计磁盘格式未变。新组合认证配置查询在审计写隔离后仍返回事实并附故障头，写入继续拒绝。

重启重新加载磁盘并重置配置revision=1、维护OFF/revision=0；候选、审批与幂等不持久化。回退通过旧CSV重新准备/审批/发布。线上schema变更、发布指针持久化、自动历史回滚、集群和远程接入均不在本次范围。

操作与命令见[指南](../guides/config-operations-generation.zh-CN.md)，实际验证与限制见[验收记录](../../tasks/archive/20261025-config-live-operations/VERIFY.md)。本次未提交Git、发布版本或部署业务。
