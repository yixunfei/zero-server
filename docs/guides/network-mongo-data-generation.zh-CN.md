# TCP/WebSocket 业务与 MongoDB 文档

当前工作树提供显式 `network.handler-mongo-data-v1`。实现、验收和候选状态分别记录在 [plan026](../../plans/plan026-prototype-builder交付候选收敛.md)；本指南不表示整个交付候选或生产部署已通过。`productionReady=false`。

## 选择与生成

桌面在空白工程的“项目与需求”页选择 TCP、WebSocket 或两者，然后添加“TCP/WebSocket业务与MongoDB文档组合”。审查页使用共享准入规则；来源尚未选择时显示待绑定/核验。选择实际源码目录和输出目录后，才会核对源码、绑定和文件所有权并写入工程。

命令行在 `tools/prototype-builder/packages/prototype-infrastructure` 运行，路径换成自己的绝对路径：

```powershell
dart pub get --enforce-lockfile
dart run tool/generate_network_mongo_data.dart <source-root> <new-output> both
# 第三个参数也可以是 tcp、websocket 或 tcp,websocket。
```

再次生成保留原设计时，可加第四个参数 `<output>/blueprint.json`。所选传输必须与蓝图精确一致，已绑定来源发生变化仍会拒绝；审阅差异后应在新目录重新绑定和验收，不能只改摘要。

这条方案只有业务网络和通用 Mongo 文档。UDP/KCP、HTTP、钱包、其他数据库、CSV、RPC 和监控需各自明确支持的组合；当前方案不会静默混入它们。未选传输不监听。

## 独立构建与运行

生成工程带固定第三方依赖及所需框架源码，不需要安装父 checkout 的 SNAPSHOT。在工程目录执行：

```powershell
mvn -B -ntp -Pquality clean verify dependency:copy-dependencies
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.NetworkMongoDataMain
```

构建的真实 provider 测试和运行前都需设置 `ZERO_MONGO_URI`、`ZERO_MONGO_DATABASE`。从工程外受限文件读取并放入当前进程环境；不要把值写进蓝图、源码、参数、日志或交付包。没有缺省本机库。库名允许 1–63 个 ASCII 字母、数字、下划线或连字符，首字符为字母或数字。应用账户需对自己的测试库读写，普通运行不需要管理员。

就绪输出 `BUSINESS_READY tcp=... websocket=...` 给出实际回环端口；失选传输为 -1。按回车或 stdin EOF 有序关闭，正常退出码为 0。Linux/macOS 类路径分隔符使用 `:`。

## 文档与生命周期契约

- 默认域为 `documents`，namespace 为 `mongo-v1`。JSON 请求支持 create/read/update/delete、版本 CAS、最后一次相同 operationId 回放和墓碑；不提供历史收据或跨文档事务。
- 业务协议沿用 910001/version1/flags0，关联号加严格 UTF-8 文本；TCP 长度前缀，WebSocket binary `/business`。完整帧最多 8192 字节，默认文档请求最多 2048 UTF-8 字节，响应最多 4096 字节。
- 一个组合根拥有一个 Mongo client、共享网络 IO 和跨连接/传输 64 个在途预算。每服务端最多 8 个业务连接、最多 2 个并行建连；驱动监控连接另计。等待、选择、连接、socket 和单操作总期限受 2 秒预算约束，不把它解释成整个进程的硬退出期限。
- 启动先校验配置、实际认证读取，再创建用户业务并监听。失败反向回收；关闭先封准入和排空网络业务，再关闭 client。工厂借用 API，不转移资源所有权。
- 驱动读写自动重试关闭，拒绝未确认写；不自动换 provider、重发写入或回退内存。远端断连、超时或 `WRITE_UNKNOWN` 可能已提交，应查询原键并保留原意图标识。响应过大也保守返回未知，不能解释成未写入。

## 用户扩展与再生成

在用户包新增自己的服务和 Main，以生成根提供的工厂接入：

```java
try (var app = new NetworkMongoDataMain(
        HandlerServer.SELECTED,
        NetworkMongoDataMain.readSettings(),
        api -> new MyDocumentService(api)::handle)) {
    // api 由组合根管理；MyDocumentService 只实现业务规则。
    System.in.read();
}
```

完整构造器还可指定独立 domain/collection（1–48 个 ASCII 标识字符，首字符为字母），供受控测试隔离数据。同步文档调用由受管业务域执行，用户不创建线程池或中间件客户端。

用户新增文件在再生成后保留；手改受管文件会拒绝覆盖，切换方案移除失选的受管贡献。切换到不含 Mongo 的方案不会替用户改写仍引用 Mongo API 的用户代码，应先审阅并适配自己的入口。

## 正式验收入口

在 infrastructure 包执行 `dart run tool/run_network_acceptance.dart <settings.json> <new-evidence-directory>`。settings 中 `generatedDirectory` 和可选 `environmentFile` 必须为绝对路径，环境文件须在工程及证据之外，仅包含选中 provider 的两项 `ZERO_MONGO_*`。证据目录必须全新；先按上述命令构建，入口不代替 quality。

默认检查真实 CRUD/CAS/回放/墓碑、共享 API、非法线缆、重启、配置拒绝、自然退出及端口释放。用户入口可加 `userMainClass`；可选 `userCheck` 含 `request`、`expectedResponse`，只在首个选中传输发送一次，避免重复有副作用业务，报告只存长度和摘要。

显式隔离故障另有两种互斥设置：`fault` 用完整容器 ID、context、Compose project/service 精确暂停与恢复；暂停时写前置读取失败记 `READ_FAILED`。`mongoCommitFault` 额外引用外部管理配置，仅在启用测试命令的隔离 Mongo 使用唯一 appName 的单次 update/writeConcernError，验证 `WRITE_UNKNOWN` 后同进程及重启读到提交数据。它遵循 [MongoDB 官方 failCommand 说明](https://github.com/mongodb/mongo/wiki/The-failCommand-fail-point)，不用于生产实例。管理员 URI 仅经受保护文件和 stdin 传入，不进入参数或报告；已有活跃外部 failpoint 会拒绝，取消/失败也必须核验恢复。

这些报告分别记 passed/failed/cancelled/not-executed。默认成功不外推管理员故障、用户工厂替换、性能或生产容量；详细当前证据与未验边界以主 plan 为准。
