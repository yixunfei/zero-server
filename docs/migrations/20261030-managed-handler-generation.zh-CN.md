# TCP/WebSocket 受管业务接入（2026-10-30，未发布）

- 新增可选 `zero-net/BoundedFrameHandler(delegate, executor, capacity)`；借用不内联的受管执行器，提交前准入，名额保持到异步结果完成。关闭后返回 `ZERO-NET-HANDLER-CLOSED`，溢出沿用 `ZERO-NET-INBOUND-OVERFLOW`；返回/排空信号取消不取消业务。封装无线程池、无额外队列，响应列表返回有序不可变副本。
- 若业务代码对NetErrorCode做无default的穷尽switch，重新编译时补充HANDLER_CLOSED分支；原有错误码字符串保持。
- 既有网络默认行为及probe协议保持，不自动将旧调用切换到新预算。采用新封装时，应把它放在受管业务执行器前，避免先进入无界任务提交；Netty的外层调度可使用直接执行器，业务处理由该封装切换。封装仅负责业务预算，不替代连接/帧/出站预算。
- 生成网络工程选择TCP/WS后新增独立GreetingService扩展示例与组合根；只有UDP/KCP时不生成。样例使用独立协议910001和WS路径/business，不变更原diagnostic协议；原profile准入不放宽。纯TCP/WS的quality复用标准原门禁，混合UDP/KCP保持既有质量范围。
- 用户自定义实现写在独立包，通过构造器注入，不编辑受管GreetingService接口或HandlerServer文件。再次生成保留用户文件；若曾修改受管文件，先自行保存所需业务改动，再恢复受管内容并重新生成，writer不会覆盖用户修改。
- 蓝图schema、Maven依赖方向、运行数据不迁移；已有输出可维持原状，按需重新生成新增样例。没有认证/TLS/公网/集群或全新缓存验收承诺。

完整需求、实现、验证命令、性能成本与限制见 [plan002](../../plans/plan002-通信与受管执行接入.md)。
