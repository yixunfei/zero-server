import 'rpc_query_templates.dart';

const networkRpcConfigReadme = r'''# 异步网络RPC与CSV启动配置

Java21/Maven精确network.handler-rpc-query-config-v1。构建 `mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`。
完整验收需ZERO_RPC_CONFIG_FILE指向caller安全配置绝对路径，ZERO_RPC_PROVIDER_CONFIG_FILE指向provider配置；缺失会明确跳过外部测试，不以跳过代替通过。
运行时分别设置各自ZERO_RPC_CONFIG_FILE，再运行：
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcConfigMain provider config`
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcConfigMain caller config`
POSIX classpath用冒号。参数为角色及CSV目录。CONFIG_OK仅输出schema摘要/行数；caller的BUSINESS_READY给实际回环端口，未选为-1；provider的QUERY_REGISTERED仅本地注册，不证明consumer已就绪。回车/EOF或Ctrl+C关闭。

全部表/类型/主键/跨表引用完整校验后才创建Kafka会话/业务监听。每个进程加载一次、发布同一不可变GameConfig；加载期间目录须保持静止，逐文件有预算，无总IO硬期限。配置加载执行域返回/失败前释放。CSV变更仅在重启后生效；不是Kafka连接配置、身份或凭据，不支持在线重载。样例CSV受管，实际配置可复制到外部目录。caller/provider是独立进程快照，可选择相同配置包，但不承诺跨进程版本同步。

用户新增入口通过以下具名方法注入强类型配置：
`NetworkRpcConfigMain.caller(Path.of("config"), callerSettings, QueryHandlerServer.SELECTED, (config, borrowed) -> new MyCallerService(config, borrowed))`
`NetworkRpcConfigMain.provider(Path.of("config"), providerSettings, config -> new MyProviderService(config))`
工厂在启动线程调用一次；返回线程安全、只读、允许重复且快速返回非空CompletionStage的QueryService；默认provider回显。config()返回同一快照、关闭后仍可读；借用QueryService关闭后不得使用，用户自有资源自行管理，不在完成回调同步关闭组合。
caller唯一NetworkRpcQueryMain持有网络/RPC；provider仅一个QueryRuntime，无业务监听。全部参数/角色先校验；配置无效不调用工厂或取得Kafka/业务资源。工厂/绑定失败反向回滚，先停止网络准入并最多排空3秒再关RPC，provider沿用5秒排空，失败聚合且保留中断。超时/取消/断开不证明远端未执行，无自动重试/本地回退。

保持原业务协议910001/version1/flags0/无扩展，payload为大端int64关联号+严格UTF8。TCP四字节长度前缀，WS binary路径/business，帧8192/文本4096UTF8字节。成功为`OK\n`加最多4093字节结果，失败为`ERROR\n`加已知RPC错误码；客户端按第一个换行分隔，保持关联号。网络未鉴权/TLS，借用同一部署caller身份，仅可信本机样例。
共享1接入/2IO线程、64业务在途、64RPC pending及3秒期限；TCP顺序队列16帧/8192字节，无全局连接配额/空闲期限。慢只读工作可阻塞同分区，观察取消不释放真实工作预算。RPC仍为SASL_SSL、CA/hostname校验、PLAIN/ACL、HMAC身份/方法授权，秘密仅外部文件。

新增用户文件再生成保留，手改受管文件拒绝；显式切换按ownership移除旧组合文件。quality保持Checkstyle/PMD/SpotBugs和胶合LINE≥60%/BRANCH≥50%。SLF4J API/simple1.7.36单binding、WARN/stderr，勿启DEBUG/TRACE泄漏秘密。CSV传递源码含zero-log/monitor但不启监控采样/HTTP、不索取监控token；无PG/GM/发现/owner，productionReady=false，无容量/长稳/SLO承诺。

底层NetworkRpcQueryMain/RpcQueryMain是独立组件入口，不加载CSV；本组合运行使用上方ConfigMain。以下为原RPC组件参考：
''' +
    rpcQueryReadme;
