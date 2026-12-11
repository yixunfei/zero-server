# CSV配置、异步网络RPC与认证JVM监控

PowerShell 示例中的 `$env:ZERO_WORK` 指向你选择的工作目录，`$env:ZERO_DOCKER_ROOT` 指向外部服务数据目录。请按本机环境设置所需变量。

精确profile：`network.handler-rpc-query-config-monitor-v1`，支持TCP、WebSocket和双传输。双端业务工厂借用各进程同一强类型启动快照，完整配置加载先于任何监控、Kafka或业务资源；caller仅一个网络RPC会话，provider仅一个QueryRuntime和监控，无业务监听。实施与证据见[plan025](../../plans/plan025-配置先行的异步RPC与JVM监控组合.md)。

工作台展开“配置、异步RPC与JVM监控”，选择传输、编辑CSV和JVM监控两个schema，并显式应用到空白工程或自身规范设计。两个schema的草稿、错误和回填通过共享编辑器处理；其他设计/来源/额外能力拒绝，不隐式转换旧组合。CLI从`tools/prototype-builder/packages/prototype-infrastructure`执行：

```powershell
dart run tool/generate_network_rpc_config_monitor.dart ../../../.. $env:ZERO_WORK/my-rpc-config-monitor tcp,websocket $env:ZERO_WORK/config-schema.json $env:ZERO_WORK/monitor-schema.json
```

CSV schema预算256KiB、监控schema预算16KiB，沿用既有类型/主键/跨表引用与固定JVM指标契约。运行时CSV加载期间目录须保持静止，逐文件有预算，无总IO硬期限；配置执行域在返回/失败前释放。生成样例CSV受管，实际数据可复制到外部目录。每进程一次加载，同一GameConfig不可变，运行中改CSV不生效，重启重载；跨进程配置版本同步由使用方负责。CSV不是Kafka连接配置、身份/凭据或在线重载入口。

输出为独立Java21/Maven工程。为完整Java验收设置`ZERO_RPC_CONFIG_FILE`为caller安全配置绝对路径，`ZERO_RPC_PROVIDER_CONFIG_FILE`为provider路径；缺前置会明确跳过外部测试。安全材料格式和权限沿用[RPC契约](../rpc.zh-CN.md)及[原网络RPC指南](network-rpc-query-generation.zh-CN.md)。

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies
# 每个进程分别提供自己的ZERO_RPC_CONFIG_FILE和ZERO_MONITOR_BEARER_TOKEN
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcConfigMonitorMain provider config 0
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkRpcConfigMonitorMain caller config 0
```

POSIX classpath用冒号。三个参数为角色、CSV目录、回环监控端口，0自动分配。监控token为32–128位URL-safe，秘密不写schema、CSV、工程或命令。`CONFIG_OK`只给schema摘要/行数，`MONITOR_LISTEN`给监控端口，caller的`BUSINESS_READY`给实际业务端口（未选为-1），provider的`QUERY_REGISTERED`仅本地注册；须真实查询判断consumer/远端是否就绪。回车/EOF或Ctrl+C关闭。

用户新增自己的服务和入口，无需拼装Kafka或线程池：

```java
NetworkRpcConfigMonitorMain.caller(Path.of("config"), callerSettings,
    QueryHandlerServer.SELECTED,
    (config, borrowed) -> new MyCallerService(config, borrowed), 0, token);
NetworkRpcConfigMonitorMain.provider(Path.of("config"), providerSettings,
    config -> new MyProviderService(config), 0, token);
```

工厂在启动线程调用一次，返回线程安全、只读、允许重复、快速返回非空异步阶段的QueryService。caller工厂在监控/RPC取得后、业务监听前调用；provider工厂在配置完整加载后、监控/RPC取得前调用，工厂成功不保证后续绑定成功。用户自有资源自行管理，不转移给组合；避免工厂失败时泄漏自有资源，不在完成回调同步关闭组合。`config()`返回同一快照，关闭后仍可读；关闭后不再使用借用查询接口。默认provider回显。

角色、外部设置、工厂、业务/监控端口和token先校验；配置失败不调用工厂、创建Kafka或开启监控/业务监听。新根只持有配置及既有NetworkRpcMonitorMain；原RpcMonitorMain统一拥有采样器、HTTP和唯一角色会话。监控/工厂/认证/业务绑定失败按原owner反向回滚。先停止业务准入并最多排空3秒、关闭网络/业务执行域及RPC，再关监控/执行器；provider先原5秒RPC排空再关监控。关闭幂等、失败聚合且保留中断，各资源另有期限，不是进程硬退出期限。

`/metrics`、`/health`、`/ready`均需`Authorization: Bearer`。ready仅JVM样本新鲜，broker暂停/断开、业务超时或停止准入期间仍可能200；不是混合业务健康。监控独立1采样器、2HTTP线程/16队列，不占用业务域。observability交付外部Prometheus/Grafana资产，不自动部署。

原协议、3秒RPC期限、64网络在途/64RPC pending、输入4096/成功正文4093UTF8字节，以及取消观察和未知结果契约保持。业务网络未鉴权/TLS，借用同一部署caller身份，仅可信本机；RPC仍SASL_SSL、CA/hostname、PLAIN/ACL、HMAC身份/方法授权。超时/取消/断开不证明远端未执行，无自动重试/本地回退，无全局连接配额/空闲期限或跨分区顺序承诺。

再生成保留新增用户文件，受管修改拒绝；显式切换按ownership移除旧能力贡献。SLF4J API/simple1.7.36单binding、WARN/stderr，不打开DEBUG/TRACE或配置dump。quality保持Checkstyle/PMD/SpotBugs及胶合LINE≥60%/BRANCH≥50%。底层入口不加载CSV，组合运行使用上方ConfigMonitorMain。不接PG/GM/发现/owner、在线重载、任意混装或混合ready，`productionReady=false`。旧源码候选保留原时点，迁移见[0.x说明](../migrations/20261101-network-rpc-config-monitor-composition.zh-CN.md)。
