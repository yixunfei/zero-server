# 异步网络RPC与CSV启动配置

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。

精确profile：`network.handler-rpc-query-config-v1`。在现有认证只读RPC业务入口中注入生成的强类型CSV快照，支持TCP、WebSocket及双传输。caller/provider是独立进程，各自完整加载一次配置包；不承诺跨进程配置版本同步。实施与验证记录见[plan024](../../plans/plan024-异步网络RPC与CSV启动配置组合.md)。

在工作台展开“异步网络RPC与CSV启动配置”，选择传输并编辑schema，应用到空白工程或本组合设计。已有其他设计、来源或额外能力会明确拒绝。CLI从`tools/prototype-builder/packages/prototype-infrastructure`执行：

```powershell
dart run tool/generate_network_rpc_config.dart ../../../.. $env:ZERO_WORK/my-rpc-config tcp,websocket $env:ZERO_WORK/config-schema.json
```

输出为独立Java21/Maven工程。设置`ZERO_RPC_CONFIG_FILE`指向caller安全配置绝对路径；完整Java验收还需要`ZERO_RPC_PROVIDER_CONFIG_FILE`指向provider配置，缺失会明确跳过外部测试。安全材料格式、SASL_SSL/CA/hostname、PLAIN/ACL及HMAC权限沿用[RPC查询指南](../rpc.zh-CN.md)。不要把密码/身份密钥写入schema、CSV、工程、URL或命令参数。

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies
# 每个进程分别设置自己的ZERO_RPC_CONFIG_FILE
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcConfigMain provider config
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcConfigMain caller config
```

POSIX classpath分隔符用冒号。参数为角色及CSV目录。`CONFIG_OK`给schema摘要/总行数，caller的`BUSINESS_READY`给所选回环实际端口，未选为-1；provider的`QUERY_REGISTERED`仅表示本地注册，需要真实请求判断链路。回车/EOF或Ctrl+C关闭。

组合先校验角色、参数和端口，再完整校验所有CSV表、字段、主键及跨表引用，然后才创建角色会话或业务监听。加载期间目录须保持静止；逐文件有预算，无总IO硬期限。加载执行域在返回/失败前关闭。生成样例是受管文件，实际业务配置可复制到外部目录；运行中修改CSV不会改变已发布快照，重启才重载。CSV不是Kafka连接配置或身份轮换入口。

业务新增自己的文件并通过具名方法接入，无需创建Kafka客户端、连接池或线程池：

```java
NetworkRpcConfigMain.caller(Path.of("config"), callerSettings,
    QueryHandlerServer.SELECTED,
    (config, borrowed) -> new MyCallerService(config, borrowed));
NetworkRpcConfigMain.provider(Path.of("config"), providerSettings,
    config -> new MyProviderService(config));
```

工厂在启动线程调用一次，借用同一个`GameConfig`；caller还借用`QueryService`。返回线程安全、只读、允许重复、快速返回非空异步阶段的服务。默认provider回显。配置可跨线程并发读，关闭后仍可读；关闭后不能继续使用借用的查询接口。用户自有资源自行管理，不在完成回调同步关闭组合。

caller仅一个既有`NetworkRpcQueryMain`持有RPC/网络；provider仅一个`QueryRuntime`且无业务监听。配置失败不调用工厂或创建Kafka/业务资源；工厂/绑定失败反向回滚。关闭先停网络准入并最多排空3秒再释放RPC，provider沿用原5秒排空，失败保留且不清除中断。超时、取消、断开或关闭不证明远端未执行，不自动重试或回退。

业务协议、异步预算、响应字节边界及取消观察契约沿用[网络RPC指南](network-rpc-query-generation.zh-CN.md)：64网络在途/64RPC pending、3秒期限；成功文本`OK\n`加最多4093UTF8字节正文，失败`ERROR\n`加已知RPC错误码。网络本身无鉴权/TLS，所有请求使用同一部署caller身份，只用于可信本机。无全局连接配额、空闲期限或跨分区顺序承诺。

再生成保留新增用户文件，受管文件手改拒绝；显式切换移除旧组合贡献。quality保留Checkstyle/PMD/SpotBugs及胶合LINE≥60%/BRANCH≥50%。SLF4J API/simple1.7.36单binding、WARN/stderr，不启用DEBUG/TRACE输出凭据。CSV传递源码含日志/监控模块，但本组合不创建监控采样器/HTTP或索取token。不接入PG/GM/发现/owner，无在线重载、任意混装或生产容量承诺；`productionReady=false`。旧24profile源码候选保留原时点，迁移见[0.x说明](../migrations/20261101-network-rpc-config-composition.zh-CN.md)。
