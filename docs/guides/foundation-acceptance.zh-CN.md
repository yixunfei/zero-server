# CSV/监控基础能力真实验收

`run_foundation_acceptance.dart`针对已构建的三种精确profile：`config.csv-startup-v1`、`monitor.jvm-local-v1`、`config.csv-monitor-local-v1`。它不修改工程、不构建、不启停外部服务；未知profile、受管改动或缺少构建前置均失败。

## 使用

先按生成README在独立输出目录构建并复制依赖。无GM组合使用 `mvn -Pquality clean verify dependency:copy-dependencies`；独立CSV/monitor使用 `mvn clean verify dependency:copy-dependencies`，两种独立profile未提供quality。

回到 `tools/prototype-builder/packages/prototype-infrastructure`：

```powershell
dart run tool/run_foundation_acceptance.dart <generated-directory> <new-evidence-directory> [timeout-seconds]
```

单阶段超时默认40秒，范围1–300；证据必须是工程外的新目录，现有目录拒绝且不覆盖，路径祖先会解析符号链接。无须提供运行凭据：工具为本次Java进程生成随机token，只放环境和HTTP头；清除继承的ZERO_*和Java选项注入，GM凭据注入无效测试值。用户生产环境和文件不修改。

CSV校验真实磁盘加载及缺文件失败；缺文件场景使用证据内隔离目录，不移动/改写用户CSV。监控校验三个端点缺失/错误认证、真实ready/JVM指标、自然关闭和端口复用、缺凭据与占用端口失败。单独CSV在无效监控/GM凭据下仍成功；不选择监控时不运行HTTP检查。无GM组合只在CSV完整加载后开放监听。

报告 `report.json`记录profile、蓝图/来源/实际main class摘要、每条Java命令/PID/退出码/清理、检查状态和构建前置；Java日志原始内容先检查本次token泄漏，再脱敏落盘。构建/mavenMode明确标not-executed，不根据target存在冒称质量门禁成功。必须保留另行执行的构建日志；该工具不证明classes与本次源码由同一次构建生成。

退出0表示已执行且适用的检查通过；1为运行失败/超时；2为参数或证据位置拒绝；Ctrl+C返回130并记录cancelled。只停止本工具创建的直接Java PID，失败/取消后其余场景保持not-executed；失败报告不是验收通过。自然关闭用于验证Java释放契约，强制取消只验证验收工具的清理，二者不混淆。外部强杀宿主不能保证报告/清理。

## 范围与复验

本专项不包含生产负载/SLO、任意profile混装、Prometheus/Grafana部署或外部依赖。用户新文件与受管编辑保护/能力切换由 `config_monitor_generation_test.dart`覆盖；主pipeline覆盖所有23个profile中的21个及蓝图往返，两个owner另有专项。变更生成代码时仍需新的仓库外构建与业务扩展。

本轮证据、失败/超时/实际取消见[plan009](../../plans/plan009-配置监控专项验收入口.md)，候选交付范围见[版本候选](../releases/20261031-candidate.zh-CN.md)。
