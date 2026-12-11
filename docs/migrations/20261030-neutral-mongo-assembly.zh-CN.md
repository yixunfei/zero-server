# 通用Mongo与业务实现隔离（2026-10-30，未发布）

## 制品变化与迁移

- 通用 `zero-data-mongo` 不再依赖 `zero-game-persistence`，只交付中立Mongo Adapter/envelope store/连接与健康检查。8个钱包事务/Outbox/投影类移动至 `group.zn.zero:zero-game-persistence-mongo:0.1.2-SNAPSHOT`，原Java包`group.zn.zero.data.mongo.wallet`、方法和实现内容保持；没有兼容转发壳或数据库格式变更。
- Maven直接使用MongoWalletTransactions/Outbox等钱包类的消费者增加新制品依赖；只使用通用MongoDataAdapter/DriverEnvelopeStore的消费者继续依赖zero-data-mongo，无需增加游戏依赖。业务组合根同时使用中立Adapter时显式依赖二者。重新构建建议从`mvn clean verify`开始，避免移动后旧target报告/空目录混淆归属。
- 钱包生成profile显式纳入新模块；普通账号/房间与通用文档不自动选择钱包模块。通用Mongo不再通过排除wallet包/业务依赖构造裁剪快照。外部依赖清单与POM共用严格去重和冲突检查。

## 生成工程与绑定来源

1. 先备份旧输出、用户扩展及蓝图，不覆盖手工改动的受管文件。
2. 原vendor工程继续保持原时点快照；要采用新模块，重新审阅当前来源闭包与迁移差异，从未绑定需求蓝图生成到新目录，再迁移用户所有文件。
3. 只有绑定后蓝图时，在副本中明确审阅并解除旧`repository.working-tree` artifact，以及其`artifactRef`对应的生成bindings，保留其他设计/来源/绑定；重新导入、审阅新计划后选择当前仓库生成到新目录。工具仍拒绝来源摘要漂移，不自动修改快照、不强行覆盖受管文件。
4. 新生成的Mongo进程内与HTTP工程均提供真实provider JUnit及标准quality。测试前明确配置Mongo URI/数据库；HTTP另需鉴权文件、写token和只读token，授权所选domain。运行`mvn -Pquality clean verify`，原Checkstyle/PMD/SpotBugs/JaCoCo阈值不降低。

## 配置与生命周期

- 独立Mongo服务在创建client前强制要求显式URI/数据库（原system property或对应环境变量）；不再隐式采用框架本机默认地址/库。HTTP入口继续原环境变量前置条件；框架MongoDriverSettings默认API本身保持。
- 保留驱动延迟连接语义：配置正确不代表服务可达，真实操作不可达返回既有READ-FAILED等错误，不伪装NOT-FOUND或回退至内存。非法启动配置或HTTP绑定失败继续回滚自有资源。
- HTTP关闭保留首个失败及中断原因，把后续失败加入suppressed，并将原始原因附到最终关闭异常；不再由后续关闭失败覆盖前面的错误。不改变正常请求、资源预算和未知写结果语义。
- 未选Mongo的内存HTTP样本在完全移除Mongo环境变量时仍可运行；未知provider/组合继续写前阻断。

无数据库数据迁移、旧账户重置、生产HA/长稳或全新缓存承诺。真实测试使用新建隔离Mongo副本集与standalone，不修改旧环境。需求、验证命令、退出码和限制见 [plan003](../../plans/plan003-数据provider中立装配.md)。
