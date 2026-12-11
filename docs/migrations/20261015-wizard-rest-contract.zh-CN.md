# zero-wizard Java/REST 契约稳定化迁移说明

日期：2026-10-15。版本基线：`0.1.x` 开发预览。

## 行为变化

- CLI JSON 和 REST plan/generate 现在共用请求校验；缺失/非法字段、组件、枚举和输出目录不会进入生成器。
- REST 错误固定为 `{code,message,details}`：malformed JSON 为 `400/INVALID_JSON`，校验失败为
  `422/INVALID_REQUEST`，超过 1,000,000 字节为 `413/REQUEST_TOO_LARGE`，未知 endpoint/task 为
  `404`，方法不匹配为 `405` 并带 `Allow`。
- 任务日志最多保留 500 行，每行最多 4096 个字符；成功任务返回规范化输出目录，失败任务保持 `FAILED`。
- 关闭 `WizardService` 或 CLI 生成流程会关闭任务 executor，并终止仍在运行的生成子进程。

## 迁移动作

- 自动化调用方应按 `code` 判断错误，不再解析异常文本。
- Flutter 或其他客户端继续使用原成功响应字段即可；请求 body 应始终包含文档示例中的字段和数组。
- 生成验证使用 JDK 21；JDK 17 不能作为本工程的正式验证环境。

## 验证证据

- `JAVA_HOME=D:\env\jdk21 mvn -q -f wizard/pom.xml clean test package`：通过。
- CLI JSON plan：local 最小请求返回 `PROTOTYPE`、`generationAllowed=true`。
- 真实 loopback REST：schema 返回 9 个问题；合法 plan 成功；malformed JSON 返回 `400/INVALID_JSON`；HTTP 方法、未知 endpoint/task、body 上限均由契约测试覆盖。

本次未改变 zeroServer 核心模块、协议格式、线程模型、存储格式、权限或远程服务能力；跨平台、真实外部中间件和长稳任务队列仍未验证。
