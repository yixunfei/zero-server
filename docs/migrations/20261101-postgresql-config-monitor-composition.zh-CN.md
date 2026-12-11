# 0.x：配置、持久数据与监控生命周期组合

日期：2026-11-01；版本0.1.2-SNAPSHOT，未发布。

新增显式network.handler-postgresql-config-monitor-v1与NetworkPostgresqlConfigMonitorMain；运行参数为CSV目录、监控端口。旧PG、PG监控、PG配置蓝图不会自动升级，原入口和输出保持；需要新组合时在空白工程或新组合自身规范设计中一次选择TCP/WS和双schema，再显式生成/切换。绑定后不允许用未绑定用例覆盖设计。

业务工厂由PG单参数API工厂改为配置/API双参数工厂，另传监控端口和外部token；迁移时新增用户文件、复用原服务逻辑并通过新工厂接入，勿修改受管Main或自行拼接多个main/池。实际CSV建议复制到外部目录；运行时修改不刷新快照，重启才加载新配置，原文档/墓碑持久格式和协议不变，无数据迁移。

完整参数和CSV校验先于监控/PG；其后复用PG监控owner，先监控再池/数据探测/工厂/业务监听。关闭先业务排空和池，再监控。失败反向清理，不撤销已提交数据；WRITE_UNKNOWN仍需先查询原键，不重发写或回退内存。监控ready仅JVM样本新鲜，数据库故障可仍200，不得据此判定业务健康。

来源闭包为既有PG/网络加CSV/监控，唯一池/业务网络和配置加载，无新runtime模块。监控token、PG密码仍外部读取，不进入schema/生成文件；SLF4J2.0.17单binding。新增用户文件保留，受管冲突拒绝；旧24profile候选未重打包，productionReady=false。

使用与预算见[指南](../guides/network-postgresql-config-monitor-generation.zh-CN.md)。验证状态及命令以[plan021](../../plans/plan021-配置持久数据与监控生命周期组合.md)为准：三传输独立quality、真实配置/持久业务/认证监控/故障/关闭、用户扩展保护、旧输出比较、全工具与守卫分别记证，不以源码存在或跳过测试代替验收。未承诺全新缓存、物理Ctrl+C或生产SLO。
