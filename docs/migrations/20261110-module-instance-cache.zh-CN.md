# 0.x 迁移：蓝图 2.0.0 的本地缓存模块实例

适用范围为 plan027 R1 的自定义服务和进程内字符串缓存。旧版蓝图仍按原装配生成，复杂旧场景继续使用 v1。本轮新增 v2 模块实例、来源解释与按 ID 生成，不修改 Java 框架缓存 API。

## 保存和迁移

- 旧 `role.attributes.localCache=true` 映射为 `<service-id>.local-cache`。原服务、进程、项目、视图和项目/服务配置保留。关闭或未声明的旧缓存不产生模块。
- 画板服务的“模块”标签中选“启用模块实例…”，审查稳定 ID 映射后接受。v2 导出需要新文件路径。覆盖同项目的 v1 工作台草稿时，原字节保留在同目录的 `<id>.json.backup.<nonce>`。
- CLI 的 `preview` 只读，`migrate` 需要不存在的输出路径。存在未知顶层字段、未知架构集合、未识别模块/调用/业务语义、冲突 ID 或无效作用域时返回拒绝。旧文件可继续用原版本打开。
- 来源确认仍经 `review_service_source.dart`。若 v1 已绑定旧实现，迁移后需重新审查增加/移除的缓存契约。先向新目录生成 v2 工程，保留旧工程及其扩展文件。

```powershell
# 在 tools/prototype-builder/packages/prototype-infrastructure 下执行
dart run tool/edit_service_modules.dart preview <v1.json>
dart run tool/edit_service_modules.dart migrate <v1.json> <new-v2.json>
dart run tool/edit_service_modules.dart replay <v2.json> <commands.json> <edited-v2.json>
dart run tool/review_service_source.dart <repo> <edited-v2.json>
dart run tool/review_service_source.dart <repo> <edited-v2.json> --apply <confirmationId> <reviewed-v2.json>
dart run tool/generate_service_project.dart <repo> <new-project-dir> <reviewed-v2.json>
```

## 生成工程调用方

| 项目 | v1 已有缓存 | v2 模块缓存 |
| --- | --- | --- |
| 工厂借用 | `resources.localCache()` | `resources.localCache(moduleId)` |
| 启动覆盖键 | `<service-id>.runtime.cache.local.<field>` | `<module-id>.runtime.cache.local.<field>` |
| 配置解释 | 项目与服务有效值 | 目录→项目→服务→模块，每实例可在装配报告核对来源和消费点 |
| 生命周期 | 每服务实例一份缓存 | 每选定模块各一份，由服务组合根关闭 |

已有扩展迁移到 v2 工程时改用新访问签名和启动键。三字段继续由 `ServiceLocalCache.Limits` 消费，键上限仍为 128 UTF-8 字节。读取不续期，退出丢失。退回旧工程时继续使用原蓝图、原启动键和原用户扩展。

## 验证证据

[plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 记录本机执行结果、输入摘要和覆盖范围。仓库外双缓存工程的 quality 和运行探针覆盖同键隔离、容量/TTL/字节预算、启动拒绝、回滚和关闭。移除变体另证剩余实例正常、已移除 ID 无资源。真实 v1 自定义缓存迁移保留项目来源，复杂旧网络组合被拒绝。R1 当前只接入本地缓存模块，端口连线、其他 provider 和环境/副本覆盖继续按原计划实施。
