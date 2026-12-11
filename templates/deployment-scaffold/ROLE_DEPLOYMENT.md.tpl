# 进程角色与外部适配

选择：`__WIZARD_ARCHITECTURE_ID__`。`config/topology.properties` 定义唯一 center 和逻辑节点。
每个角色使用独立 JVM，同一构建制品共享 DTO 与 BO；应用在 `DeploymentAdapter` 中按角色装配。

运行应用 adapter：

```text
java -cp <application-and-dependencies> __PACKAGE__.DeploymentRoleMain config/topology.properties center <trusted-adapter-class>
java -cp <application-and-dependencies> __PACKAGE__.DeploymentRoleMain config/topology.properties logic-1 <trusted-adapter-class>
```

未提供 adapter、未知角色、重复角色或非法调用预算均在创建外部资源前失败。
adapter 必须使用独立实例 ID、consumer group、reply topic；传播 traceId、deadline 和服务身份，
拒绝迟到请求，处理幂等注册、心跳和 drain/unregister。`DeploymentRegistry` 提供有界本地状态及 incarnation 校验；
它不代替分布式 ownership、持久历史、租约、分区策略或自动故障接管。

`mvn test` 的 `DeploymentProcessesTest` 启动两个（center-logic）或三个（cluster）真实 JVM，
通过仅在测试 classpath 中提供的 loopback adapter 验证注册、心跳、trace/deadline、撤销及资源关闭。
测试 adapter 使用每次随机控制密钥和临时端口，不进入应用制品；这不是 Kafka/Nacos 连接证据。
生成的业务模板 smoke 仍是独立单进程验证，不声称业务已完成跨服迁移。

正式 adapter 的依赖与其他选择见 `ADAPTER_CONTRACTS.md`；部署凭证由外部注入。
测试使用本地超时和拒绝路径。真实 broker、discovery、ownership、网络分区、容量及灾备须另外验收。
