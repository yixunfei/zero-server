# 本机维护开关工程生成

Flutter在项目与需求中展开本机维护开关，应用配置后在组合审查选择来源仓库和独立输出目录。保存/导入蓝图与CLI共用严格准入，不支持其他profile组合。

CLI在 tools/prototype-builder/packages/prototype-infrastructure 执行：

```text
dart run tool/generate_gm.dart <来源仓库> <输出目录> <schema.json>
```

schema为 {} 或 {"httpPort":0}，端口整数0–65535，最多16KiB；未知/重复键、越界、非整数拒绝。凭据不属于schema。


Java 21 / Maven 独立工程。执行 mvn test package dependency:copy-dependencies，然后在本工程目录启动：
java -cp "target/classes;target/dependency/*" group.zn.zero.prototype.gm.GmMain 0
Unix 将 classpath 分隔符改成冒号。可选第二参数为1–3600运行秒数，省略或0持续运行。

运行环境必须提供两个不同的 ZERO_GM_OPERATOR_TOKEN / ZERO_GM_REVIEWER_TOKEN，均为32–128个ASCII字母、数字、下划线或减号。不写入蓝图、命令参数、产物或日志。启动输出 GM_LISTEN 127.0.0.1:端口。

所有端点需要 Authorization: Bearer 运行凭据。GET /gm/maintenance 查看 mode/revision；GET /probe/traffic 在OFF返回200 TRAFFIC_ACCEPTED，在ON返回503 MAINTENANCE_ACTIVE。GET /gm/audit?offset=0&limit=20 查询按time/eventId排序的脱敏记录，limit 1–50。无query时默认20条。

POST /gm/operation 使用 Content-Type: application/json，必填字符串 traceId、correlationId、idempotencyKey、command、target及布尔dryRun。target固定server。禁止未知/重复字段、身份声明和隐式布尔转换。

1. reviewer请求 command=/maintenance approve ON reason 0 change-1，使用独立idempotencyKey=approval-1、dryRun=false；取得result.data.approvalToken和secondReviewer。reason可用双引号包含空格，仅接受1–120个ASCII字母数字、空格及 .,_-，不可全空白。
2. operator请求 command=/maintenance set ON reason 0，idempotencyKey=change-1，携带上一步approvalToken和secondReviewer，先dryRun=true再false。预演无维护变更、不核销、不完成幂等。
3. GET probe观察拒绝。关闭维护时重新审批OFF、当前revision及新的幂等键，再执行；probe恢复接受。

审批引用绑定主体local-operator、reviewer、server、解析命令、完整参数、revision和幂等键，10分钟有效，4096条上限，成功CAS时一次核销。验证不消费，可在有效期内重放同请求。幂等终态10分钟，4096容量；过期/重启不保证重放，客户端禁止对UNKNOWN盲重试。审批结果有副作用（签发引用），其dry-run不签发。

重启维护回OFF/revision0，旧审批和幂等失效。审计var/gm-audit.jsonl恢复只读查询索引，不恢复业务。最多10000条/10MiB/每行16KiB，损坏或尾部部分行启动失败；满容量不轮转，需停服并明确保管旧审计后才能另开工程。该文件不是防操作系统管理员篡改的存储。前置审计失败阻断业务，后置失败保留COMMITTED和auditFailed；IO超时后隔离写入。

资源：32连接、每连接16排队且总排队body不超过64KiB、请求body64KiB、HTTP输入/响应5秒、全局32在途任务、1boss+1worker；业务及文件IO使用统一受管虚拟线程。审计等待3秒，超时不能保证强杀文件系统调用。关闭先永久拒绝业务，再关闭HTTP（框架5秒预算）和受管域（累计3秒）；不宣称跨层总耗时严格3秒。

仅本机原型，无TLS/SSO、跨进程幂等/持久业务、玩家资产、Kafka、部署或其他profile组合。来源与文件所有权见reports，构建不依赖来源checkout或本地zero工件。

到达应用的HTTP请求先写固定安全入口记录；解析后的操作另有前后/拒绝/重放审计。Netty解析前的畸形报文只有网络诊断。显式traceId保留，禁止用秘密作为trace。审计文件必须由单进程独占，不能跨进程共享。
[迁移说明](../migrations/20261025-gm-generation.zh-CN.md)与[验收记录](../../tasks/archive/20261024-gm-generation/VERIFY.md)。

