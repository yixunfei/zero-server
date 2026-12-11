# 0.x RPC第三方诊断日志交付（未发布）

适用 `rpc.kafka-query-v1`。修复Kafka客户端只有SLF4J API、无binding而回退NOP的问题；不改变RPC接口/协议、3秒业务期限、身份/授权、未知结果或资源关闭语义。没有新增框架模块/线程、文件sink或日志服务。

## 输出与依赖变化

- 应用POM新增runtime的 `org.slf4j:slf4j-api:1.7.36` 和 `org.slf4j:slf4j-simple:1.7.36`。前者与Kafka 4.2.0现有传递API一致，不升级至SLF4J2，不加入JUL/Log4j桥。
- 新受管文件 `src/main/resources/simplelogger.properties`，默认WARN写stderr，保留时间、线程和logger名；避免INFO下Kafka完整配置输出。Maven正常复制到target/classes，不依赖开发者checkout路径。
- `reports/rpc-implementation.json` 新增runtimeDependencies与diagnosticLogging（provider/版本/配置/目标/默认级别/TraceId边界）；源码来源仍是原10模块，`repository-source.json`不伪造新的vendor依赖。实际第三方JAR/树摘要在本批验证报告。
- 原绑定主类与蓝图schema不变；新增资源进入ownership，手改拒绝覆盖、切换离开RPC移除该资源及两个运行依赖，用户文件保留。

共享贡献仍保留账号组合的原INFO配置；RPC单独用WARN。贡献前拒绝应用根已声明的org.slf4j依赖，以及已知的logback-classic、log4j-slf4j-impl、log4j-slf4j2-impl，避免双binding；不对用户生成后自行添加的任意传递日志实现作完整供应链保证。

## 升级与诊断边界

保存原工程，在副本/新目录重新生成并审阅POM、配置和manifest，再运行quality及真实认证场景。来源快照相同可沿用原绑定；真实来源漂移仍必须审查/重绑。已改受管文件不能通过删除ownership强制升级，不自动删除用户添加的JAR或绑定。

stderr是第三方诊断路径；业务稳定标记仍为 `QUERY_OK/QUERY_FAILED ZERO-RPC-*`，slf4j-simple不自动附加框架TraceId或映射库错误为ZERO错误码。密码/JAAS/HMAC和业务payload不应写入用户日志。simple不是通用脱敏器；系统属性可覆盖级别，开启DEBUG/TRACE或更换实现后的安全范围需重新验证，本次默认WARN的测试不能覆盖这些定制。

S6运行验收工具识别两端manifest均声明diagnosticLogging后，额外检查原始子进程输出无NOP/多绑定或Kafka配置dump；原有raw秘密检查仍在，保存日志后的脱敏不能冒充原始输出安全。旧manifest没有该声明则新检查保持not-executed，不把历史产物标为已验证。

## 验证

实际命令/退出码、在线离线与缓存边界、单一factory/依赖树/JAR摘要、原始日志、再生成与切换、环境停止及未验项见 [plan007](../../plans/plan007-RPC第三方诊断日志交付.md)。hostname-mismatch本批未重跑，不改变原TLS契约。未发布或部署，不声明生产容量或任意日志SPI安全。
