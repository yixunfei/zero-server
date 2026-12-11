# 2026-10-24 通用 JSON 数据域生成（0.x）

本轮为已确认的通用数据域生成切片增加 `zero-data-json` 和 `data-domain.json-crud` profile。蓝图仍沿用 `architecture.dataDomains`；无需修改 schema 版本。runtime 数据域必须声明 `generationMode=runtime`、`implementationRef=zero-data-json`、已存在的 `componentRef`、存储 provider 和有效区域边界。未绑定实现的 plan 数据域保留为 gap，不会宣称可运行。

`zero-data-json` 暴露可信进程内 `JsonDocumentApi`，支持 create/read/update/delete。写命令使用十进制版本 CAS 与 `operationId` 幂等；严格解析拒绝重复 JSON 字段、超限载荷和非法 Unicode。有界内存实现限制文档数量/字节数并保留删除墓碑。API 不监听网络、不做鉴权；调用方必须在可信服务端边界完成认证和授权。

生成工程 vendor 所选工作树的 `zero-core`、`zero-protocol`、`zero-data`、`zero-data-json` 闭包，并输出 CRUD service 示例、数据域配置、来源 manifest、实现报告及文件所有权。当前生成的 provider 是内存 store。PostgreSQL/MongoDB/Redis 只进入候选解析，因通用数据域 CRUD renderer、连接配置、凭据注入和真实 provider 场景尚未完成，runtime 模式会阻断。

由于项目为 0.x，新增模块坐标 `group.zn.zero:zero-data-json` 与 JSON API 属于破坏性演进范围：下游若自行维护 Maven 模块清单，应加入该模块；依赖 Gson 2.13.2。已生成的工程是源码快照，不会自动获得新模块；需要重新生成或手工移植 vendor 闭包。蓝图 `schemaVersion` 不变，新增属性为可选字段。

验证边界：`mvn -B -ntp -pl zero-data-json -am test` 通过；Dart 应用/基础设施测试与分析通过；生成工程在仓库外 Java 21 Maven 编译通过。模块测试覆盖 CRUD CAS、幂等重放、墓碑、并发胜者、严格 JSON、未知写结果和容量限制。生成工程目前无独立 HTTP/REST transport，也未进行持久化 provider、网络鉴权、部署和生产容量验收。
