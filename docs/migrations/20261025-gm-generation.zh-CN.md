# 0.x 本机维护开关生成迁移

新增 gm.maintenance-local-v1。旧蓝图不自动启用GM；在空白工程应用本机维护需求，或通过generate_gm.dart创建独立蓝图。schema仅含httpPort，路径、命令、权限、预算固定，其他profile或额外配置阻断生成。

NettyHttpServer新增显式maxConnections构造入口，GM使用32；已有调用保持既有行为。来源快照包含此修改，重新生成时SafeProjectWriter拒绝覆盖用户已编辑文件。

草稿命名参数未发布；最终使用位置参数 /maintenance approve mode reason revision executionKey 和 /maintenance set mode reason revision。审批是有界进程内随机引用，重启失效。运行必须配置两个不同环境Bearer，不复制凭据进输出。

新审计为规范JSONL，固定entryType=rest；启动恢复查询索引，业务/幂等/审批不恢复。旧格式或损坏文件拒绝，不做自动兼容转换。原型重启OFF/revision0；需要持久维护状态或生产审批时另建契约。

预算分层：审计3秒、HTTP输入/响应5秒、Netty自身关闭5秒、受管域累计3秒，不宣称跨层总关闭严格3秒。审计前置失败阻断，后置失败保留COMMITTED+auditFailed。UNKNOWN不得盲重试。

验证：Dart domain117/application180/infrastructure44/catalog24；Flutter编辑器及工作台真实生成；独立Java7组合测试、在线构建与离线clean verify、真实子进程开关和退出；仓库GM/REST/Net依赖Reactor测试及quality通过。详见[VERIFY](../../tasks/archive/20261024-gm-generation/VERIFY.md)。未部署、未连接真实玩家，未做长稳或生产容量认证。
