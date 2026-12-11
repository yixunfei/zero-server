# 逐模块接入审核的 0.x 迁移说明

适用于基于 0.1.2-SNAPSHOT 工作树构建的消费者。公开方法签名保持原有形式。

| 模块 | 行为变化 | 消费者操作 |
| --- | --- | --- |
| zero-protocol-json | 解码要求严格 UTF-8 和单个标准 JSON 值。单引号字符串、非法字节和尾随第二个值均返回 DECODE_FAILED。编码含孤立 UTF-16 代理项的文本返回 ENCODE_FAILED。 | 在生产端生成合法 Unicode 并用标准 JSON 序列化器输出。遇到错误时保留协议错误码。 |
| zero-cache | 本地缓存和分层缓存遇到 loader 失败时保留 LOADER_FAILED 与 cause，异常消息不再拼接缓存键。以前键格式化抛错可能导致等待方无法完成。 | 依赖异常文本的告警改读错误码；需要业务关联时使用请求标识。 |
| zero-bom | 版本管理加入 zero-gm-rest 和 zero-outbox-kafka。 | 先安装或发布包含此修复的 BOM；使用者显式声明所需适配器，版本可从 BOM 继承。 |

代码生成器固定使用本次构建验证的 Maven Resources Plugin 3.5.0 复制脚手架启动文件。离线构建前请准备该插件及其依赖。

所有权示例现在用 `OwnershipErrorCode.VERSION_CONFLICT` 和 `OwnershipErrorCode.STALE_FENCE` 分别检查版本冲突和失效租约，框架现有的拒绝语义保持一致。[示例与断言](../../examples/module-recipes/ownership/README.md)

## 复验

仓库根目录执行下列命令检查两个行为回归及整份 BOM 的覆盖范围。

```powershell
mvn -B -ntp -pl "zero-cache,zero-protocol-json" -am "-Dtest=CacheLoadCoordinatorTest,JsonProtocolCodecTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
java scripts/ZeroArchitectureGuard.java
```

[模块接入索引](../../examples/module-access/README.md)按模块提供实现入口、调用示例、验证命令和外部服务前置条件。[本轮审核记录](../../plans/plan032-逐模块审核与接入文档.md)记录失败复现与修后验证。
