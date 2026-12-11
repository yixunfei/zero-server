# 0.x：业务网络到认证RPC查询及期限漂移修复

日期：2026-11-01；版本0.1.2-SNAPSHOT，未发布。

新增network.handler-rpc-query-v1，TCP/WS/双传输以同一caller调用现有QueryService。新NetworkQueryHandler/QueryHandlerServer由原网络owner模板生成，保留旧GreetingService/HandlerServer；不把旧独立网络或RPC蓝图隐式升级。使用[指南](../guides/network-rpc-query-generation.zh-CN.md)。provider仍只创建QueryRuntime，不取得业务网络。

协议ID/版本/帧边界保持910001/v1/8192字节；新profile文本语义为请求原文，成功响应`OK\n`加正文，错误`ERROR\n`加允许的RPC错误码。客户端按首个换行读状态，正文可含换行。成功正文4093UTF8字节，为前缀预留3字节；4094–4096字节远端结果返回CODEC_FAILED，不截断或自动重试。旧profile文本语义不变，不可将旧客户端直接当成新profile客户端。

caller工厂借用QueryService，返回异步QueryService；不暴露RPC资源关闭权限。业务必须快速返回、只读、线程安全、允许重复；用户资源自行管理，组合关闭后不使用借用接口。网络未认证，所有网络请求使用部署caller身份，不是玩家权限透传/租户隔离。SASL_SSL/ACL/HMAC保护RPC链路，不能代替网络业务鉴权。

关闭先停止网络准入并有界排空、关网络/执行域，再释放RPC；超时、取消、断开和关闭不证明远端未执行，provider可能继续工作，不自动重试/回退。provider保持分区内有序，慢阶段可阻塞同分区后续请求；不承诺跨连接独立执行或全局顺序。

## 既有Kafka RPC工程的修复迁移

真实异步接入暴露KafkaRpcTimeoutWheel按固定延迟推进tick，Windows调度/扫描延迟累加后会拖长请求期限。改为一个固定速率任务，延迟后串行追赶，不新增线程或逐请求定时任务。新回归在旧代码复现失败，修复后验证见plan022；调度器停顿仍不等于硬实时保障。

这改变所有包含zero-rpc-kafka的来源内容及摘要。原绑定蓝图继续拒绝来源漂移，不能自动修改digest。需要修复时审阅本变更，在新目录从相同需求显式生成、核对新来源摘要，再迁入用户自有文件；不要编辑受管vendor/伪造摘要。原候选归档不覆盖，已有工程可继续持有旧版本但不包含此修复。非RPC来源的旧PG/配置持久监控代表工程逐字节保持。

验证命令、四工程quality、真实双端/故障/关闭、用户扩展/再生成、工具回归/守卫与未验证边界见[plan022](../../plans/plan022-业务网络接入认证RPC只读查询.md)。productionReady=false，无PG/监控/发现/owner、容量/长稳/生产SLO承诺；未提交或发布。
