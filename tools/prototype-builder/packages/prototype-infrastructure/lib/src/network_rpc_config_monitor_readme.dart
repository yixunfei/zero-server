import 'rpc_query_templates.dart';

const networkRpcConfigMonitorReadme = r'''# CSV配置、异步网络RPC与认证JVM监控

Java21/Maven精确network.handler-rpc-query-config-monitor-v1，支持TCP/WS/双传输。外部提供ZERO_RPC_CONFIG_FILE（当前角色的绝对properties路径）与ZERO_MONITOR_BEARER_TOKEN（32–128位URL-safe），秘密不写工程/schema/CSV或命令。执行 `mvn -B -ntp -Pquality clean verify dependency:copy-dependencies`；完整生命周期测试需caller配置及ZERO_RPC_PROVIDER_CONFIG_FILE，缺前置明确跳过，不能视为完整通过。
在各自终端设置环境后运行：
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcConfigMonitorMain provider config 0`
`java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcConfigMonitorMain caller config 0`
POSIX用冒号。参数为角色、CSV目录、回环监控端口（0自动分配）。CONFIG_OK只给schema摘要/行数，MONITOR_LISTEN给监控端口；caller另给BUSINESS_READY，未选为-1；provider仅QUERY_REGISTERED，无业务监听。注册/监听不证明consumer或远端就绪，须真实只读健康查询。回车/EOF或Ctrl+C关闭。

角色/外部安全配置/业务及监控端口/token/工厂先校验，再完整加载所有CSV表、字段、主键和跨表引用，最后才取得监控/Kafka/业务资源。加载期间目录须保持静止，逐文件有预算，无总IO硬期限；加载执行域返回/失败前关闭。每进程只加载一次，GameConfig是同一强类型不可变快照，运行中修改CSV不生效，重启重载；跨进程版本同步由使用方负责。样例CSV受管，实际数据可复制到外部目录。CSV不是Kafka连接配置、凭据或在线配置。

用户新增自己的文件和入口，通过具名方法接入：
`NetworkRpcConfigMonitorMain.caller(Path.of("config"), callerSettings, QueryHandlerServer.SELECTED, (config, borrowed) -> new MyCallerService(config, borrowed), 0, token)`
`NetworkRpcConfigMonitorMain.provider(Path.of("config"), providerSettings, config -> new MyProviderService(config), 0, token)`
工厂启动线程调用一次，借用同一GameConfig，caller另借用QueryService；返回线程安全、只读、允许重复、快速返回非空阶段的服务。默认provider回显。caller工厂在监控/RPC取得后且业务监听前调用，provider工厂在CSV加载后且监控/RPC取得前调用；因此provider工厂成功不保证后续监控绑定成功。用户自有资源自行管理，不转移给组合；不要在工厂中泄漏自有资源，不在完成回调同步关闭组合。config()关闭后仍可读，借用查询接口关闭后不得使用。

新根只持有配置和原NetworkRpcMonitorMain，由原RpcMonitorMain统一拥有监控及唯一角色会话。caller唯一NetworkRpcQueryMain持有网络/RPC，provider只有QueryRuntime。配置失败不启动监控/会话或调用工厂；工厂/资源/绑定失败反向回滚。关闭先停网络准入、最多排空3秒并释放网络/RPC，再关监控及执行器；provider沿用5秒RPC排空后关监控。失败聚合、幂等且保留中断，各资源另有期限，不是进程硬退出期限。
/metrics、/health、/ready均需Authorization: Bearer；ready只表示JVM采样新鲜，Kafka暂停、断开或业务失败时可仍200。监控独立1采样器、2HTTP线程/16队列，不占用业务执行域；observability只交付外部Prometheus/Grafana资产，不自动部署。

保持原网络910001/v1/flags0/无扩展、关联号及严格UTF8；TCP四字节长度，WS binary路径/business；帧8192/输入4096UTF8字节。成功`OK\n`加最多4093字节正文，失败`ERROR\n`加已知RPC错误码，按首个换行分隔；超大结果CODEC_FAILED，不截断或重试。共享64业务在途/64RPC pending、3秒RPC期限、1接入/2网络IO线程，TCP队列16帧/8192字节，无全局连接配额/空闲期限。取消观察/断开不提前释放真实工作预算；慢provider阶段可阻塞同分区后续请求。超时/取消/关闭不证明远端未执行，无自动重试/本地回退。
RPC仍为SASL_SSL、CA/hostname、PLAIN/ACL和HMAC身份/方法授权；业务网络未鉴权/TLS，所有请求借用同一部署caller身份，仅可信本机样例，不是玩家/租户身份透传。

再生成保留新增用户文件，受管修改拒绝，显式切换按ownership移除旧能力贡献。SLF4J API/simple1.7.36单binding，默认WARN/stderr，不启DEBUG/TRACE或配置dump。quality保持Checkstyle/PMD/SpotBugs及胶合LINE≥60%/BRANCH≥50%。底层NetworkRpcMonitorMain/RpcMonitorMain不加载CSV，本组合运行用上方ConfigMonitorMain，不拼接多个main。无PG/GM/发现/owner、在线重载或混合ready，productionReady=false，无容量/长稳/SLO承诺。

原RPC安全配置和组件说明如下：
''' +
    rpcQueryReadme;
