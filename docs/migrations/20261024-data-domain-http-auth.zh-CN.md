# 通用数据域 HTTP/API 与服务身份鉴权迁移说明

日期：2026-10-24；适用于 0.x 开发阶段。

## 生成选择

新增 `zero-data-json-http`。内存 JSON、PostgreSQL、MongoDB、Redis 通用 profile 共用 HTTP 适配器；引导工具数据域页提供“启用数据域 HTTP API”开关。

蓝图 schema 和原 profile ID 不变。启用时所有域必须是 runtime，绑定同一 provider/组件，并声明 `httpApiRef=zero-data-json-http`、`httpAuthentication=service-bearer`。未知 HTTP 属性、混合启用、玩家鉴权、跨组件及与账号/房间/钱包固定配方混装均阻断；不静默退回进程内模式。域 ID 必须满足 JSON Repository 的 ASCII ID 约束。

生成物增加 `DocumentHttpServer`、`DocumentHttpExample`、非敏感 `configuration/document-http.json` 和完整来源/文件所有权清单。模块依赖 JSON API、Netty 和安全抽象；组合根提供 `ZeroRuntimeExecutors` 受管 IO/timer。生成网络固定 NIO；原仓库 linux-native profile 的两种 epoll runtime 制品经过精确审查后排除，其依赖清单漂移仍阻断生成。

## 网络契约

- 仅 `127.0.0.1`，`ZERO_DOCUMENT_HTTP_PORT` 默认 8080，0 用于临时测试端口。
- `POST /v1/documents/execute`，`Content-Type: application/json`（允许 UTF-8 charset），`Authorization: Bearer <token>`。
- 请求沿用 operation/domain/id，以及写操作需要的 expectedVersion/operationId/document；版本仍为十进制字符串。拒绝重复字段、非法 UTF-8、过深结构、尾随内容与超出 64 KiB 的正文。
- 响应沿用 `{ok,result}` / `{ok,errorCode}`，增加服务端 `x-trace-id` 和 `cache-control: no-store`。客户端身份、权限、trace 和来源 IP 声明不被信任。
- Netty security metadata 默认 fail-closed，不能替代 Bearer。框架在进入 handler 前拒绝的非法报文，可能返回传输层文本错误或关闭连接，不保证 JSON。

| HTTP | 语义 |
| --- | --- |
| 200 | 操作成功，包括墓碑读取 |
| 400 | 请求格式非法 |
| 401 / 403 | 身份缺失、错误、过期；域或操作未授权 |
| 404 / 405 | 未知路由或已授权文档不存在；方法不支持 |
| 409 | CAS 或最后 operationId 意图冲突 |
| 413 / 415 | 正文过大；媒体类型不支持 |
| 429 | 在途容量耗尽 |
| 503 | 读取失败、开始前超时、正在停止或写结果未知 |
| 500 | 数据损坏或未预期内部错误 |

未授权请求不披露域是否注册。新增传输错误码为 `ZERO-DOCUMENT-HTTP-*`，已有文档错误码不变。

## 身份配置与轮换

`ZERO_DOCUMENT_HTTP_AUTH_FILE` 指向受限外部 UTF-8 JSON 文件。以下占位值不可直接启动：

```json
{
  "identities": [{
    "subject": "inventory-service",
    "tokenSha256": "<64 位小写 SHA-256 摘要>",
    "expiresAt": "<未来 UTC 时间，最多一年>",
    "grants": [{"domain": "data.players", "operations": ["read"]}]
  }]
}
```

调用方 token 应由至少 32 个密码学随机字节生成，以 base64url 编码，长度 43..128。服务端仅保存摘要；配置最多 64 KiB、128 个身份，每身份最多 128 个 grant。拒绝空权限、通配权限、重复摘要/权限、未知字段和启动时已过期配置。相同 subject 可用不同摘要登记新旧 token。摘要常量时间比较；绝对时间和启动时单调预算共同约束寿命，墙钟回拨不能延长已加载凭据寿命。

权限是服务身份对整个域的 CRUD，不按玩家或文档内容隔离。配置启动时加载，更新权限/轮换/撤销需要重启；没有热撤销或登录发 token 接口。生成物不含可用 token、真实摘要或默认万能身份。

持久 provider 的 HTTP 启动入口要求显式连接变量：PostgreSQL 为 `ZERO_POSTGRESQL_URL`、`ZERO_POSTGRES_USER`、`ZERO_POSTGRES_PASSWORD`；MongoDB 为 `ZERO_MONGO_URI`、`ZERO_MONGO_DATABASE`；Redis 为 `ZERO_REDIS_URI`。缺失直接拒绝，既有进程内驱动配置解析不变。

## 执行与生命周期

默认 64 个在途请求、无额外业务排队、3 秒执行期限。Netty 输入/响应期限为 10 秒，保留既有每连接 16 个等待请求和字节预算；没有独立全局连接数量限制或分布式请求频率限制。

同步数据操作进入受管 IO 域，开始前复验身份和期限。写开始后超时或非预期失败返回 `ZERO-DOCUMENT-WRITE-UNKNOWN`，不自动重试，也不认为断开连接等于回滚。实际操作退出前继续占用名额；调用方取消响应 future 不能绕过准入或泄漏名额。

调用方应读取原 ID 核对 operationId/版本，不能盲目换 operationId 重试。只保证最后一次操作回放，未增加历史全量幂等账本。

停止时先拒绝新请求，最多等待 5 秒排空，再关闭网络、存储和受管执行资源。未排空明确报告写结果可能未知。PG/Mongo 生成服务补齐构造失败的 client/pool 清理，不改变存储格式。

`DocumentHttpObservation` 提供可测试、非阻塞的脱敏结果回调：trace、认证主体、已授权域/操作、状态、错误码、耗时。不含 token、正文、ID、原始头或后端异常。默认启动器尚未绑定观测 sink；持久审计和统一日志在后续监控/GM 阶段接入。

## 0.x 迁移及验证边界

旧工程不会自动启用 HTTP。重新生成遵循文件所有权冲突保护；关闭选项后需重新生成，不迁移或删除存储数据。公网 TLS、玩家/租户所有权、RBAC 管理面、GM、热撤销、分布式限流和完整协议客户端均不在本切片。

实际结果见[阶段验收](../../tasks/archive/20261024-data-domain-http-auth/VERIFY.md)。Maven 构建不代替 HTTP 行为验收。真实后端已验证停机/恢复；确定性存储测试验证超时写入竞争，但未注入“数据库已提交且驱动响应丢失”的网络故障，未进行容量长稳测试。
