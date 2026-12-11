# 0.x 生成产物完整性与只读验收

日期：2026-10-28。适用当前 Flutter/Dart 引导工具，不新增运行 profile、业务能力、
Java 公共接口或 blueprint/ownership schema 版本。

## 修正行为

- plan-only renderer 必须交付本次计划声明的全部资料文件；重复、缺少或空白文件，
  以及 sourceRef/requirementRefs/owner 不符均在 writer 前拒绝。
  有业务缺口或阻塞诊断的设计仍可导出，不会被当作已实现运行工程。
- writer 在创建目录前检查完整的输出文件树。大小写不同但指向同一文件、
  文件与其子路径冲突、.prototype-builder 的任意大小写变体均拒绝。
  不自动重命名文件，也不通过忽略冲突获取成功结果。
- ownership 解析采用同一可移植路径规则，并验证非空项目/profile、非空文件清单、
  generated 归属与 SHA-256。坏清单不得授权再生成删除或覆盖。
- verify_generated_project.dart 复用该解析：合法且全部受管文件摘要相符为 0；
  受管文件缺失/被改为 1；状态不存在、无法解析或结构无效为 2。
  用户新增文件仍只提示，工具仍只读。

## 现有工程处理

合法的既有蓝图、生成工程和 ownership 1.0.0 无需格式迁移；缺失的未修改受管文件
仍可用原蓝图再生成补回，用户新增文件继续保留，用户改动过的受管文件继续拒绝覆盖。

若旧工程使用大小写冲突路径或损坏的 ownership，请先保留整个旧目录，在新的空目录
用原蓝图重新生成，然后人工迁移用户业务文件并运行测试。不要删除 ownership 以绕过
保护，也不要把旧目录中的用户内容直接标记为 generated。

## 验证与边界

本批任务：[验证记录](../../tasks/archive/20261028-generation-output-integrity/VERIFY.md)。
本次 application 235项、infrastructure 97项与Flutter108项测试通过，两包分析无问题。
账号配置组合与配置运维组合完成在线/离线quality四次构建，每次分别50/23项Java测试，
静态违规为0。两运行工程与18份计划资料完成真实再生成及ownership核验；精确范围、
命令、产物位置和未验证边界见归档记录。

未扩展任意架构组合、跨进程并发、强杀/断电恢复或外部服务运行保证。
