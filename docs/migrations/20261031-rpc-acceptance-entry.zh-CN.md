# 0.x 认证RPC专项验收入口（未发布）

本次为工具交付增量，不改变 `rpc.kafka-query-v1` 的蓝图schema、生成受管文件、Java API、依赖、协议、配置字段、3秒业务期限、64在途预算或认证/未知结果语义。quality门槛保持原值，无数据库迁移。

## 新入口及副作用

- `tool/prepare_rpc_acceptance.dart <仓库> <新provider目录> <新caller目录>`：在两个显式的新仓库外目录调用既有生成服务，再添加用户自有 `example.rpcacceptance.CustomProvider`、`InteractiveCaller` 和provider本地业务测试。提前检查两个输出均不存在且互不嵌套；已有工程不覆盖。部分写入失败保留实际目录，不自动删除用户数据。
- `tool/run_rpc_acceptance.dart <settings.json> <新证据目录>`：只读两份已构建工程及外部材料，输出测试输入、脱敏日志和报告；不修改外部配置，不创建/更新账户，不构建，不自动启动Kafka。配置字段与示例见[工具README](../../tools/prototype-builder/README.md#认证rpc专项验收s6)。
- 可选fault必须显式给出本机Docker context、完整容器ID及Compose project/service，校验已运行/未暂停后只pause/unpause同一容器。finally恢复，清理仅处理本次创建的Java PID；不使用全局taskkill/stop/prune。结束环境停启由操作者按隔离文档处理。

工具接受文档约定的简单UTF-8 `key=value`配置，路径用正斜线，password采用无转义base64url；这项验收前置不改变Java原有配置解析行为。材料只读取到内存用于期限和日志脱敏，报告保存路径/摘要/期限，不保存口令/HMAC。已有负向材料显式引用；缺项写not-executed，既有broker证书不会被工具替换。

## 运行与报告

先按生成README对两端运行quality及runtime依赖复制；使用已有缓存时可另跑 `mvn -o ...`，不要宣称全新缓存离线。再运行上述入口。prepare的用户文件不纳入ownership，普通 `generate_rpc_query.dart`再生成保留它们；受管编辑和来源漂移按原契约拒绝，不删除ownership或静默重绑。

真实场景覆盖原回显/载荷与认证、无provider、双端用户扩展、业务错误、慢请求的caller期限与provider真实在途、pending清空、自然关闭。提供fault时另验已运行caller遇断开、恢复后同进程显式新调用。未提供的负向/故障场景不能从整体passed推导已验证。

报告schema `zero.prototype.rpc-acceptance` / 1.0.0，含profile、角色、工作目录、来源/蓝图/用户文件摘要、配置引用、命令、退出码、日志、阶段状态及未执行的构建/缓存边界。失败也保存报告。退出码0通过所选场景、1失败、2参数错误/已有证据、130取消且完成清理；清理/恢复失败返回1。Ctrl+C与显式cancel共用清理路径；外部强杀不能保证finally或报告。Windows强制停止不能冒充优雅关闭，正常场景单独验证自然退出。

S4的可信CA+错误主机名broker证书替换只保留旧证据；若要复验，先在隔离环境准备相应端点并显式提供 `hostname-mismatch`负向caller配置，工具不改server.properties。没有此材料会明确记未执行，不删除历史需求或关闭TLS校验。

## 验证记录

本批具体命令、退出码、报告、环境恢复及限制见 [plan006](../../plans/plan006-认证RPC专项验收入口复用.md)。S4旧报告保留原日期；本次不把历史结果写成新验收，不承诺生产性能、HA或完整SPI故障覆盖。
