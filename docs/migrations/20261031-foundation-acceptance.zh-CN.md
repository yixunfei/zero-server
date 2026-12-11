# 2026-10-31 基础能力验收入口（0.x，未发布）

新增工具 `run_foundation_acceptance.dart`及专用runner，将S8临时Python检查迁入Dart工具；支持现有独立CSV、独立监控和无GM组合，不新增profile或变更runtime API、配置格式、依赖和生成受管Java内容。

不需迁移既有工程。按原README重新构建/复制runtime依赖，再在原工具目录执行新命令，证据指定工程外的新目录。旧S8临时证据保留；新命令拒绝覆盖旧证据和受管改动。新报告区分未执行、失败、超时与取消，不能把运行检查等同构建或生产容量验收。详见[指南](../guides/foundation-acceptance.zh-CN.md)。

主pipeline补入S8 profile的来源/绑定/文件归属与蓝图往返，两个owner仍按原专项。版本保持0.1.2-SNAPSHOT，源码候选是可审阅的工作树快照，未提交、未打tag、未推送或发布；[plan009](../../plans/plan009-配置监控专项验收入口.md)记录真实命令和限制。

候选全Reactor验收发现zero-data-json-http的三个既有测试使用Assertions通配符导入；已替换为实际使用的显式导入，保留测试与运行行为，不降低Checkstyle。首轮失败与修复后的全量结果分别记证。
