# 需求驱动架构与运行边界迁移（0.x，实施中）

更新于 2026-11-10。本轮 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 实施中。各切片的运行验收以主计划及对应证据为准。

## Windows 工作台

### 启动窗口尺寸（M24）

解包新版 Windows 工作台并打开已有蓝图。首帧显示后的重绘保持窗口尺寸，原生对话框与画板关系操作已验证。显示开启条件下，原版和同尺寸处理完成双路冷启动采样。新版熄屏后的呈现仍待实际显示状态配对。 [本批验收](D:/zero-acceptance/plan027-window-presentation-20261110/result.md)

## 蓝图和共享准入

### 服务关系方向与直连接口规划（M26）

在画板从调用方拖到接收方，或使用“添加关系”。选中连线或右键选择“配置关系与方式”后，可编辑传输和两端。点交换方向只修改属性栏草稿，保存后箭头、引用和审查同步更新，关系 ID 保留。已有 Kafka 绑定、业务操作与状态域选择会保留供重新审查。存在可继续嵌套的调用循环时，生成诊断标记所有实际参与闭环的调用关系。

旧 HTTP 蓝图可直接打开，`architecture.links[].attributes.connectionType=httpRequest` 继续识别，历史缺少路径的记录可在关系栏补齐。新增 `grpcRequest`，使用 `service`、`method` 和 `rpcMode` 保存服务全名、方法及流模式。两类可选 `port` 和 `timeoutMillis`，材料仅存别名。新直连接口用 `link.call` 顺序分配稳定 ID，已存在的接口保留原 ID。调用方按 `kind` 和 `connectionType` 判断关系类型。Dart 编辑用例将原 `planHttp`、`updateHttp` 合为 `ArchitectureDependencyEditing.saveInterface`，新增时传协议和有效方法，更新时另传原 `id`。可在同一条直连规划上切换 HTTP 与 gRPC，撤销可恢复上一版协议及其字段。

### 独立反向调用与共享监听编辑（M26）

右键选择“新建反向关系”会打开交换两端的新草稿，接口草稿沿用原接口类型。已有关系继续独立编辑。普通只读关系可选择“接收方处理后直接返回”。蓝图在这条关系的 `attributes.returnDirectly` 写入 `true`，省略字段时按可继续调用处理。该选项适用于未绑定状态域的同进程、Kafka 和已启用的 HTTP/gRPC 只读关系。生成审查只对可继续嵌套的调用检查循环，所有关系均参加各自的路由、端口和身份检查。

用同版生成工程部署涉及的进程，接收方按关系启用运行限制。业务使用该请求的 `ServiceCallContext.call` 发起下游调用时，立即得到 `SERVICE_CALL_NESTED_FORBIDDEN`。异步续段继承同一限制，原期限和追踪保留，拒绝的尝试在进入目标前结束。业务可检查 `ServiceCallContext.AdmissionFailure.NESTED_CALL_FORBIDDEN` 并返回自己的结果。

并行接口属性内可选择同步同接收方同协议的已启用关系，随同一次保存应用端口及 TLS 地址。方法、业务操作和材料各自独立。外部编辑调用可传 `synchronizeListener: true` 给 `ArchitectureDependencyEditing.saveInterface`。已部署的调用方与接收方一起更新共享端口和调用目标；涉及名称变化时配置对应的证书。

仓库外同进程、HTTPS 与 gRPC TLS 混合、Kafka 三种工程通过 Maven `quality` 与实际双向调用。用例验证了异步嵌套被拒绝、可继续调用的旧语义、两条 HTTPS 关系共享修改后的端口，以及无直接返回限制的循环在写盘前被拦截。Windows 原生画板完成右键打开、同步保存、撤销与重做。命令与范围见 [M26 验收记录](D:/zero-acceptance/plan027-independent-reverse-20261110/result.md)。

### 保留关系 ID 切换通信方式（M26）

右键打开「配置关系与方式」。已启用的 HTTP/gRPC 直连可切到同进程或 Kafka。未绑定状态域且只有一个明确只读操作的普通调用可切到 HTTP/gRPC 直连。新草稿带入名称、两端、操作和直接返回策略。切到 HTTP 时默认用 POST，业务可继续传递 JSON。按目标方式配置路由、监听和部署材料，保存后替换原方式的专属字段。无引用的自动 Kafka 组件随同一次保存回收，撤销可恢复旧关系和组件。

Dart 调用 `ArchitectureDependencyEditing.saveInterface` 时传既有 `id`、`convertServiceCall: true` 和 `assemble: true`。从已启用直连切回时，给 `ServiceCallEditing.update` 传 `convertDirectInterface: true` 及明确的同进程或 Kafka 传输。编辑用例保留同一关系 ID，按目标类型更新引用与作用域。导入的旧蓝图仍按原声明解释。部署时按新报告准备两端材料并一起更新生成工程，业务可继续按原 ID 调用。

同一对服务有多条关系时，从右键「查看两端的关系」或全图查找进入。可按实际协议筛选，搜索请求方法、路径、操作或「调用方 → 接收方」。Kafka 的出站和入站在线上各自显示，目录按一条逻辑关系定位。

正式 CLI 在同一输出目录依次生成 Kafka、HTTPS、gRPC TLS 并切回 Kafka。四个阶段均通过原质量检查及实际 JSON 请求，用户扩展保留，切回后 391 个非构建文件逐字节一致。Windows 右键原位保存与桌面生成结果已复核。同进程的转换也经单 JVM 实跑。 [本批验收](D:/zero-acceptance/plan027-transport-switch-20261110/result.md)

### 直连与接入冲突的对照（M26）

从画板「设计问题」打开共享监听、重复路由或端口占用问题，展开「对照关联配置」即可查看各条关系的方向、协议、请求和接收设置。点击另一条关系或 TCP/WebSocket 入口可打开对应配置。修复时可以同步同接收方同协议的监听，或为重复路由分配独立的方法及路径。按原稳定 ID 保存接入端口，导入的自定义入口 ID 也可直接修复。

CLI 仍使用原 `code`、`path` 和 `message`。同组冲突归并为一条阻断，`path` 指向其中一个对象，`relatedIds` 列出全部实际参与对象。自动化脚本可按 `relatedIds` 定位，问题条数按冲突组理解。现有蓝图直接导入，继续按原监听和路由准入规则审查。Dart `ServiceDesignEditing.configureEndpoint` 可传现有 `endpointId` 定向编辑，并校验其归属和传输方式。

Windows 原生从三组阻断修到零并实际生成。桌面蓝图的 CLI 重放结果一致，两份修复工程各通过 25 项 Maven `quality` 检查与双 JVM 通信。 [本批验收](D:/zero-acceptance/plan027-conflict-navigation-20261110/result.md)

### 接口规划与运行配置（M26）

从连线右键打开「配置关系与方式」，在请求字段之前选择是否启用运行。规划保留扩展 HTTP 方法、参数化路径和 gRPC 流模式。运行态可选 GET、POST 或一元 gRPC，并在 HTTP 路径字段提示固定路径要求。导入关系的旧值仍会显示，可切回规划保留，也可显式选择可执行选项后保存。关系 ID、方向、部署材料和撤销继续由共享编辑用例维护。

蓝图字段与直连协议沿用原格式。生成工程的 `blueprint.json` 在 `composition.assembly.ports[].failurePolicy.routing` 为 HTTPS 使用 `fixed-tls-https-route`，为 gRPC TLS 使用 `fixed-tls-grpcTls-route`，与 `reports/service-assembly.json` 一致。明文 HTTP 与 h2c 继续使用 `fixed-loopback-…-route`。按路由标签读取业务契约的下游脚本应识别这两个 TLS 值，再生成即可刷新已有工程的描述。

原生右键修复旧方法和流模式后完成生成，桌面与 CLI 输出一致，独立工程运行通过。 [本批验收](D:/zero-acceptance/plan027-interface-execution-20261110/result.md)

### 按监听地址复用端口（M26）

直连和 TCP/WebSocket 入口可在不同的具体监听 IP 使用同一端口。相同接收服务的同协议关系继续共享一组监听地址、目标和端口。等价 IPv6 与 IPv4 映射地址按同一地址比较。`localhost` 与两个具体回环地址都可能重叠，通配地址按 Java 默认双栈覆盖检查。入口端口 `0` 仍由操作系统分配。静态审查以蓝图声明的监听地址为准，部署时按各接收进程的实际绑定复核覆盖配置。

已有蓝图可直接打开并重新审查，原字段、关系 ID、配置键和协议沿用。从连线右键或冲突对照打开配置，可保留端口并调整接收端监听地址。CLI 混合冲突沿用 `SERVICE-CALL-01`，纯接入冲突沿用 `SERVICE-ASSEMBLY-01`，以 `relatedIds` 定位每组涉及的关系和入口。

正式 CLI 与工作台各生成了一份独立工程，在 Windows 两个 JVM 上完成 HTTPS GET/POST 和反向 gRPC TLS。三个监听同时使用同一端口。故意覆盖为重叠地址后在同一 JVM 回收入口并重新启动，用户扩展与再生保护通过。 [本批验收](D:/zero-acceptance/plan027-listener-address-20261110/result.md)

### 进程的部署节点（M26）

画板的进程属性和服务「接入与进程」使用同一节点编辑入口。`architecture.deployments[].attributes.nodeId` 可记录 1–64 位标识，支持 ASCII 字母、数字、点、横线和下划线，首位为字母或数字。保存时统一小写。已有蓝图无该字段时继续使用原来的全图监听审查。多台机器开始配置节点后，需要为全部运行进程明确归属。留空时诊断可直接定位该进程。

部署在同一台机器的进程填写同一标识。多台机器的节点归属完整后，生成器按节点检查 TCP、WebSocket、HTTP 和 gRPC 的固定监听，两个不同节点可各自绑定 `0.0.0.0` 和同一端口。同节点的不同进程可用回环 HTTP/h2c，跨节点的只读接口使用 HTTPS 或 gRPC TLS，监听地址与调用目标按原配置。静态多节点装配仍需要至少一条跨节点 TLS 关系。

生成工程的 `reports/service-assembly.json` 在进程与服务条目中列出 `nodeId`，在调用条目中列出 `sourceNodeId` 和 `targetNodeId`。按 README 到对应节点运行 `--process` 命令，提供各自的外部材料和目标名称。节点用于设计审查，启动端仍按实际配置绑定。已有进程 ID、连线 ID、签名材料键和调用协议沿用原契约。

CLI 和工作台各生成的工程在两个隔离网络命名空间、三个 JVM 上完成双向 TLS 与同节点 HTTP。两端通配监听共用端口，错误证书名称拒绝和恢复通过，用户扩展及精确再生保留。旧蓝图重放的内容和写入时间保持。 [本批验收](D:/zero-acceptance/plan027-deployment-nodes-20261110/result.md)

### 同机 HTTP 与 gRPC 运行（M26）

在两个明确分属同机不同进程的服务器之间连线，右键选择“配置关系与方式”。HTTP 选择 HTTP、GET 或 POST、固定路径。gRPC 选择 h2c、一元调用、服务全名和方法。启用相应的同机只读运行，填写固定接收端口和接收方业务操作。可配置关系期限与出入站材料别名。保存时方向、方法、监听和材料归属随同一稳定 ID 更新。

旧蓝图的接口关系继续作为规划导入。显式启用运行时增加 `attributes.runtime` 和 `attributes.operation`。运行值分别为 `loopbackHttpReadOnly` 与 `loopbackGrpcUnaryReadOnly`。未装配关系继续使用 `ARCH-INTERFACE-01`。

启动前，两端分别配置生成报告列出的签名密钥文件键，文件内容为同一关系的 32 字节随机密钥。两端业务身份文件均须允许该主体。目标监听 `127.0.0.1`，覆盖 `<目标>.http.port` 或 `<目标>.grpc.port` 时两进程使用相同的值。HTTP GET 只映射到已声明操作，POST 接收有界 JSON。gRPC 以 Protobuf BytesValue 传输有界 JSON，生成的 `reports/grpc/` 含服务定义。业务调用使用 `context.call(关系 ID, 请求)`，默认入口可演示 `inspect`。详细参数、来源和启动命令随工程生成。

HTTP、gRPC 与混合工程分别通过仓库外 Java 21/Maven 质量检查。默认和替换业务的独立 JVM 验证签名、目标身份、原期限、端口冲突及资源释放。旧规划写盘前阻断，已生成工程的用户扩展经再生成保留。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

### HTTPS 和 gRPC TLS 静态直连（M26）

从关系的右键菜单打开“配置关系与方式”，选择 HTTPS 或 gRPC 的 TLS，启用只读运行，填写端口、方法和业务操作。HTTPS 支持固定路径的 GET 和 POST，gRPC TLS 支持一元请求。TLS 的监听地址和调用目标分别保存为 `attributes.listenAddress` 和 `attributes.destination`，留空时使用 `127.0.0.1`。选择“多台机器”时，至少需要两个独立进程，每条跨进程调用都需要加密直连与非回环监听及目标。监听允许显式绑定通配 IP，调用目标须为证书覆盖的具体 IP 或主机名。一个目标的同种传输共享端口、监听地址和调用目标。

HTTPS 和 gRPC TLS 的运行标记为 `tlsHttpReadOnly` 与 `tlsGrpcUnaryReadOnly`。升级后原 HTTP、h2c 及未启用的规划保持原解释，主动切换协议沿用连线 ID。输出随已审查来源整体再生成，业务入口继续使用 `context.call(关系 ID, 请求)`。跨进程写入、有状态目标、流式 gRPC 和动态选址保留各自的生成准入边界。

外部启动配置使用 `<目标>.<https|grpcTls>.port`、`.listenAddress`、`.destination`。关系两端使用相同的目标与端口，监听地址用于接收进程。接收方以 `.tls.keyStoreFile` 和 `.tls.passwordFile` 提供单一 PKCS12 身份及口令文件。调用方以 `<调用方>.<https|grpcTls>.trust.<目标>.certificateFile` 提供该目标的 PEM 信任证书。报告列出实际配置键及别名。TLS 检查证书链和目标名称，两端另配置相同的关系签名密钥及主体授权。节点使用同步 UTC 时钟，接收方保留原签名期限校验。

新增同种传输的并行关系时，可把已有接收端的地址及端口带入草稿。各关系继续声明自己的方法、操作、期限与签名材料。生成工程的默认只读入口返回已知 RPC 错误码，例如连接失败为 `ZERO-RPC-TRANSPORT-UNAVAILABLE`，请求被拒绝为 `ZERO-RPC-INVALID-REQUEST`。自定义业务继续按其业务结果处理失败阶段。

Java 21 的混合与 TLS 工程分别通过 21 项和 17 项 `quality` 测试。Windows 桌面导入、右键改向、撤销及生成已复验，桌面与 CLI 工程 373 份文件同字节。桌面输出在两个 Windows JVM 上用非回环地址实测两种协议并归还端口。Docker 专用网络中的独立节点还复验了证书信任、目标名称、签名拒绝和恢复。 [验收记录](D:/zero-acceptance/plan027-encrypted-direct-20261109/result.md)

### IPv6 直连与启动覆盖（M26）

在「配置关系与方式」中填裸 IPv6 地址，例如 `fd00::12`，端口单独填写。已保存的蓝图可直接打开并再生成。共享准入、装配报告和生成设置使用统一的有效地址，IPv6 的展开式、缩写和大小写差异可用于同一监听。装配报告把 IPv6 监听和端口显示为 `[地址]:端口`。 [RFC 5952](https://www.rfc-editor.org/rfc/rfc5952.html)

对已有 TLS 工程，用原蓝图再生成并将同一版部署到关系两端。已有 IPv6 非规范写法的部署需同步更新两端，签名使用规范化后的目标文本。启动覆盖文件可分别使用同一地址的展开式或缩写。监听地址族、目标 IP 或 DNS 名称确有差异时，按原有共享准入、证书和签名规则核对。

画板与 CLI 生成的两份工程分别实跑 IPv6 HTTPS GET/POST 和反向 gRPC TLS，覆盖混合写法、证书名称拒绝、恢复与端口重绑定。 [本批验收](D:/zero-acceptance/plan027-ipv6-direct-20261110/result.md)

### 跨节点直连的启动覆盖（M26）

以原蓝图再生成。跨节点 HTTPS 与 gRPC TLS 在启动时核对接收监听和调用目标，明确拒绝回环字面值、IPv4 映射的回环地址以及 `localhost` 和 `.localhost` 目标名。接收端可使用通配监听，调用目标使用证书覆盖的具体 IP 或主机名。失败会在读材料和绑定端口前指出对应的覆盖键。多节点蓝图未声明进程归属时，仍按现有规则要求各直连使用非回环地址。

同一个接收服务与协议有多个调用方时，只要其中一条是跨节点调用，整个共享监听使用这项约束。画板的关系详情提示该约束，装配报告的 `nonLoopbackAddressKeys` 列出受影响的键。仅用于同节点的监听继续按原本地配置，HTTPS 与 gRPC TLS 可用回环地址。

三份跨节点工程分别实跑启动拒绝、恢复及 HTTPS/gRPC TLS 双向通信。同机工程通过 Windows 双 JVM 回环实跑。 [本批验收](D:/zero-acceptance/plan027-topology-startup-20261110/result.md)

### 生效监听的启动冲突预检（M26）

以原蓝图再生成。生成工程在读取身份材料、创建业务及绑定前比较本次进程的 TCP、WebSocket 与直连接收监听。覆盖造成固定端口及地址重叠时，启动会给出双方的端口配置键和可覆盖的地址键。画板关系详情可复制直连监听的键。调整其中一方的地址或端口后再启动。

比较沿用画板的地址等价规则。IPv4 映射与对应 IPv4 地址等价，展开和压缩 IPv6 等价，通配覆盖同端口的地址，`localhost` 覆盖两种具体回环。不同的具体地址可用同一端口，接收服务和协议相同的并行关系共用一个监听。入口端口 0 由系统分配。画板继续按部署节点检查完整设计，系统绑定确认不同进程实际使用的地址及端口。

Windows 同机、仅分配 IPv6 的隔离节点及纯 TCP/WebSocket 进程均通过启动正反例。 [本批验收](D:/zero-acceptance/plan027-listener-preflight-20261110/result.md)

### 实际监听启动失败的定位（M26）

以现有蓝图再生成。系统监听启动失败时，异常首行会显示服务和传输标识、生效地址与端口，以及可修改的配置键。TCP 和 WebSocket 列出 `.host` 与 `.port`。HTTPS 和 gRPC TLS 列出 `.listenAddress` 与 `.port`。HTTP 和 gRPC h2c 固定监听 IPv4 回环，显示 `.port`。日志用方括号包裹 IPv6 地址。

定位系统占用时，在日志的原因链查看 `BindException`。Netty 仍报告 `ZERO-NET-START-FAILED`，原异常位于原因链中。gRPC 沿用 `IllegalStateException` 并保留底层异常。按日志释放实际占用，或更新覆盖文件并重启。直连端口调整需让调用方和接收方使用同一个端口。

Windows 对六类监听实际占用端口，复核诊断、原始原因和同 JVM 内的回滚。释放端口后分别实跑同机 HTTP/h2c、HTTPS/gRPC TLS 双向调用。 [本批验收](D:/zero-acceptance/plan027-listener-bind-20261110/result.md)

### Kafka RPC 组件与服务出入口（M26）

Kafka 服务调用在 `architecture.links` 增加 `attributes.brokerRef`，并在 `refs` 包含同一 ID。引用对象为 `architecture.components` 中 `purpose=serviceKafkaRpc` 的外部 Kafka 组件。源、目标、状态域、调用 ID 与已有协议语义保留。画板分开展示发送和接收两段，点击任一段或从节点的“出入口与关系”选择，均进入同一条关系的属性。

打开旧 Kafka 蓝图时，在审查中定位“待绑定 Kafka”的关系。选择已有 Kafka 组件，或保存时创建首个 Kafka 组件。原稳定关系 ID、操作和业务扩展入口保持原样。缺少、失效、重复或跨类型的组件引用会阻断生成。同一服务的多条 Kafka 调用共用同一个 Broker 组件和每服务的客户端、身份材料及预算。

可以在 Kafka 组件属性填写公开的 `host:port` 逗号列表。生成工程在取得 Kafka 客户端和调用业务工厂前，检查每个参与服务材料的 `bootstrap` 与此列表完全一致。留空时由每个服务的部署材料提供地址，两端需连接同一集群。调用关系的出站/入站 ID、实际请求主题与消费组、回复前缀和两端材料键见 `reports/service-assembly.json`。同节点对的多个关系按稳定关系 ID 路由，复用已有请求主题和接收消费组。

在服务间绘制 HTTP 接口意图时，可用“改为 HTTP 接口规划”，为该条关系设置 HTTP/HTTPS、请求方法、接口路径、两端材料别名和用途。该类型保存为规划连线的 `attributes.connectionType=httpRequest`，旧通用规划连线仍按原格式编辑。HTTP 规划保留为待装配项。已有 PostgreSQL 状态关系沿用其数据域和负责服务。

本轮独立工程和迁移复验见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

### 框架优先的工作台入口与画板坐标（M01/M26）

打开“快速开局”，选择运行起点并进入画板。旧游戏形态、拓扑和容量选项移至“高级拓扑规划”。原有玩法位置、房间、多人与在线需求移到“已有蓝图需求与兼容选项”，既有蓝图仍按原字段读取和审查。服务范围的无效或未知运行参数只定位到所属服务。

画板可在空白处右键插入节点。原有布局可直接加载，新布局允许原点左侧与上方的负坐标。需要交给旧工作台时，可在副本中执行“恢复自动排布”，再导出一份无手工布局的蓝图。布局和运行对象独立。

“添加组件”中的“绑定 PostgreSQL 持久状态”按所选服务配置真实持久状态。带“规划”标识的组件及连线保存到蓝图的 `components` 和 `links`，支持描述部署用途与协议。生成前需要接通相应运行能力并移除对应的规划声明。凭据仍通过生成工程的外部材料提供。既有同进程调用与 Kafka RPC 继续通过共享审查生成。

当前验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。12 个运行起点已通过共享准入。副本和离线起点各生成并通过原 Maven `quality`，离线用户扩展运行及再生成通过。Windows 验证了首屏、画板右键原位插入、规划连线及离线画板生成。桌面输出独立构建运行，59 份非构建文件与同蓝图的 CLI 输出同字节。

### 六能力验收的文件保护诊断（M13）

再次执行 `verify_service_capability_generation.dart` 时，同一蓝图重写受管 README 的探针按共享契约期待 `managedFileModified`，能力移除时继续期待 `managedFileRemovalConflict`。旧工程、蓝图和命令可继续使用原入口。两条路径按实际相关文件、写盘前拒绝及恢复摘要复核。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

### 画板诊断展开端点编辑块（M26）

在问题列表选择 TCP 或 WebSocket 端点时，负责服务器移回画板视口，侧栏展开并滚动至稳定 ID 对应的端点编辑块。可以随后显式编辑出错字段。已有蓝图可直接打开，保存与生成沿用原字段、稳定 ID 和受管文件规则。相同蓝图由桌面与 CLI 生成的非用户文件逐字节相同。

Windows 从空白实际加入两个服务、分别设置网络入口和私有缓存、连接只读调用。修复 WebSocket 端口后生成 303 个受管文件，仓库外默认与用户扩展各通过 10 项质量检查。两个回环入口、读取、授权拒绝和释放已实际验证。306 份文件精确再生，受管改动按原规则拒绝。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

### 画板中的端点与数据域定位（M26）

从设计问题定位到端点或数据域时，侧栏按该对象的稳定 ID 打开属性，画板使用同一归属投影显示并选中负责服务。对应的卡片已离开视口时，以当前缩放移回视口。旧蓝图可直接打开，沿用原布局和稳定 ID。相同设计继续产生同一生成文件清单及字节。

Windows 用同一非法 WebSocket 端口复验旧、新两版，修正后审查解除阻断并真实生成。Flutter 完整分析及 299 项测试通过。独立输出回环 TCP/WebSocket、用户扩展、294 份文件再生和受管冲突保护均通过。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

### 画板数据标签的服务作用域（M26）

点击卡片的“状态与存储”可以查看当前服务的用户数据。选择用户数据职责后，用“添加默认私有用户数据”建立缺少的域。已有域直接显示，取消职责时保留域并提示检查归属。在线服务可在自己的卡片新增 PostgreSQL 持久状态。已有持久状态可以继续调整负责人，五阶段表单提供项目级的创建入口。

旧蓝图可以原样打开，沿用原数据、归属和生成规则。30 项定向和完整离线门禁 1536 项通过。Windows 实际从旧混合设计验证了当前服务范围，生成 369 份与独立 CLI 相同的文件。默认和扩展各 31 项，371 份精确再生及受管保护通过。

### 推送订阅额度拒绝（M08）

再生成远端推送工程后，主题或服务订阅额度已满时，原订阅请求返回 `ok=false` 和 `errorCode=SUBSCRIPTION_LIMIT`。该回复表示此次注册在取得订阅槽之前被拒绝。客户端可等待额度归还后显式发出新的订阅请求，重连须重新认证并从服务返回的当前快照建立基线。蓝图键、请求格式和既有其他错误语义沿用原契约。旧生成工程按其绑定蓝图再生成，业务扩展仍由用户文件承接。实测记录见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

### 本地能力的编辑与导出契约（M01）

能力说明与派生契约按负责服务的运行位置选择。用户本地使用调用方线程和本地主体。状态推送在本地读取版本化快照，业务通过同一实例发布更新。用户数据使用负责模块的私有内存域。好友双边变更需要两个已知主体，本地默认入口只有一个。在线服务继续使用原认证、订阅及重连契约。

旧蓝图沿用原能力、服务和契约 ID。打开或再生成时从运行位置重新派生 `composition.contracts` 和端口说明。既有 `requirements.nodes[].attributes.contract` 属于用户显式断言，按原规则核对实际契约。若旧断言引用网络主体、订阅或重连策略，请按本地入口修订对应字段并重审。正式再生沿用受管文件和用户扩展保护。验收记录见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

### 私有用户数据域修复定位（M02）

共享装配将缺少私有用户数据域从通用 `SERVICE-ASSEMBLY-01` 细分为 `SERVICE-USER-DATA-DOMAIN-REQUIRED`。该诊断保留 `architecture.roles.<角色 ID>` 路径，相关 ID 为唯一负责服务。消费诊断码的工具可按新码区分缺失。多个私有域沿用通用码，位置为 `architecture.dataDomains`，共享诊断带原数据域 ID。两种设计均继续阻断生成。

五阶段表单的诊断会打开对应服务的能力表单并定位原添加按钮。M26 更新后，从画板问题列表或由画板进入的审查选择同一诊断，会在画板选中唯一的负责服务并把模块侧栏滚到该按钮。点击按钮才写入默认内存数据域。已有蓝图可直接打开，文件格式和稳定 ID 沿用原契约。测试覆盖两个服务、表单与画板的诊断入口、显式修复及返回审查。续接及实测记录见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

### 离线生成工程的运行与扩展说明（M01/M05）

只有本地模块的装配生成 README 时，使用 `--local`、`ServiceApplication.forLocal` 和同步 `executeLocal` 说明实际启动与扩展。选择用户数据时说明本地私有内存域，选择状态推送时说明如何通过框架发布本地快照。含远端服务的工程沿用原说明。

已有离线工程可在同一输出目录按正式入口再生成以获取说明。常规再生更新受管 README 及对应归属摘要，保留用户源。README 已被用户修改时会明确拒绝写入，处理差异后再执行。11 份独立样本的生成及归属校验均通过，其中只有离线样本的 README 和归属摘要变化。Windows 空白工程的仓库外默认运行、用户读写、快照版本和 167 文件再生保护见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M01/M05 续接记录。

### 已结算 RPC 调用的名额归还（M15）

`RpcRetryExecutor` 在运输提交已返回、运输结果已结算时，先清理调用定时器和逻辑名额，再发布终态。容量 1 的调用方可以从完成回调发起下一次逻辑调用。未返回的提交动作、仍待观察的运输、取消和总期限继续遵循原边界。接口、调用策略、未知结果及真实尝试数保持。原始失败和同一代理入口的确定性回归见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M15 续接记录。

### 二进制帧头（M21）

`ZeroBinaryFrameCodec` 固定使用 `ZRO1`。现有 `MAGIC` 保留字段和初值，读取现有字节的调用方可以继续使用。需要可修改的独立帧头时调用 `ZeroBinaryFrameCodec.magicBytes()`。修改公开数组不会影响编解码实例。线格式、版本和错误码保持。含 `zero-protocol` 的既有生成工程升级源码时，按原流程显式重审来源、再生成并重建。

隔离 JVM 核对旧版误拒合法帧的复现及修订，保持原字节。选用新源码的仓库外工程验证了默认、原用户扩展、回环 TCP 和整批受管保护。当前 Java 整体门禁状态见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M21 和 M15 续接记录。

### 服务运行进程和详细部署（M16）

画板卡片和职责表单显示服务的运行进程。只有带 `deployment` 作用域、没有上级对象、属性仅含可选 `roleRefs` 的简单部署对象可以由进程选择器维护。详细部署、节点放置和实例组从画板「部署与实例组」进入原详细表单。服务可以同时保留运行归属和一份尚未接通的部署规划。

蓝图格式与已有对象 ID 保持。旧蓝图中含副本、放置或其他详细字段的对象按规划保留，未纳入装配的规划继续在审查定位。要生成当前单进程或同机独立进程，给服务选择明确的运行进程，再处理剩余规划阻断。移动服务不会删改详细规划的引用。Windows 从实际设计导出证明部署、实例组、连线原样保留。候选 05 的 11 个普通样本重新生成，归属校验与全部非构建文件 SHA 对照通过。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M16 续接记录。

### Java 快速脚手架与本地启动器（M21）

Java 脚手架的显式 `--migrate` 和首建、apply、rollback、abort 共用 `.zero/scaffold/upgrade.lock`。占用时返回既有 `SCAFFOLD-UPGRADE-LOCKED`，待活动事务结束后再执行。旧归属记录继续按显式迁移采用，目录保留原用户文件。测试覆盖持锁拒绝、释放后迁移和原有生成源码保护。

`ZeroServerApplication.stop()` 先调用可选监听器的停止，再停止实际运行时。监听器报错时也尝试运行时清理，并保留首个失败。后续清理失败附在该异常上。代码调用签名沿用原版。注入监听器失败的实际运行时从四项待关闭资源清理至零，详见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M21 续接记录。

### 仓库来源读取预算（M20）

来源重审和正式生成通过共享读取器执行每文件 2 MiB、单快照 32 MiB、最多 2000 文件的上限。读取按剩余预算停止，只多取一个探测字节。超限来源在写入工程前拒绝，普通 UTF-8 来源沿用原有来源摘要格式。工作树读取期间增长且越界的文件现在明确拒绝，等源文件保存完成后重新审查。增长、恰好 32 MiB、超一字节及三份真实来源快照对照见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M20 续接记录。

### 本地输出目录的并发写入（M23）

桌面和 CLI 共用 `.prototype-builder/transaction.lock` 的文件系统独占锁。写入器在持锁期间检查归属、暂存、安装及处理回滚。占用冲突返回 `GENERATION-OUTPUT-LOCK-UNAVAILABLE`，待当前写入结束后可重试。保留空锁文件，使各进程使用同一个锁定目标。归属校验工具将此空文件作为元数据处理。

已有工程沿用 `ownership.json` 1.0.0。首次采用新写入器时，旧目录先只读校验，通过后才建立锁文件。并用桌面和 CLI 时同步升级，所有写入方都需遵守同一锁。断电或强制终止后的事务恢复仍按原有边界处理。双进程冲突、旧清单和回滚复验见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M23 续接记录。

### 受管再生成按实际差异写入（M26）

已有工程和计划资料包可用原蓝图和目录继续生成，沿用所有权清单 `1.0.0` 和原输出锁。受管文件的当前摘要仍逐项校验。内容相同的文件原位保留，缺失的受管文件单独恢复。手工修改受管文件仍会得到拒绝，用户扩展按原归属保留。混合更新在提交前复查原位保留的文件，检测到外部编辑时回滚本次改动。生成期间让其他编辑工具完成当前保存后再重试。

CLI `updatedCount` 现只统计内容改写或缺失恢复的既有受管路径。`createdCount` 统计新增归属的路径，`removedCount` 统计从旧清单移出的路径。新增 `unchangedCount` 统计核对后原位保留的文件，`ownershipChanged` 表示内部清单创建或更新。读取回执的脚本可用 `createdCount + updatedCount + unchangedCount` 计算当前受管文件数。仅来源或需求归属变化时，文件内容原位保留，清单随本次生成更新。工作台结果显示相同的变更口径。

旧目录原位核对、缺失恢复、手改拒绝和事务回滚已复验。工作台右键改 gRPC 期限后仅更新四个受管文件，输出与 CLI 一致。两份独立工程都完成实际 TLS 通信和运行后精确再生。 [本批验收](D:/zero-acceptance/plan027-incremental-write-20261110/result.md)

### 复用上次运行工程目录（M26）

首次仍在「审查与生成」选择源码与输出目录。成功后，同一打开的设计会显示上次选定的源码路径和写入回执中的实际输出路径。右键编辑并保存关系后，可以选择「生成到上次目录」，也可以重新选择目录。失败或取消后仍可查看上次成功记录。导出计划资料包保留已记住的运行目录。重新导入、打开草稿、替换设计或关闭应用后，需要重新选择。

复用会重新审查当前设计、源码和受管文件。原输出已移动或归属清单缺失时，提示重新选择。旧工程的 `ownership.json`、蓝图和 CLI 命令可继续使用，无需迁移文件。读取结构化失败的调用方可识别 `GENERATION-MANAGED-OUTPUT-MISSING`。

工作台右键改线后四次复用跳过目录选择。写入冲突、缺少归属清单、恢复、无差异重放、两份独立工程的 TLS 通信及运行后再生成均已验证。 [本批验收](D:/zero-acceptance/plan027-reuse-output-20261110/result.md)

### 自定义 Service 调用追踪（M19，实施中）

Kafka 参与服务可通过项目和角色配置选择 `runtime.rpc.trace.enabled`，默认关闭。已有数值参数保留原默认、范围和覆盖。启用追踪会新增该服务的来源绑定及 `zero-log` 闭包，升级时按生成流程重新审查来源并整组再生。启动覆盖只接受严格 `true` 或 `false`，已装配可停用。未装配的角色需要先在蓝图选择。

`ServiceCallContext.propagate(Runnable)` 为异步业务任务显式传递上下文。它不提交任务。关闭仍按实际业务负责；启用时调用 ID 为链路 ID，签名后改写父字段会被原授权门拒绝。`ServiceApplication.traceSnapshot` 在装配观察能力的工程中提供只读有界内存记录，关闭后可查看已经取得的 owner，历史不持久化。应用输入中不接受调用方自填父上下文。外部 OTLP 与有限性能另行验证。

共享应用定向 21 项和仓库外生成、Java 编译已验证，真实跨进程及其余验证见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M19 续接记录。

### 架构画板（M26，有限闭环）

桌面草稿与设计导出可选 `editorView.architectureCanvas`，内部 `version: 1` 的 `positions` 按稳定对象 ID 保存坐标。旧蓝图可直接打开并自动排布，未知视图版本保留，运行蓝图和受管生成快照省略视图。仅移动节点不改变 Java、运行配置及再生字节。

显式运行边界中的新服务、入口、进程与调用通过 `extensions.serviceEditorIds` 记住删除后的分配位置。缺字段的旧蓝图按已有 ID 分配，已存在的 ID 不迁移；旧表单输入无需补该字段。删除时只清理精确的生成入口及可确认的空进程，其余状态/调用/需求引用保留并按共享准入定位。删除状态声明不删除外部数据。

调用方涉及 Flutter 画板/草稿、蓝图编解码、共享编辑和仓库生成入口。沿用原 `ServiceApplication`、owner/调用协议与外部材料键。Windows 空白编辑后生成的同/跨进程输出分别通过 Java quality、真实 TCP/PG 或 Kafka/PG、用户扩展与再生；另验证删模块的旧受管贡献移除及无 provider 运行。证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M26 条目。

已有双玩家房间样例可通过画板删除服务器，在审查定位并修订遗留需求，再按当前运行边界设置所需服务。删除确认显示保留的需求引用。切换同一项目目录时，生成器按所有权清单移除不再使用的房间文件，保留用户目录。实测旧房间独立 WebSocket、新服务独立 TCP、原用户源码继续作为规则运行及受管冲突保护。商业快速开局的回合制规划草案仍有独立差异。

2026-11-07 通用服务状态正式接线：职责页可独立增加由某个在线服务负责的持久状态域，业务只实现纯状态变更规则。状态声明复用 dataDomains，purpose=serviceState 与普通 JSON CRUD、进程内用户数据不同；总校验不强造区服，仍拒绝区域/复制等未接字段和错误归属/provider。ServiceApplication 按显式 stateDomains 创建每服务有界池与每域租约，未选进程不读取材料。固定服务进程内状态已接通；跨进程权威 owner 路由仍有独立准入限制，不能据此当作已支持。

编辑器保存 extensions.serviceStateNextId，缺省只用于没有此键的旧蓝图；显式 null、非整数、越界拒绝，不能重置为1。移除声明不删除持久数据，也不复用旧标识。合法范围1..1000000000，上界表示可保存但分配耗尽。新增、移除或变更来源后仍须按既有流程审查绑定；不能清空来源以绕过检查。已有状态/表格式和稳定ID不变，旧用户数据域不自动升级。调用方影响：BlueprintValidator、DataDomainGenerationResolver、ServiceAssemblyPlan、共享编辑及两入口；业务无需补provider/线程/租约胶水。正式CLI单状态/混合原quality和从空白桌面输出、CLI/桌面用户纯Mutation、真实TCP/PG及再生保护均有本轮有限证据，见plan027的state-editor。完整工具gate1498通过后，共享绑定与健康诊断进一步统一；非法/孤立来源仍报错，持久摘要区分内存。此语义修复不改变表格式、稳定ID或运行协议，匹配回归和新Windows原生复核已通过。整体目标尚未完成。

新增 `extensions.runtimeBoundary` 类型化需求输入，不改变已有对象 ID、引用或主 schema。包含 gameplay、state、networkRequired、playersMutuallyVisible、roomRequired、deployment、onlineCapabilities。序列化保存稳定枚举 ID，普通编辑器显示中文含义。旧蓝图没有此字段时保持“尚未指定”，不从旧 profile 或单进程推断玩法/联网/房间。

声明该对象时所有字段必须完整、类型明确；未知值、缺失、null、重复能力、未知字段进入阻断诊断，不使用隐式默认。结构冲突可保存在草稿供修正，生成共享准入必须拒绝；诊断不回显未知输入。修改上游选择不自动删除已选能力。

调用方：domain `BlueprintValidator`、application `GenerationReadinessUseCase`、Flutter需求编辑器；CLI与运行生成复用相同规则。显式运行边界进入ServiceAssemblyPlan的职责闭包，旧精确profile不能忽略它。当前userData/statePush单进程或本地模块已进入真实来源绑定和生成；其余本轮功能保留待接线阻断，不能解释为永久产品边界。

## 主路径

原18个导航步骤已归并为需求与运行边界、服务职责与状态归属、能力与连接、配置与策略、审查与生成5个步骤。原编辑器作为阶段内详情保留，诊断旧定位 ID 映射到对应阶段/详情；旧草稿不存导航索引，无需批量改写。无第二套准入。

## 验证

### 显式安全重试（M15，实施与验收中）

`RpcClientFactory` 原构造仍保持单次行为；新增六参数构造可借用 `RpcRetryExecutor`，只对 `idempotent=true` 的请求响应方法生效。业务声明不实现去重：安全写仍须自行提供稳定操作键、幂等存储和结果查询；不安全写与单向方法不自动重发。请求只编码一次、身份和父上下文捕获一次，每次尝试使用独立关联号，总期限包含退避。

`RpcResult.attempts()` 是调用方本地摘要，不改变业务响应线格式；0表示未记录或未发送，不能推断业务未执行。成功结果保留此前未知结果次数，副本方法保留摘要。启用的查询追踪将有界尝试计数写入逻辑span及安全诊断。取消仅终止观察，不宣称远端回滚。

2026-11-07 自定义 Service 连线可保存可选布尔字段 `retryReadOnly`。缺省继续单次。无状态 Kafka 只读连线显式启用时才为调用方加入 `runtime.rpc.retry.*`，五个参数沿用共享单位、范围和默认值。跨字段校验在取得材料和资源前完成。外部覆盖只允许已生成键。关闭后实际提交动作完成前仍保留逻辑名额，远端正在运行的只读任务可能迟于本地观察终止。调用线格式和业务 Service 接口延续原样。

真实 Windows 与 CLI 各生成独立工程，原 quality、用户 Service、双 JVM 认证 Kafka、重试和期限触发、再生保护已验证。生成的连线报告按已选择的两端追踪配置报告签名父级，直接收据路径单独显示。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md)。

新增 `ZERO-RPC-TRANSIENT-TRANSPORT-FAILURE` 仅表示传输明确分类的暂时发送失败。Kafka在原生producer发送边界按异常类型安全分类，不保存第三方消息/cause图。已有 `TRANSPORT_UNAVAILABLE` 同时用于过载、关闭和其它失败，不能作为自动重试依据；认证、预算拒绝、业务与编解码错误不自动重试。此区分来自本轮仓库外复现的实际过载重发缺陷，修复前通过结果不能代表修复后源码。

共享 `runtime.rpc.retry.*` 新增启用、总尝试数、单次期限、首次/最大退避和抖动六项；默认关闭，项目默认→服务覆盖，重试等待占逻辑在途名额。生成的 `rpc-runtime.properties` 从8项变为14项；旧工程保持旧源码时无需迁移，升级本批框架应通过工具再生完整配置，不直接覆盖受管文件。Java既有八参数 `QueryRuntimeOptions` 构造保持关闭重试；新增末尾策略参数为null时不取得重试资源。非法范围或退避跨字段冲突在资源前拒绝。

证据位于 `.tmp-evidence/20261105-goal027/M15/safe-retry/`。修复前quality及独立本地传输/用户Service通过属于有限中间结果；完整工具首轮因发现错误分类缺陷主动停止，不能称通过。真实Kafka跨进程、当前完整门禁和原生策略操作以该目录最终结果为准，不由组件测试替代。

本轮证据按编号存 `.tmp-evidence/20261105-goal027/`，实际命令、cwd、退出码及结果见 plan027。运行生成、实际桌面与最终门禁尚待完成；不能用旧 plan026 结果证明本次修改。


## 服务、私有数据及启动参数

roles.attributes新增runtimeLocation（local/server）与serviceFeatures（复用六稳定ID）。name只用于显示，不改引用ID。dataDomains的regionScope=process明确进程私有状态，ownerRef仍与role.stateOwnerFor双向核对，不能同时声明区域/复制。旧global/regional语义不变；不是对旧区域缺失数据的隐式默认。

配置仍使用既有ConfigValue，runtime.*采用int及目录单位，项目默认可显式允许具体服务覆盖；同一目标重复值、非法范围、空值、未知键、未接通作用域均拒绝。最终值/来源链在生成报告，启动Properties覆盖只能覆盖已生成键，不可暗中开启新能力。取消能力保留有效/待修输入，失效provider/来源不静默切换。已绑定源发生变化仍须重新审查。

新增UserDocumentService绑定可信身份和逻辑key，持久存储键为版本化SHA-256；如从原raw-id API迁移数据，必须显式转写键，不能直接复用原键值。仅最后操作回放，无完整历史收据；未知写结果查询同身份/key，不自动重试。BoundedTopicSnapshots不等于房间状态；订阅首快照与更新原子衔接，源stage取消隔离预算，真实transport终止由资源owner证明。

新职责生成的协议使用910001/version2，大端关联号+严格JSON；旧生成器version1不变，新旧客户端须显式匹配协议版本。当前新增监听只限回环，远端TLS仍须后续实现；认证token不构成传输加密。凭据保存在工程外文件，不进入蓝图/日志/候选包。

## Netty关闭期限（可见0.x行为变化）

新增NettyIoResources.open(options,closeMillis)、TCP/WS最全构造的closeMillis及termination观察入口，范围1..300000ms。旧签名默认仍5000ms，但由过去可能连接5秒＋IO组5秒改为一次总5秒；共用内部资源的HTTP/UDP也采用默认总期限，其参数接口本轮未扩展。调用方若依赖旧累计等待，需要显式配置经审查预算；不能假定超时意味着资源实际释放。

先停止监听并立即请求子连接关闭，超时/中断仍发起自有组终止；borrowed组由组合根负责。IO线程不等待自身；真实完成看termination，取消观察副本不取消真实清理。未知结果/异常不可改判成功。模块net90项quality和真实短期限交汇见M14证据；跨模块最终Reactor仍待执行。

## 本轮桌面发现的配置与审查修复

项目默认的scopeRef省略或等于当前project.id时表示同一位置；共享domain校验现在识别项目上下文，不再要求项目也作为架构对象存在。两种写法发生值冲突仍拒绝，其他项目、角色ID或空字符串均不能冒充当前项目。已有合法项目引用无需改文件，重新打开即可重新计算；历史错误引用须显式修正。

导入含未知运行位置或职责的服务保留原输入，新增“重新指定运行位置与职责”入口。预填已识别项，取消无变化；保存明确替换这两个声明字段，保留其他属性、稳定ID和引用。不会自动丢弃未来版本能力。

审查普通界面的重复装配诊断按编号、位置和原因合并，技术编号和路径保留于附录。职责装配输出器使用共享展示元数据，不再误显示“运行方案待核对”；来源未绑定仍只表示待选源码，绝非已构建或已验收。真正空白和无房间设计不再通过添加房间示例来修复无关缺口。

runtime.network.requestTimeoutMillis的稳定键与运行行为不变，标签改为“业务响应等待期限”，明确现有范围不含传输排队/实际写出。原“请求总期限”描述过大；M14/NETB-05完整端到端期限仍是本轮必做，不能用文案修正关闭。NETB-01握手前准入、NETB-02拒绝关闭预算、NETB-03/04 WebSocket出站与响应预算和NETB-08/09关闭成功判定均仍在本轮修复序列；最终交付以完整链路证据为准。

显式职责设计现在在第二步创建/命名/设置运行位置，在第三步分配能力、数据、连接和进程；两步共用一个编辑器和保存规则，保留服务选择及有效输入。旧目录移至“高级目录与导入审查”，未被装配消费的决定仍阻断生成。没有运行边界的旧设计不自动转换。默认参数计入可审查进度，不再显示为未涉及。

生成准入异常新增可选 `readiness`，保留共享检查的完整阻断原因及原诊断。调用方应从结构化字段定位需求/路径，不从中文 message 解析技术 ID；既有构造调用不变。普通提示仍显示 message，准入失败先于 renderer 和 writer。

服务器职能提醒现在读取同一运行边界：明确本地玩法或没有游戏玩法时，不再要求远端服务声明游戏逻辑。远端玩法、旧未声明设计仍保留原提醒；未知边界保持格式阻断，暴露/端口/状态owner校验不变。只读ServiceCapabilityContract将实际服务、能力与派生契约关联起来，审查无需拼接或解析稳定ID；没有新增平行需求数据。

## WS出站及执行器终止首修

WS现在与TCP复用准入及全部write/flush完成屏障，编码和EventLoop投递前取得本连接与所属listener预算；`maxPendingBytesTotal`对WS真实生效。它仍是单listener预算，不能当作TCP+WS或整服务共同额度。取消发送观察不撤回发送、不提前释放额度；超额返回OUTBOUND_OVERFLOW，不自动重试。wire格式和构造调用保持。失败通知每连接最多投递一次，EventLoop拒绝时在完成线程执行终止通知，监听器须能处理此终止路径。NETB-03/04的有限证据见M14/ws-outbound-fix；握手准入和完整端到端期限尚未完成。

ZeroRuntimeExecutors.close正常返回现在表示自有执行器实际终止。等待耗尽后仍发shutdownNow，但不再把中断请求当成终止；不配合任务明确抛超时且继续尝试其余资源。timer→worker顺序、累计预算、借用资源及中断恢复保持。并发close快速拒绝；首次失败后再次close以新异常保留首次原因为cause，避免try-with-resources自抑制，成功后才正常幂等。调用方不得以再次调用成功覆盖首次关闭失败；迟到结束不改写已报告的超时。M14/executor-close-fix已验证真实不配合任务和异常交汇，外围组合根及最终Reactor仍须验收。

## 需求摘要与生成结果

页头及概览分别统计运行边界中的在线需求、文字需求及其确认数、本地模块能力；不再以文字需求为0表示没有在线需求。统计共用只读元数据，不新增需求源，也不把能力分配标成运行验收通过。旧草稿无需改写。

最近生成结果在当前工具会话内保留实际写盘数量、目录、来源位置及复核文件入口；修改设计后明确标为旧结果，后续取消或失败保留上次成功记录。重新启动不会伪造或恢复未经核验的成功结果。源码写入与构建、运行、业务扩展分别说明。原来的文件预览实际来自计划资料包，现明确标为“计划资料包文件预览”；运行工程完整清单以输出目录的文件归属报告为准。

定向97项回归和默认生成器真实写盘1项通过，Windows release构建通过；证据M01/generation-outcome和M24/windows-build-generation-outcome。实际空白town已完成真实TCP、用户业务和桌面再生保留（M24/desktop-blank/acceptance.zh-CN.md），未覆盖六能力或最终门禁。后续类型化失败展示修复与Windows重建完成，第二次原生受管拒绝已捕获持续中文解释、相关README与高级稳定码（M24/desktop-blank/20、21），344文件精确恢复。新增ProjectGenerationFailureKind供writer/展示共享；既有中文message构造保持，未知异常不会按中文片段猜测类型，旧蓝图稳定引用不变。

## 独立在线能力契约与来源纠正

职责契约、来源module及依赖改为穷尽六个稳定能力ID的共享贡献。此前未接通的聊天/好友/排行/Boss被错误描述为推送，现分别记录其真实目标模块与操作/重复/未知结果责任；它们仍阻断运行生成，直到实现及接线验证完成。已选用户数据的最后操作回放不能套用到推送，推送只保证版本化快照与重同步，不提供业务写幂等。

新增zero-social拟承载独立频道/关系owner，zero-boss拟承载不可信结果验证与原子战果；均仅依赖core，无自建线程/数据库/房间。排行复用现有模块。稳定蓝图ID不变，派生契约报告变化属语义纠正，不是新增运行承诺。已有来源摘要继续严格核验，重生成前须审查新来源；用户业务文件仍受原保护。

## 排行容量及原提交查询（0.x接口调整）

LocalRankingService旧构造仍可用，委托RankingLimits默认：64个活跃榜单赛季、每榜100000条/总1000000条、每榜65536收据/总262144收据、Top100、每个标识128个UTF-16代码单元。可通过新构造调整正数预算；范围及跨字段约束在RankingLimits先验证。超限拒绝先于索引/条目/收据变更；已有条目更新仍受收据预算。空白/超长榜单、赛季、玩家、操作及结算标识现在明确拒绝，依赖旧无限目录或任意长键的调用者须调整并审查预算。确认收据/退役赛季才释放对应总量，不静默驱逐。

RankingService新增epoch()和querySubmission(RankingSubmissionQuery)；仓内唯一实现LocalRankingService已实现，外部自定义实现须同步实现，不能默认返回未记录。查询携带原owner epoch、赛季序号、评分序号、玩家和操作键，返回原始COMMITTED条目、同epoch该时点NOT_RECORDED、已确认归档RETIRED或UNKNOWN_EPOCH。后两者不能解释为未执行；NOT_RECORDED也不证明传输中请求不会随后到达。提交后通知失败时仍可查询原收据；仅查当前分数不能证明某次ADD。普通网络玩家写入授权与生成接线仍待完成，此API不自行认证或自动重试。

证据M10/ranking-budgets/quality-01与result.json：保留旧索引/重放/通知测试，新增全局预算、退役释放、回调失败期间原收据与重启未知测试。模块quality通过不等同独立生成网络或性能验收。

## 在线能力预算合同（尚在装配）

新增runtime.chat、runtime.friends、runtime.ranking、runtime.boss下38个正数预算；字段对应真实Limits，元数据定义默认、单位、范围及服务作用域。项目默认须显式允许服务覆盖，生成properties最终可由外部文件覆盖已选择键。18条跨字段关系在Dart规划与生成Java Settings共用元数据，Boss最短提交间隔必须严格小于许可期限。参数分组不引入新蓝图版本；已有runtime.topics稳定路径不变，所需主题由聊天/Boss的实际依赖自动推导，好友/排行不取得主题预算，移除能力保留用户输入但不输出该族有效值。

这些字段已通过显式参数合同入口对真实Java构造验证（M14/online-parameter-contract/run-02），并不表示资源已使用它们。ServiceSettings识别参数前缀改用最后一个.runtime.，服务ID含该片段也能保持原ID不改写。正式资源装配及网络行为证据仍在后续批次，未解除四项runtimeGap。默认纯Dart测试不隐式启动JDK；需要真实Java的排行与参数合同分别使用infrastructure/tool/verify_ranking_adapter.dart及verify_service_parameter_contract.dart，前置不足明确失败，不条件跳过。

## 共享资源与订阅装配增量（尚未解除正式准入）

ServiceSpec现在显式区分六项职责；topicSnapshots只推导聊天/Boss所需的共享快照资源，不把它们改成私人状态推送。ServiceResources.prepare捕获并检查一次有限规则/预算/主体集合，返回单次消费Prepared；原数据/推送三参构造仍走默认规则。ServiceApplication新增第三参按服务规则工厂，供业务替换ServiceRules；既有业务工厂入口保持。策略对象仍由调用方拥有，网络及实际在途结束后才能释放其外部依赖，不由框架重复关闭。

好友的本人读取/收据检查允许subject等于target，转换权限仍由关系owner强制。Boss原收据查询保持本人恢复语义，不额外强制当前玩法grant。选择完整排行时，已知主体长度超过runtime.ranking.maxIdentifierLength会在资源预检失败；默认r/s榜单赛季及操作o兼容长度1，不能用改变预算规避真实ID冲突。

subscribe默认本人主题，新增kind=chat/channel和kind=boss/bossId两种严格形状；每次投递在受管业务域重新授权，授权之后已进入传输的载荷不能追回。runtime.topics.maxSubscriptions同时作为两个独立计数器的上限：订阅槽和实际授权/发送任务。已关闭连接不能提前释放仍阻塞的授权任务，避免重连扩大在途。拒绝/失败关闭订阅，快照重同步由重新认证/订阅完成；不引入房间。

网络关闭首次失败后再次close继续报告原cause，抛新的包装异常避免try-with-resources自抑制；只有真实成功才幂等正常返回。Application在网络排空后关闭状态，并检查状态真实drained；外部借用者还须先结束自己的调用。不能再用第二次close正常返回覆盖第一次失败。

开发期完整组合、仅好友、仅聊天三个仓库外夹具通过原quality（M13/assembly-integration）；它们直接验证下层生成源码，尚不等于正式RepositoryGeneration准入/桌面。初轮两项旧测试的失败保留；异步首发测试现使用同一5秒绝对期限等待实际断线，关闭失败复调改为断言再次报告，未放宽断言或期限。

## JSON响应预算与查询继续（0.x行为调整）

真实复现的合法聊天历史209643字节超出131072互通边界现已修复，不放大协议预算。chatHistory增加nextAfterSequence、hasMore，并按条数及实际JSON字节分页；客户端必须使用这两个字段继续，不能再用返回条数小于limit推断结束。窗口滑动仍通过historyGap明确提示。friendsList保留nextCursor，字节截断时指向最后实际返回目标，无遗漏跳过。rankingTop保持无分页Top语义，超限返回READ_RESPONSE_TOO_LARGE_REDUCE_LIMIT及十进制字符串maximumFittingLimit，调用方可显式发较小的新只读查询；首项也不能表示时是READ_RESPONSE_ENTRY_TOO_LARGE，不返回空列表或截断成功。

chatSend在本次调用进入owner前检查成功、原收据及通知失败三种响应的最坏字节数；MESSAGE_RESPONSE_TOO_LARGE表示本次未进入chat.send，不能据此推断此前同键请求从未执行。模块原有输入/权限/幂等/限流不放宽。直接Java业务写入超过协议可表示范围的数据，后续网络读取也会明确失败。

ServiceJson统一TEXT_BYTES与encodedBytes，拒绝原文或转义形式的孤立Unicode代理字符；稳定ID和帧协议版本不变。最终网络响应无法编码时使用原关联号返回RESPONSE_NOT_REPRESENTABLE_RESULT_UNKNOWN、stage=response-encoding和原操作查询指引。响应失败不撤销业务，不隐式重发或伪装为未执行。

M13/response-budget保存缺陷复现、实际101份源码/822检查与逐源一致性结果；M13/assembly-integration/combined-quality-03在新仓库外目录通过20项测试及原quality门槛，含真实TCP的超大/非法Unicode写响应未知、零自动重试及后续连接可用。M13/capability-online-01为首次下层独立Server/Client证据；随后已修正用户奖励样本，将已核实的排行容量拒绝明确为REJECTED_BEFORE_COMMIT并保留稳定错误码，其他异常仍为未知；客户端改严格UTF8解码。修订后的正式工程M13/capability-online-02通过原quality及三个独立进程场景，保留Boss已提交、排行拒绝、通知未执行及原键查询的分别责任。

## 正式职责准入与命令行

桌面与正式CLI现在共用BlueprintFileReader，按实际UTF8字节最多读取4MiB+1，超限/非法编码在解析前给出不含载荷的中文错误；句柄在finally释放，失败不替换未保存设计。此前桌面可整文件读入超大蓝图，现在收紧到CLI原有4MiB上限。CLI对应failureType为BlueprintFileReadException，failed/exit1与成功/业务拒绝输出形状保持；JsonFileAccessPort签名不变。证据M20/blueprint-input含真实磁盘、受控短读/失败、实际CLI和工作台widget，原生Windows此变化尚待重建复核。

### 连接准入调整（实施中，待新工程验收）

新增共享NettyConnectionAdmission由服务组合根拥有，TCP/WS借用；maxConnections稳定键和生成默认256不变，但服务内所有所选TCP/WS合计，含WS升级前、TCP初始化前及实际关闭前的连接。每个listener允许一个受控accept/拒绝临时槽，用户态已接受channel上界N+L；OS backlog与业务准入不同，TCP connect成功不代表已准入。拒绝槽必须真实关闭才继续接收，不使用无界待关闭队列。

原公开构造签名保留；TCP defaults及没有显式共享预算的WS构造使用私有256/1预算，替代此前实际未限制的旧默认；需要更多容量的直接Java调用方必须显式配置。TCP显式预算和共享budget必须一致，不能暗取最小/最大。stopAccepting只停listener并确认父级交接静止，保留已接入连接排空；termination才表示完整资源结束。旧termination尚未结束或异常结束的同server对象拒绝重启，防止旧owner丢失；正常完整停止后的重启另建epoch。HTTP/UDP内部资源跟踪同时回归，借用IO所有权不变。这是已批准的0.x行为调整，当前仍在实施，不表示混合传输/性能或全部期限已通过；详细验收清单见主plan的F01/F07证据。

启动输入读取收紧：ServiceSettings/ServiceCredentials在原文件大小预检之外增加实际字节读取上限；properties仍64KiB，身份文件仍min(1MiB, limit×200)，0/负行数在打开文件前拒绝。文件在预检后增长不再绕过预算。凭据格式、严格UTF8、参数范围和资源前拒绝保持，未增加普通必填参数；受管解析器修改须按原来源/再生规则审查。证据M14/startup-input包含真实Java合成输入及新仓库外工程原quality，不外推全部网络期限已生效。

四项在线贡献的旧runtimeGap已按上述实现/运行证据解除。稳定ID、蓝图版本和唯一service.assembly-v1输出器保持；不解除旧架构目录的持久化/跨区/定时玩法等更大契约缺口。当前为无房间、单进程、有限内存状态、回环TCP/WebSocket与明确规则；六能力本轮实际独立进程证据为TCP，不能推导TLS、外部provider或多节点已完成。

新增generate_service_project.dart消费已审查蓝图，复用桌面同一生成流程；文件读取上限4 MiB，普通输出为文件数量/详情路径，不宣称运行通过。RepositoryGenerationService的早期准入异常现在保留完整readiness，CLI与UI可读取同一消息/诊断码/位置，而不是只显示首条文本。实际CLI缺入口负例在来源读取/写盘前拒绝，正式组合生成与五份业务文件再生成均已验证（M13/formal-admission）；422受管输入含ownership与5用户文件全部SHA不变。新桌面和独立选择/移除验证仍待完成。

11月6日后续验证：四能力独立选取与组合移除后的五工程均通过原quality；真实Windows从空白建立六在线能力的无房间game，仓库外quality和三组独立TCP Server/Client、业务替换、草稿恢复及导入后桌面再生通过，427非构建文件SHA不变。证据M13/formal-selection-01、M24/desktop-support与desktop-support-online-01。审查页唯一生成动作前移到首屏、完整来源记录按需展开，新Windows二进制已实际点击复核（M24/review-flow/windows）。此UI位置调整不改变蓝图稳定引用或准入规则。网络握手/全程期限、分布式策略及最终交付仍须后续完成，当前TCP结果不外推WebSocket或公网TLS。


## 需求关联及初始化期限（本轮增量）

文字需求新增显式意图：关联已选能力的验收计划，或需要实现的自定义运行规则。确认只确认意图，不宣称自由文本已实现；完整案例与稳定ID保留，生成报告始终标未执行。自定义规则未接通继续阻断。未知模式、重复或失效服务引用明确诊断，UI/CLI使用同一解析结果。原生新空白工程已完成输入、两阻断修复、保存与导出（M20/requirements-desktop）；该工程运行尚待补验。案例ID后缀不推导实际种类，改为恢复案例时原引用保持。

F01后续证据已补：M14/mixed-admission-01正式混合工程通过原quality及N=4/N=6 TCP/WS共享准入、超额拒绝和跨传输释放恢复；再生成及受管修改拒绝后原431文件摘要一致。该结果不是性能或所有网络期限通过。

新增runtime.network.initializationTimeoutMillis，默认10000毫秒、范围1–300000，项目默认→允许的服务覆盖→明确运行覆盖；0非法。本地服务没有此有效配置且不取得网络资源。生成TCP/WS采用APPLICATION_AUTHENTICATED模式，从parent接受连接算绝对期限，经worker注册/协议升级，到首次通过凭据及同连接身份检查才完成。零散字节、无效凭据或排队不重置；到期要求关闭并拒绝迟到业务，实际关闭前仍持有原准入预算。它不替代业务响应等待、完整请求或实际写出期限。

直接Java调用方原构造保留，委托NettyInitializationOptions.defaults()的10秒TRANSPORT_READY；TCP无TLS无需首包，TLS需成功握手，WS需实际Upgrade。需要应用认证的调用方显式选择终点，在可信认证之后、业务之前调用ConnectionInitialization.completeInitialization并检查boolean；该接口本身不认证身份。TLS的ConnectionListener.onOpen现在在握手成功后发生，避免业务误认未就绪连接。框架quality-02的125项及生成配置4项/分析已通过；TLS回调时序补验、正式生成工程的初始化运行和新桌面尚在进行，不用这些有限证据关闭全部期限目标。


后续 F02 验证（11月6日）：框架最终quality-03为127项，含真实TLS onOpen顺序/未握手/畸形/超时。生成配置143个合同case和185项Dart检查、受控Network/Hub的81项检查通过；受控传输不冒充网络。新正式混合工程01因原生命周期测试替身未实现ConnectionInitialization失败，保持原断言/时限，只迁移替身后新工程02通过原quality20及五个独立进程场景。证据M14/initialization-integration，短期限变化探针与新桌面尚待。

M02一次职责分配：ServiceAssemblyPlan共用未覆盖在线需求差集，编辑用例预览明确目标及增量，应用时重算拒绝陈旧集合。单服务可一次确认，多服务无选择时不再默认第一项；不会抢其他服务的职责或创建数据/监听/进程。重复或失效ID保留并拒绝歧义编辑。蓝图schema、稳定ID和原勾选入口保持；定向33+18测试通过，实际桌面比较未执行。

M01文件保护诊断修正：此前旧文件预检统一返回managedFileRemovalConflict，即使该文件仍会重写。现在此次输出仍含该路径时使用既有managedFileModified（拒绝覆盖）；移除路径使用managedFileRemovalConflict（拒绝删除）。稳定enum/code均保留，调用方应按实际类型呈现，不能继续假设所有旧文件修改都属于删除冲突。保护/事务顺序和原断言保留，27项真实磁盘writer/冲突及10项结果显示测试通过；正式工程02实际CLI再生434文件字节不变、README精确篡改返回覆盖类型且未部分写入，finally恢复原字节。旧日志保留原时点返回值。

11月6日07:05问题定位补充：审查中的“去处理”和需求追踪中的“修改此条目”现在传递原始问题及稳定需求ID。唯一目标直接定位到条目，原问题说明和返回审查同屏；重复、失效或冲突引用只定位文字区域并解释，不代选首条。编辑/切页/导入后的陈旧定位失效，不修改蓝图、准入和验收状态。新回调与焦点参数可选，旧组件嵌入可继续按步骤导航。root已复核8文件及82项相关Flutter测试（M20/requirement-navigation）；Windows原生验证和完整工具门禁尚在执行。M01改动另已在正式F02工程验证受管README修改被明确拒绝覆盖，434文件恢复后原字节一致；该结果不代表全部桌面恢复用例完成。

11月6日08:39续验：完整工具15步1412测试、693输入无漂移及Windows Release通过。原生已复核单次六职责分配、两入口精确问题定位、编辑后失效提示及返回审查；依据M20/requirement-navigation/native/usability-result.md，保持稳定ID与原确认语义。原手工空白文字需求工程已由桌面生成并通过quality20/三TCP业务场景/五用户扩展/真实历史缺口恢复；再次原生生成后2088文件摘要保持，见M20/requirements-desktop/native-generation/acceptance-result.md。报告中的notRun仍是生成时计划状态，外部实际证据只认证那条精确恢复案例。

F02短期限在generated-run-03通过100/400ms真实TCP、未完成WS升级及升级后未认证三路径，较长配置实际更晚关闭；认证TCP/WS同连接空闲600ms后仍可请求，无效token不能完成初始化。root核对428输入/582构建产物/8driver无漂移及13PID已退出。原Windows PS默认路径恢复运行；ZERO_ACCEPTANCE_POWERSHELL仅为验收材料ACL helper新增可选绝对host路径配置，未配置保持原powershell.exe，非法值拒绝，无隐式切换，业务框架不依赖此变量。原启动失败和用户临时关闭360事实保留。全部读写/请求/总关闭期限尚未完成，不由F02验证替代。

M01标准控件本地化：中文工作台统一使用zh_CN和Flutter SDK的Material/Widgets/Cupertino委托，复制/粘贴等标准菜单不再依赖默认英语。蓝图及稳定ID不变；构建新增SDK本地化与intl0.20.2锁定依赖。M01/localization记录锁定恢复、分析和40项既有测试通过，Windows原生菜单仍待核对。

M01原生补验已完成：Release构建exit0，实际窗口全选、剪切、复制、粘贴显示中文，未修改或保存既有草稿；关闭后窗口清单确认退出。证据M01/localization/native-*.png及result.json。验收process helper现在对compiler/launcher启动失败提供安全OS错误码、阶段、UTC和耗时，不改变执行方式/重试/Job/期限；三项注入失败合同通过，实际失败原因仍需探针。

## 不完整应用消息读取期限（F03，阶段验收通过）

新增 runtime.network.partialReadTimeoutMillis，默认10000毫秒、范围1–300000。沿用项目默认→允许的服务覆盖→明确运行覆盖；0、负值、超界及错误单位拒绝，不增加普通必填项。生成 TCP/WebSocket 在创建资源前构造 NettyPartialReadOptions，并在装配报告解释最终值及来源。本地服务没有此网络参数，也不取得对应计时资源。

期限从首个应用字节开始，到完整TCP帧或WebSocket聚合消息结束；后续字节、分片及控制帧不刷新，完成后的业务执行不计入。与连接初始化期限独立；TLS仅覆盖解密后的应用字节，不声称覆盖未解密的半TLS记录。到期请求关闭，真实socket关闭前不归还连接名额；同连接此前请求仍可能提交，按既有收据查询责任恢复。

直接Java调用方旧构造保留，委托新的10秒有界默认；最完整构造在initialization后追加partialRead。此前可能长期保留的半帧现在会过期，确有慢链路需要时显式配置合法期限，不能靠零散进度续期。协议编码、长度/身份/JSON边界及用户业务文件归属不变。来源绑定需读取当前源码并按既有受管保护规则再生成。

截至此记录：共享配置5项测试和模板/fixture Dart分析通过；框架真实TCP/WS、正式生成运行与再生成仍在验收中，不以元数据或报告出现作为能力通过。证据M14/partial-read-integration及M14/partial-read，productionReady=false。
F03升级交接补正：检测到WebSocket升级请求同批携带提前wire数据时，原HTTP codec移除可能把原始字节绕过wsdecoder转交下游。现在在一次性升级交接保护中明确HANDSHAKE_REJECTED、释放缓冲并关闭；101完成后的正常首帧仍由原协议parser处理，不改变00/07/08/13版本准入。框架quality-01含144测试通过；不把提前输入拒绝说成支持提前发送。独立生成输出正在复验，证据M14/partial-read。
2026-11-06 11:05补验：框架quality144、参数合同143case/53项、正式独立online15/offline5及518文件再生、471来源三方SHA通过。随后真实Windows手工输入800ms，原生生成的新自定义工程在双Java进程中实测803ms；TCP/WS两档期限及完整请求慢业务均有独立quality证据。见M14/partial-read-integration/result.md、M04/generic-service/result.md。旧段落保留验收当时边界；F04–07和性能仍未完成。

## 纯自定义业务服务（M04，通用闭环阶段通过）

服务的serviceFeatures现在允许显式空列表：表示只取得通用ServiceBusiness扩展入口，不选择聊天、数据等附加参考能力。旧缺失/非法声明仍须修复；既有能力稳定ID及绑定不变。纯自定义服务增加contract.service.<服务ID>.customBusiness及真实仓库来源绑定，在线仍要求明确进程/入口/认证/有界参数；本地仅基础源码，不取得监听、执行器或外部provider。自由文本运行规则仍不自动实现。

空能力默认业务明确返回OPERATION_NOT_SELECTED，生成报告标developer-owned-ServiceBusiness；业务由开发者在非受管包实现并注入现有组合根。审查显示框架扩展责任，不再把未选附加能力当作必须勾选游戏功能。纯本地服务可以没有有效运行参数，因此生成质量测试保留有参数原断言，并增加空配置/重复键拒绝分支；不放宽参数校验或质量阈值。旧有效蓝图无迁移必填项；从空列表开始的项目需首次绑定真实来源。productionReady=false。

2026-11-06 11:05补验：原生从空白建立纯自定义在线服务，零附加能力，实际TCP/WS接入、参数覆盖、保存/导出、重启恢复、生成及仓库外双进程运行通过。侧栏统一显示自定义业务及接入数；纯本地无参数显示无附加运行参数，空项目/缺入口仍阻断。独立online8/local4原quality、用户Service替换和333文件再生/受管拒绝通过；新原生工程quality8、277文件再生及250来源三方SHA通过。完整工具15步骤1417测试且693输入无漂移。证据M04/generic-service/result.md。预设移除房间、多节点、性能及最终候选仍按主plan验收，不以此段推广所有自定义组合可运行。

## 写完成期限与服务出站预算（N14-F04，切片验收通过）

首切片为NettyOutbound添加准入起算的绝对10秒默认写期限，显式期限合法范围1–300000整毫秒；超时请求关闭精确连接并用WRITE_TIMEOUT表示远端结果未知。EventLoop恢复后拒绝已过期的排队发送，不编码或迟到写入。期限不包括本次发送准入前的业务处理；不是操作总期限或强制终止阻塞代码。

真实write promise与flush全部结束之前仍持有额度和发送完成责任；Future取消和超时关闭请求均不提前归还。已有依赖sendFrame完成信号的顺序帧/推送排空语义保持。新增NettyOutboundPolicy承载明确写期限与可跨TCP/WS借用的服务预算，不取得线程或连接。TCP/WS完整构造器末尾可传同一policy，options中的总额须与policy一致，构造时在IO前拒绝冲突；旧构造保留但采用10秒写期限及独立listener预算。policy由服务组合根持有，不因listener停止或重启清空尚未结束写的计数。

可组合ServiceNetwork每服务创建一次policy，所选TCP/WS显式借用。新增启动配置runtime.network.writeTimeoutMillis（默认10000，1–300000毫秒）、maxPendingBytesPerConnection（默认524416字节）、maxPendingBytesTotal（默认8390656字节）；两项字节范围128–268435456且前者不得大于后者，包含输入/编码上界/固定开销，配置小于单次消息所需预算时明确拒绝发送。项目默认→显式允许的服务覆盖→外部启动覆盖文件按原规则生效，报告保留来源和networkOutbound语义，未选网络不取得这些资源。

迁移影响：双入口由原来每listener一份total收紧到同服务一份total；maxInflight只控制业务在途，不再使用max(4,maxInflight)×131104推导出站额度。原来依赖该隐式关系的工程应审查并显式设置两级字节预算。旧蓝图可使用新目录默认值，无需改稳定ID；已绑定来源摘要变化须按现有审查流程重建，不删除用户业务或手改受管文件。旧已生成二进制不会自动变化，需重新生成、构建和重启。

provider-quality-01原156测试及静态/覆盖门禁通过；真实TCP/WS慢读200/700ms、共享争用与独立服务隔离、释放恢复及端口重绑有本轮证据，见M14/outbound-deadline。工具完整门禁1419项、693源码无漂移；新仓库外online15/local4、真实组合根200/2000ms慢读行为、双Java业务替换与337文件再生、286来源一致已通过。新Windows参数展示/冲突及来源已原生复验，见该目录result.md；不代表全Goal最终交付。定时仍依赖EventLoop；不称网络期限覆盖业务总期限、强制终止或完整反作弊。


## 请求全程期限与有界入站（N14-F05，请求切片已验，完整关闭交汇仍待F07）

新增RequestDeadline：完整应用帧准入时固定单调期限，跨执行器、鉴权缓存、replay队列、业务及响应写入显式传递。ServerFrameHandler保留两参函数式入口，新增带期限三参默认方法；需要跨异步执行域的实现必须覆盖三参方法并继续传递，不能用两参方法引用丢弃上下文。BoundedFrameHandler在取得许可前和实际开始委托前复查，已开始委托的许可仍至其真实完成，取消/超时不伪造取消成功。旧两参直接调用没有传输准入时刻，不能称为完整请求期限。

ServerOptions新增frameRequestTimeout及withFrameRequestTimeout，TCP/WS默认10秒、合法整毫秒1–300000。既有构造使用默认；with配置保留已设期限。HTTP保持独立httpRequestTimeout；UDP/KCP显式设置该TCP/WS期限会被拒绝，不宣称其新能力已接通。生产TCP的握手控制帧仍受连接握手/认证期限约束；在鉴权期间等待的应用帧和replay检查保持原请求期限，到期关闭，不迟到进入业务。REQUEST_TIMEOUT表示此前阶段可能已执行；错误阶段不包含token或业务载荷，不自动重试。

NetworkTuning原maxOrderedInboundFrames/maxOrderedInboundBytes/withOrderedInboundLimits统一更名为maxInboundFrames/maxInboundBytes/withInboundLimits。原TCP顺序预算扩展到TCP并发及WebSocket；已准入帧从队列到业务观察和响应实际写结束都计数，过载关闭且不执行业务。源码调用者须替换三个名称，构造数值顺序不变；仓库net-probe、runtime-kcp及两个生成模板已迁移，未保留两份冲突配置。KCP之前没有实施该TCP队列策略，复制配置更名不代表新增KCP总期限。

生成工程共享配置增加runtime.network.totalRequestTimeoutMillis（10000毫秒）、maxInboundFramesPerConnection（16条）、maxInboundBytesPerConnection（262208字节）。两级入站范围分别1–65536和128–268435456，估算包含载荷、扩展字段和每帧128字节。与旧requestTimeoutMillis业务响应等待、writeTimeoutMillis写期限取先到者；不要求任意大小关系，阶段不续期。服务实际业务maxInflight与传输帧责任分别持有。项目默认/服务覆盖/环境文件继续共享原解析优先级；未选网络不生成有效参数或取得网络资源。再生成后用新受管默认配置，已有外部覆盖文件可仅写覆盖项；完全手工构造ServiceSettings的调用者须补齐三项。

本轮证据M14/request-deadline：框架原quality171通过；受控鉴权与replay迟到/原期限、真实TCP/WS200/700毫秒、独立生成应用200/700毫秒、业务许可不提前归还和两项入站预算实际效果通过；新外部online原quality22/local4、双JavaService替换和实际端口释放通过。随后Q10统一production安全队列前的Request预算，实际replay完成前不归还；修复后原quality174、新独立online25/local4、双Java扩展与340文件再生通过。完整工具1421/693源码无漂移、受影响调用方质量和Windows原生参数复验通过；工具门禁早于Q10 Java内部修复，匹配证据分别记录。EventLoop终止后晚回调仍由F07验证，不提前声称最终验收或性能达标。EventLoop阻塞时实际关闭可以迟到，恢复后不能开始过期请求；不是强制终止用户业务的机制。

## 关闭期间异步完成（N14-F07，有限切片已验）

TCP业务/响应实际完成之后，若EventLoop拒绝投递，线程安全Request仍归还真实完成的入站责任，并一次报告失败及请求关闭；禁止在完成线程运行顺序队列或生产生命周期状态机。尚未结束的业务/replay不能通过关闭或取消提前归还。production状态机正常关闭后，迟到认证/reconnect/replay结果不再投递，replay实际额度由独立完成回调释放。

ConnectionListener.onException实现现在明确需要线程安全、非阻塞：通常在传输EventLoop调用；关闭时EventLoop拒绝投递的兜底允许由实际完成线程调用。不要依赖仍可用的EventLoop、执行阻塞清理或重发业务。签名不变，没有新增线程/队列或重试。重新生成工程会复制当前框架来源，旧二进制需重新构建。

首轮原quality177及真实TCP顺序/并发的EventLoop终止后完成、受控成功/失败与认证/replay晚完成通过，M14/activity-close。原130字节未释放失败复现保留；后续独立工程/活动口径/组合根总关闭尚未完成，不能据此称整个F07或Goal已验收。

后续独立lifecycle工程原quality31/local4、实际TCP活动/空闲、双Java扩展与342文件再生通过。另修复推送排空顺序：已提交的推送现在与已接收请求共用同一个drainMillis窗口，在关闭连接之前等待真实完成；此前先关连接会提前截断该窗口。到期仍关闭并保留失败，尚未通过授权的任务不在关闭后启动新写，不增加期限或自动重发。重新生成会更新ServiceNetwork；未选推送的工程不新增排空任务。新statePush工程原quality12/local4及真实TCP+受控慢写、customProbe用户替换通过，完整工具/Windows仍在收尾；多服务关闭预算及最终候选保持未完成。

当前TCP/WS可组合服务的关闭预算解释：drainMillis=D是停止接入、业务和已提交推送共享的单个排空窗口；closeMillis=C是每资源owner的一次累计关闭额度。L个入口的服务，其显式等待额度保守和为D+(L+3)C（L个listener、连接关闭回执、共享IO、runtime）；多个服务依次关闭会累计。此式不包含任意同步用户回调/OS调度，不是进程硬退出期限，不引入额外必填参数。双服务D=C=100ms实测一个慢owner251ms/两个420ms，失败原因保留、四端口释放、真实业务仅在显式释放后结束；原quality7及278文件再生通过，见M14/activity-close。不存在静默把实际未终止任务当完成的成功路径。

## JSON字节预算分配优化（M22有限切片）

没有公开API、错误码、默认值或蓝图格式变更。严格JSON预算检查不再建立一次临时UTF-8字节数组；仍拒绝超过65536字节、非法代理、重复字段或超深嵌套，HTTP响应的防御性副本保持。已有工程重新生成并重建才采用该源变化，受管修改仍拒绝，用户Service保留。

原JSON/HTTP及依赖quality通过（JSON15/HTTP14/net177），新仓库外HTTP真实CRUD和用户响应扩展/346文件再生/330来源一致通过。8/60KiB每次少分配8208/61456字节，尾延迟同版波动仍超过冻结门槛，不能宣称整体性能达标，详见M22/http-allocation/result.md。F07工具1421/693无漂移、Windows及多服务预算复核已完成；门禁之后的README预算说明有readme-generation-01定向渲染证据，不覆盖最终全目标。

## 追踪上下文基础（M19-F01，0.x）

TraceContext的canonical record增加boolean sampled；三参数构造保留为明确已采样的便利入口。反射/序列化使用record components的调用方需处理第四字段。traceId必须32位、spanId及非空parentSpanId必须16位非零小写十六进制；以前任意文字、带连字符UUID、截断/补零的值不再被伪装成标准traceparent。普通ZeroLogRecord的关联traceId未改变。外部version00格式非法时extract仍返回空；sampled保留实际低位，never不再传播01。这不是身份认证。

使用scoped span须在创建线程按后开先关顺序关闭，错误顺序现在拒绝且保持子scope。非法名称在startSpan前拒绝；导出模型或同步exporter失败时exportResult也终结失败，不永久等待。原quality zero-log45/runtime-log3及依赖通过，五失败复现见M19/foundation/result.md；尚未宣称异步全链路/跨进程span或有界外部导出已接通。

## 异步追踪与内容边界（M19-F02，0.x）

异步操作使用TraceRuntime.startDetachedSpan(name,kind,parent)，显式传父上下文；null表示新根。此span不安装ThreadLocal，可由实际完成线程结束。登记任务时用capture(Runnable)，或runWithContext显式安装；旧wrap仍立即调用supplier，不能把返回stage的任意续段当自动传播。scoped span继续创建线程后开先关。

SpanData.error从Throwable改为TraceFailure枚举，需重新编译自定义exporter并映射FAILURE/TIMEOUT/CANCELLED；TraceSpan.error(Throwable)入口保留，但不保存消息/栈/cause。不要从追踪数据提取原异常详情，具体稳定错误码使用已有安全日志通道。属性最多32项/键64字符/值256字符/累计4096 UTF-16码元，超界及秘密字段在保存前拒绝，用户标识默认脱敏；直接构造SpanData也不绕过限制。

默认不可关闭日志策略现在拒绝普通属性/消息中的独立Bearer凭据值，需将此类诊断改为不含凭据的固定原因码，不能关闭安全门。原quality52/runtime-log3及实际复用线程/异常/取消/敏感内容测试见M19/async-safety/result.md。此时尚无完整外部导出预算/真实RPC父子链路通过声明。

## 导出在途与关闭（M19-F03）

可显式用BoundedTraceExporter拥有并包装既有TraceExporter，maxInFlight为1..65536，closeTimeout正值且不超过5分钟。没有额外队列/线程/隐式重发。取消返回观察不归还实际名额；关闭超时不关闭仍在使用的出口。实际完成后可显式再close补清理，同时仍报告首次失败；下游同步close自身须有界，这不是进程硬退出保证。

新包装需要组合根真实接线才生效，当前不能仅凭类存在宣称所有出口已有预算。原quality59/runtime-log3及有限受控stage证据见M19/export-budget。F02补用已有LogTextEscaper共享Unicode显示控制边界，名字/属性中的行分隔及双向控制在保存前拒绝，普通中文/合法代理对保留。

### 已成功导出阶段的名额归还（M19）

JDK 原生 `CompletableFuture` 已成功时，有界出口可立即归还名额，返回独立的只读完成观察。自定义阶段继续通过其回调观察，未完成、失败、取消或未知的阶段按原契约处理。框架调用方按原 Maven 入口重新构建。已绑定来源的生成工程通过桌面来源重审或 `review_service_source.dart` 应用新摘要，再对同一目录生成。用户扩展继续由用户文件承接。

`zero-log` 原质量门禁包含两项新增边界回归。仓库外追踪工程重审后只有导出器、蓝图和两份清单发生字节变更，内存出口及再生保护通过。有限负载采用等量分段预热，保持原计时、分配和稳定性门槛，单次预热的超限结果仍保留。见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 M19 续接记录。

# M19 RPC父上下文与查询追踪迁移（2026-11-06）

RpcRequest末尾增加可选traceParent record component；旧8/11/12参构造保持空字段，已编译调用方需按0.x变更重新构建。RpcCallContext克隆保留父上下文，RpcClientFactory和Kafka实例reply重写同步携带。普通traceId仍是原关联标识，不从父上下文获得身份或授权。

空parent编码仍为逐字节相同Kafka v1；显式55位parent使用v2，新增接收端同时读取v1/v2。先升级所有接收方，再启用追踪；旧节点不支持v2，框架不自动重发或降级丢字段。未知版本/非法长度/尾部仍拒绝。实际原quality及golden见M19/rpc-wire/result.md；不是实际Kafka链路通过声明。

QueryRuntime增加显式可选QueryTracing重载，旧构造仍关闭追踪。query编译闭包新增zero-log及其已有monitor契约，未选观测不取得出口/采样器/HTTP等资源；生成器使用共享来源定义且移除重复声明。QueryTracing构造成功拥有有界出口，QueryRuntime借用，外部组合根先关闭runtime再关闭tracing；启动失败同序清理。业务返回、超时、取消和权限不由导出成功决定；固定失败计数可检查，不会隐式重试。当前配置/UI和双JVM正式生成接线仍在实施，不能仅调用新重载就声明本轮完整追踪已验收。



## M19-F06 共享RPC启动参数与诊断owner（实施中）

蓝图复用ConfigValue，不改稳定ID/schema。项目默认→服务覆盖统一解析，禁止重复层、未知字段、错误单位/类型/范围和禁止覆盖的冲突；当前实际RPC组合只消费runtime.rpc.*，不会静默忽略其它配置。旧空配置仍按默认生成。八项定义在rpc_runtime_parameters.dart；身份材料仍外置，不混入非秘密资源。

Java新增QueryRuntimeOptions，旧QuerySettings.load/QueryMain重载保留默认；新生成的六类入口必需读取/rpc-runtime.properties，资源缺失/重复/未知值在Kafka资源前失败。默认请求3000ms、各端在途64、排空5000ms、每资源关闭5000ms；追踪默认关闭，采样1000/1000、活跃及导出各64、内存记录256。采样0表示仅传播不记录，其余预算不可用0表达无限。编程扩展要沿用生成值，应调用新带options/resource重载。

启用诊断后QueryRuntime独占QueryTracing及内存出口，关闭输出固定安全span/汇总字段，不是OTLP或全历史。借用自定义QueryTracing与自动启用冲突在资源前拒绝。首次关闭失败始终报告，后续显式关闭仅补追踪晚完成的清理，错误聚合有界。等待预算按资源/追踪阶段分别计算，不承诺stderr/OS硬墙钟期限。原安全协议及无隐式重试不变量保留。

生成增加受管properties、RUNTIME-CONFIGURATION.md及有效值/来源报告；必须通过工具改设计再生成，不直接手改受管文件。现有generate_service_project CLI移除入口专有ServiceAssemblyPlan筛选，全部由桌面共用RepositoryGenerationService准入；非法蓝图仍拒绝。六组合是现有消费者，不能作为自定义架构永久边界。计划预算现已采用共享有效值，网络handler与RPC provider额度区分；采样0仅传播不记录。原生参数部分通过但数字输入/错误恢复未确认，外部双进程仍未验；证据plan027/M19/shared-config，不能据此标为已交付。

调用入口本地等待先到期现明确REQUEST_TIMEOUT并保留原因，不再误报TRANSPORT_UNAVAILABLE；中断恢复标记，finally只取消未完成观察，不推断远端停止或重试。原quality02及最新独立quality03通过，证据M19/shared-config。

## M19-F07 RPC组合根的关闭失败与晚完成（2026-11-06，实施验证中）

`zero-runtime-bootstrap/CloseSequence`负责有限显式关闭顺序：普通资源只尝试一次，需补做晚完成清理的owner每次显式close继续委托；不创建资源、线程或自动业务重试。每项仅保留首次失败，附加保留首个致命错误，失败存储随声明条目数有界；不改变每个资源的期限预算。

QueryRuntime、生成NetworkRpcQueryMain及RpcMonitorMain复用此顺序；NetworkRpcConfigMain不再用额外closed早返阻挡内层owner。QueryRuntime借用的业务和追踪依旧不归其关闭；配置所选追踪出口仍由runtime独占。

行为迁移：首次失败后再次close持续报告历史失败，晚完成成功释放不意味着之前的超时没有发生。每次报告是新异常包装，避免try-with-resources自抑制；原cause保留，Error仍属致命类别，中断标记保留。共享错误为`ZERO-RUNTIME-RESOURCE-CLOSE-FAILED`，网络组合外层仍`ZERO-NET-STOP-FAILED`；依赖原RuntimeException具体类型或把重复close视为必定成功的调用方需调整。并发close串行，重复委托仅用于声明支持幂等的owner。

原blueprint稳定ID、业务Service接口、配置和source所有权不变。重新生成前还原受管修改或迁到用户文件；自有业务不会被覆盖。框架quality与受控监控/追踪已执行；关键组合的15项真实Kafka测试因本机引擎不可达跳过，原覆盖门槛失败并保留，不宣称完整组合quality通过，详见M19/composite-close证据。外层网络/监控固定预算及真实跨进程仍待完成。

F07补充验收（17:18）：QueryAwait.response统一QueryMain与监控CLI，实际读取requestTimeoutMillis，取代监控固定4秒；调用方继续使用异步QueryService，CLI观察取消不代表远端未执行。完整工具15步1432/901来源无漂移、根quality04/守卫、独立监控与原生800ms质量/扩展/再生通过；带Kafka组合quality及真实双JVM未过，证据M19/composite-close/result.md。

### 运行参数诊断身份（M01/M14）

六个RPC计划新增contractBlockers和configurationDiagnostics；原blockers仍投影完整不可变阻断消息，直接生成调用继续拒绝非法配置。内部rpcOnlyConfigurationBlockers改为rpcOnlyConfigurationDiagnostics，六处调用全部迁移；工具扩展若调用旧辅助函数，应消费结构化诊断，展示时取explanation。审查按诊断编号、路径、原因和相关服务合并同一问题，保留不同服务的问题和错误定位。蓝图字段、稳定ID、配置范围和默认不变，无需改已有蓝图。RPC入口不再宣称固定3秒，指向“配置与策略”的最终值和来源。验证见M01/rpc-diagnostics；这不改变Java运行行为或宣称跨进程验收已完成。

### 审查阶段错误恢复（M02）
CompositionReviewStep移除onAddRoomLifecycle/onAddIdentityAccess两个构造参数，main及7处测试调用已迁移。审查只修正已有设计；房间和身份房间示例仍从需求阶段明确添加，旧蓝图无需迁移。Flutter分析/109相关检查/Windows构建和原生RPC非法参数页面通过，见M02/review-recovery/result.md。

### 按查询隔离轮询位置与有限实例元数据（M17）

0.x行为调整：静态与发现桥接resolver不再共用单一全局轮询位置；交错调用不同服务时各自分配实例。保留旧构造，默认保留1024个完整查询位置，新高级构造可指定1..65536；冷查询淘汰后可能从首个候选重新轮转，因此不可把轮转次序当作业务亲和、去重或状态归属契约。默认查询缓存只保存位置，不缓存端点或取得新资源。工具尚无该高级保留预算的覆盖入口。

`RpcServiceInstance.weight`、`ServiceInstance.weight/loadFactor`现在拒绝NaN及正负无穷；调用方应在创建/发布模型前提供非负有限值，不能用这些值表示自动、无限或未知。零权重仍不接默认流量。Owner精确路由、权限及未知写查询责任不变，没有新增自动回退或加权策略。

迁移后用新来源摘要重新生成，用户扩展保留；如业务错误地依赖跨服务的旧轮询顺序，应改为显式职责/owner契约。原缺陷两项实际失败、修复后相关原quality以及独立生成状态见`.tmp-evidence/20261105-goal027/M17/routing-scope/`；真实Nacos/Kafka不由组件测试代替。

M22补充：静态resolver移除重复过滤，范围/健康/权重过滤仍由RpcServiceSnapshot执行。无API或参数迁移；重新构建或显式审查新源码来源后生成。旧保存来源与新源码不匹配仍必须拒绝，不能自动覆盖。有限ABBA证明每次至少减少约376B分配；延迟稳定性未达预算，不宣称性能验收完成。证据M22/routing-snapshot/result.md。

### Nacos发现通知预算与关闭责任（M17 DS03，接线进行中）

Nacos的最终实例快照订阅允许合并尚未投递的旧快照，每个订阅最多保留当前执行和一份最新待投递快照；本地接收序号拒绝较早回调转换迟到，不把它当远端权威版本。`coalescedNotifications()`可查看合并数量。订阅不能当逐事件可靠日志；需要完整业务审计/消息交付的开发者应使用对应业务持久记录或消息能力。

新增规范参数`zero.discovery.nacos.notification-capacity`，默认1024，整数1..65536，0不表示默认/无限。它限制同时保留的SDK订阅与本地操作通知总名额（含运行中）；全局监听器数量另受同一上限限制。框架配置优先于同名JVM属性，再优先于`ZERO_NACOS_NOTIFICATION_CAPACITY`和默认值；直接构造Settings可由既有extraProperties设置，强类型`notificationCapacity()`查看实际值。非法输入在SDK取得前拒绝；框架自用键不会转发SDK。当前共享工具UI/CLI及owner生成入口的参数接线尚未完成，不能仅凭此API宣称全链路配置已交付。

新增稳定`ZERO-DISCOVERY-OVERLOADED`：订阅或本地register/unregister/updateHealth的通知名额不足时，在SDK调用之前拒绝。SDK调用已经开始后的失败仍保持原结果不确定性，不能用这个错误解释已发送写操作。重复/失败订阅的远端清理若未确认，保留名额直到SDK确已释放，防止以失败绕开容量。

取消订阅会取消尚未投递快照，实际回调未结束前保留名额；stop在原请求等待总预算内等待SDK操作及回调，超时保留旧SDK、名额和首次失败。禁止在自身监听回调里同步stop等待自己，应由拥有者从外部执行关闭；该调用快速报错，不谎报关闭成功。显式后续stop可完成晚清理，但仍报告同一首次失败；清理完成后重复stop不再操作SDK，首次失败保持可见。仅在旧资源实际释放后才允许新的显式start开启下一生命周期。startup回滚清理失败同样保留客户端，不允许被新客户端覆盖。

首次quality失败暴露了旧测试“清理均失败后第二次stop静默成功”的断言，与本轮资源责任冲突；原测试/XML保留，现强化为首次错误对象保留、三类错误汇总、晚清理确实执行、重复关闭不再访问SDK、新生命周期可恢复。原等待时限/质量阈值不变。基础quality03通过，含并发回调顺序和实际owner/runtime调用方的quality04及生成接线状态以plan027/M17为准；没有真实Nacos通信结论。

### 发现运行参数与Naming实际超时（DS03）

NacosDiscoverySettings原来写入configRequestTimeout，该属性不控制Naming gRPC；现改用SDK实际读取的namingRequestTimeout。原错误键测试已改为真实Naming属性与RpcClientConfigFactory验证，先失败后修复。驱动请求重发固定为0；extraProperties显式要求非零或非规范重发次数会在取得资源前拒绝，不静默覆盖。锁定SDK也用此次数控制首次同步连接尝试，0转为异步连接，就绪仍由适配器预算观察；这不是禁用SDK连接恢复、注册/订阅补登记，后者不代表业务写重试或状态owner接管。

新增NacosDiscoveryTuning非秘密快照，requestTimeoutMillis默认3000、范围1..300000毫秒，notificationCapacity默认1024、范围1..65536；旧NacosOwnerPrototypeDirectory构造保持默认，新重载接收快照。classpath UTF-8配置最多4KiB，重复/未知/缺失/非法值均在provider创建前拒绝，错误不含配置原文。外部Nacos身份四字段及凭据材料保持独立，不新增秘密参数。

工具通过共享StartupConfigurationResolver和参数目录提供项目默认→服务覆盖，计划显示有效预算，UI/CLI保留同一结构化诊断。当前实际Nacos组合输出discovery-runtime.properties和来源报告，入口实际读取后才构造directory及后续资源；--configuration只输出非秘密数字和固定重发次数，不访问外部环境。未选Nacos或未消费的配置明确拒绝。OwnerStatePlan新增contractBlockers/configurationDiagnostics，原blockers继续提供完整消息列表，蓝图稳定ID不变。

范围：请求预算用于Naming gRPC单次操作及适配器就绪/停止观察，不保证SDK工厂、内部重连、同步清理或旧持久实例HTTP路径的总耗时。当前生成owner登记临时实例。旧来源绑定必须显式审查当前源码后重建，不能清除绑定绕过审查；受管文件仍拒绝覆盖用户修改。

Java原quality02及owner/runtime调用方、定向Dart/Flutter分析与测试、两个guard已通过。新独立非默认工程构建和--configuration通过；用户目录监听扩展首次因验收代码把healthy误传enabled失败，改用公开简洁构造后真实回调/恢复/取消通过，生产代码未为探针放宽。完整工具、再生成及Windows验收结果以M17/discovery-configuration/result.md及plan027最新记录为准；真实外部Nacos尚未验证，不把受控SDK或本地目录当作外部通过。

DS03 本轮补验：新Windows实际发现主入口漏接已修；原生编辑0拒绝→2345ms恢复→来源/导出/生成、独立quality/用户扩展/357文件再生保护通过。真实Nacos在2345ms/700ms预算下分别约2355ms/708ms失败，精确恢复后显式查询成功；错误密码403、通知容量7及关闭撤销真实通过，精确容器恢复初始停止。详见本轮M17/discovery-configuration/result.md与discovery-live/result.md；不把此有限组件验收称为完整PG/Kafka owner或跨进程追踪通过。

### 查询连接、启动与发布预算（DS10/CB01–04，实施中）

`QueryRuntimeOptions`现在包含`QueryConnectionOptions`。现有8参数和带重试策略的9参数便利构造仍使用有名连接默认；需要覆盖时使用完整构造传入不可变连接预算。外部身份材料的11字段及严格TLS/SASL/权限约束不变，不支持任意Kafka属性透传。

完整生成资源从14字段变为22字段。旧蓝图未声明新字段时由共享目录解析默认，旧源码快照仍必须显式审查后重绑定。新Java严格拒绝缺字段的旧properties，必须从工具重新生成、重新构建，不能只替换vendor源码。未选RPC不取得Kafka资源，原受管文件冲突保护不变。连接参数只在“连接与资源细节”中按需展开，继续项目默认→服务合法覆盖，不增加环境/实例隐式优先级。

新增前缀`runtime.rpc.connection.`下八字段：connectTimeoutMillis=1000、brokerRequestTimeoutMillis=1000、startupTimeoutMillis=10000、publishWaitMillis=500、deliveryTimeoutMillis=2000（均毫秒1..300000）；bufferBytes=1048576（字节16384..67108864）；pollMillis=100（毫秒1..1000）；maxPollRecords=16（条1..1024）。启动与发布完成期限不能小于broker单次请求期限，元数据/Java使用相同校验；不将0解释为无限。业务总期限独立，允许先结束，但实际发送仍可能完成，未知结果和在途提交责任不变。

QueryTopics现在使用单调时钟的共同启动期限，工厂/检查请求主题/创建回复主题共享剩余预算，Admin操作收到相同剩余值；关闭另按资源closeMillis观察（默认从旧固定1000ms变为5000ms）。启动失败保留主错误，关闭失败作为安全抑制错误，不输出SDK认证原文；启动成功但关闭失败同样拒绝启动。同步SDK构造/close本身仍由SDK实现执行，不宣称可强制终止任意阻塞第三方代码。

Kafka4.2.0原producer默认协议幂等已显式固定为true、acks=all、max.in.flight.requests.per.connection=5；协议重发由delivery期限约束，与逻辑安全重试开关不同，不提供业务幂等记录。16KiB消息边界、有限接收字节预算/权限/签名绝对期限保持。真实资源属性、总期限/取消/失败清理、共享规则/生成/UI及仓库外验收分层记录在M21/connection-budgets；连接预算有限链已通过完整工具门禁、实际桌面生成、独立quality及真实Kafka/故障恢复/再生，见connection-budgets/native-02；不据此宣称整个DS10完成。

## CB05-HC：HTTP 关闭失败与晚完成责任（有限切片已验）

现有 `DocumentHttpServer.open(port[, factory])` 不变。旧版首次关闭即标记closed，失败后重复调用会成功返回；新版每次关闭均保留首次失败并独立包装。排空结束后仍在执行的操作继续借用其数据owner，此时先关闭监听和执行域，保留数据owner，调用方应让自己的阻塞操作退出后再显式close完成资源释放。晚清理成功也不抹去历史失败。storage.close仅尝试一次，不隐式重试。

新增 `DocumentHttpHandler.activeOperations()` 为只读瞬时活动数量：写已开始但响应超时仍计数至实际退出。只能在owner停止准入后辅助晚清理，不能用作外部准入判断。四provider共享同一生成模板和CloseSequence；后续CB05-HP将真实预算输入放在properties资源，configuration/document-http.json继续只作为审查摘要。

本节实现/验证状态以M21/http-close证据和主plan为准；不得把受控storage关闭探针当真实数据库故障验收。

## 配置错误定位（2026-11-06）
审查的“去处理”现在按共享诊断里的服务ID及稳定参数路径展开并显示真实输入；没有唯一服务或参数已失效时显示核对说明，不猜测业务对象。不改变蓝图格式或有效值优先级，无需迁移已有蓝图。分析/完整Flutter279/Windows及原生455→4550定位恢复通过，证据M21/configuration-navigation/result.md；前述连接配置的桌面生成与真实运行新结果见connection-budgets/native-02。

## CB05-HP：HTTP 工程预算与关闭观察（有限链已接）

新增DocumentHttpRuntimeOptions，严格读取完整runtime.documentHttp六字段；无缺项回退、0歧义、重复覆盖或任意未知属性。连接上限默认256，执行名额默认64（均1..65536）；执行3000、HTTP输入与响应阶段10000、排空5000、关闭5000毫秒（均1..300000且HTTP阶段不少于执行期限）。HTTP连接接收后开始输入计时，接收完整请求重置输入计时，响应从派发开始单独计时，任一到期关闭连接；不宣称一个全程累计总期限。首次UI说明有误，已按真实网络实现修正共享元数据和生成说明，保留原生验收原时点记录。

NettyHttpServer新增带显式closeMillis的8参数构造；旧构造保持5000毫秒，原连接上限兼容行为不变。新closeMillis()读取有效预算，termination()返回最近启动真实终止副本，取消副本不改变资源owner。监听/连接/独占IO共用一轮关闭预算，借用IO仍由调用方管理。受阻IO短期限测试保留首次关闭失败并观察实际退出，未把超时当释放。

工具共享目录/解析/准入/来源及配置页已接唯一HTTP入口的工程作用域；所有数据域共享，不支持伪造服务或按数据域覆盖。实际输入为src/main/resources/document-http-runtime.properties；configuration/document-http.json仅审查最终值与来源。旧蓝图缺新字段时由目录填默认，旧生成工程必须重新生成、构建；不能仅替换vendor源码或编辑JSON摘要。原open(port[, factory])读取严格资源，新增open(port, factory, options)允许用户启动器传完整快照，整份替代、不隐式合并。

生成根实际将连接从旧无限制收紧到256；handler、网络阶段、连接准入、排空及网络/执行域关闭均消费同一快照。网络和执行域分别使用关闭预算，进程不是硬限时强杀；业务阻塞须显式结束。真实2条连接拒绝/恢复、600与180ms执行期限、2000ms半包输入、250+300ms关闭阶段/未知结果/晚完成/重复失败均有仓库外证据，界面2000→200冲突→定位→2000恢复并生成新工程。内存样本不冒充外部provider通信；0.x变化及来源显式重绑定见M21/http-budgets/result.md。

## M04-C02：服务器执行业务与脚手架责任

主要玩法位置为server不再要求生成器先完成具体玩法。已有类型化远端服务放入进程后，通过与本地联网/通用业务一致的ServiceBusiness入口装配；不会自动添加房间、多玩家可见、数据库或在线样例。业务状态一致性、规则及线程安全仍由开发者自己的Service承担；框架负责认证、有界执行、配置和资源生命周期。旧SERVER-07只在实际缺少远端业务落点时保留，不要求再填写旧logicRole。

稳定蓝图字段和ID不变，旧设计可直接重新审查。旧生成工程需用新工具显式再生成并构建；保留受管冲突保护和来源核验，不自动清除旧绑定。无Java公开接口或协议变更。本批CLI与真实Windows从空白生成、原quality/用户Service实际认证调用/读取期限/关闭/来源再生证据见plan027的M04/server-execution/result.md；完整工具门禁状态以该报告为准，不把业务规则或多进程/TLS/分布式整体标成完成。

## M04-C04：自定义修改后的来源重审

新增RepositoryGenerationService.reviewServiceSource和RepositorySourceReview；Flutter审查主阶段与CLI review_service_source.dart复用它们。准备阶段只读取所选源码，在临时副本上经过现有准入和绑定注册，展示来源摘要、模块及绑定差异；显式应用只替换蓝图来源与绑定，其他设计输入保留。应用时设计已变化则拒绝；正式生成仍重新核对来源，不自动清除旧记录。未知、修改或重复绑定及其他来源声明保持拒绝，不推断为可安全丢弃内容。CLI两步确认输出至不存在的新文件，原蓝图不覆盖。

稳定ID、蓝图格式、Java协议和公开运行接口不变；修改已有服务职责后可用新入口恢复，无需手删JSON。类型化本地模块不再被远端部署完整性提醒误报；未知、旧通用及远端角色保持原检查。旧生成工程继续受管保护，建议在新目录生成检查后迁移用户自有文件，不以来源重审授权覆盖受管修改。

本地数据模块＋同机数据/推送两个进程已通过CLI和实际桌面自定义修改、原quality/用户Service替换、真实隔离/认证/配置/关闭、333来源与366文件再生保护。原生恢复路径及失败记录见plan027的M04/mixed-process-resources/native-01/task-path.md；完整工具门禁及末次显示修复以该批报告为准，不冒充所有框架门禁完成。样例只验证框架资源接入，不新增游戏规则。

## M04-C03：同机多个独立服务进程

一个部署对象对应一个独立进程，roleRefs与显式refs一致，每个远端服务恰好有一个进程owner；“一台机器上的多个进程”允许多个独立职责，不自动生成通信、共享状态、实例发现或负载均衡。单进程边界仍拒绝多个进程。桌面可直接新建进程运行服务，移动后保留旧进程；仅显式移除没有服务、详细放置、外部引用的空进程。

生成ServiceApplication新增forProcess(processId, settings[, factories, rules])、forLocal及activeServices()；原单进程构造保持有效，多个进程不指定选择时明确拒绝。静态SERVICES是完整设计，不能当成当前活动实例。标准main新增--process <稳定进程ID> [外部配置路径]和--local [外部配置路径]；各进程只读取自己的身份材料，调用自己的业务/规则工厂及创建监听资源，纯配置校验仍覆盖完整已生成键。关闭只管理本实例资源，内存状态不共享；无需开发者拼装网络或管理线程池。

旧蓝图结构和稳定ID不变；使用新工具审查、再生成、重新构建，不只替换vendor。多个进程的自有入口须从默认构造迁移到显式forProcess，身份材料保存工程外；用户源文件保留、受管冲突及来源校验不变。CLI及真实Windows从空白的两工程原quality14、用户扩展、双JVM/认证拒绝/独立400与900毫秒读期限/状态隔离/停一不影响另一/端口释放及来源再生保护通过。完整工具1459项后修正独立进程LIFECYCLE-01提示，匹配全应用519、新Windows两次启动及审查复验通过；只更新派生诊断与ownership，不改变稳定ID。证据M04/multiple-processes/result.md，不将此切片当作混合本地能力、多节点/RPC/TLS已完成。

## M04-C05 TCP/WebSocket TLS 入口（2026-11-07，有限闭环通过）

`NettyWebSocketServer` 最长构造器新增末尾可空 `SslContext` 参数；旧构造器继续明文 WS，无需改调用。新调用须传服务端上下文，构造时拒绝客户端上下文；证书、协议及信任选择由组合根负责。本服务借用上下文，全部借用服务的 `termination()` 成功后才可由 owner 释放本机引用计数上下文；JDK 上下文不需这种释放。

TLS、HTTP Upgrade 与可选首次应用认证共用从 accept 起的初始化总期限，握手不续期。`onOpen` 只在 TLS 和升级均成功后触发，此时既有 `TLS_ESTABLISHED` 属性为 true；这不代表业务身份已通过认证。失败不回退明文，不在握手之前调用业务。

已生成项目不会被后台改写。框架来源摘要变化须通过现有显式来源重审并重新生成/构建；受管修改仍拒绝。工具和CLI共用端点安全模型、准入与生成；旧蓝图缺失security保持plaintext，显式null或未知值拒绝。地址/端口编辑保留安全模式，TLS→明文保留原地址并重新校验，不能静默绑定公网明文。框架验证结果及失败保留在 `.tmp-evidence/20261105-goal027/M04/tls-entry/`，以终态记录为准。

材料预检新增 `NettyTlsIdentity.loadPkcs12(Path, Path)`；`KcpProbeSettings.server` 保持原签名并复用它。PKCS12上限1MiB、密码文件上限1024字节；密码必须严格UTF-8单行，允许单个末尾LF/CRLF，至少12字符且非全空白。原probe的`strip()`和非法UTF-8替换不再保留：若旧文件靠首尾空格被裁剪才匹配密码，应明确修正外部密码文件；若密码本身含空格则原样保留。只接受恰好一个私钥身份，X509链全部当前有效；过期时间为链上最早到期。固定JDK TLS1.3/1.2，不自动轮换；业务token认证不变。加载器不改外部文件权限或内容、不缓存秘密、不取得线程/端口，输入临时数组清零不等于JDK内部密钥立即擦除。生成组合根先校验全部所选服务材料，再调用业务/规则工厂或创建线程/监听；未选进程和明文入口不读取TLS文件。


生成ServiceEndpoints固定声明所选端点及plaintext/tls，外部properties不能关闭TLS或新增监听。所选TLS新增<service>.<tcp|websocket>.tls.keyStoreFile/passwordFile两个外部文件引用，默认空；用户需提供受保护PKCS12、密码和独立业务身份材料。证书不放蓝图或输出。ServiceNetwork.Prepared只能由prepare创建且绑定服务ID与同一Settings快照，不能跨快照复用。旧公开Network构造委托相同预检；更新须正式再生成和重建，不手工只拷新vendor。

本批CLI混合本地/双进程及Windows从空白数据服务均通过原quality、用户Service替换、真实TLS TCP/WSS、证书信任/目标名/明文/业务身份/坏密码失败、配置期限和关闭端口释放、来源三方SHA与再生/受管拒绝。CLI为334来源/369文件，桌面326来源/355文件（含用户扩展）；具体失败和工具门禁范围见.tmp-evidence/20261105-goal027/M04/tls-entry/result.md。未测真实异机网络，未宣称自动证书轮换/完整反作弊/生产容量；跨服务与owner路由保留下一批。

## M04-C06-A：异步业务结果装配（跨服务接线的前置）

ServiceBusiness保持既有同步函数式接口，网络组合根改用默认executeAsync；同步lambda不需要改写。新异步实现使用ServiceBusiness.asynchronous((subject, request) -> actualStage)注入原业务工厂，无需自行join或创建线程池。纯本地executeLocal仍是同步接口，异步适配器的同步execute明确抛UnsupportedOperationException，不伪造异步本地能力。

返回阶段必须表示真实工作终态；框架只观察、不取消它。业务响应等待结束不归还实际maxInflight，异步异常/取消/空阶段均报告SERVICE_UNAVAILABLE_RESULT_UNKNOWN及原操作查询责任，不自动重试或输出异常正文。ServiceNetwork.activeRequests可观察真实在途。关闭仍按原drainMillis等待实际阶段，超时失败不表示已回滚或远端停止。

升级须正式再生成并重建受管接口/网络，用户业务文件保持。独立混合本地/两个远端进程原quality33、用户同步/异步适配扩展及真实TLS/plain调用、失败/读取期限/关闭已验；.tmp-evidence/20261105-goal027/M04/service-links。此段不代表架构links、跨服务路由、内部无监听服务或多节点已接通，C06仍继续实施。

## M04-C06-B：显式同进程服务调用（有限传输切片已验）

architecture.links沿用原集合，增加kind=serviceCall的类型化声明：sourceRef、targetRef、transport=inProcess与1–64个唯一ASCII业务操作标识operations；scope=role、scopeRef为调用方，refs恰含两个不同的服务。稳定ID与名称独立。旧链路不自动迁移成已实现调用；未知字段、操作、自调用、重复引用、循环、失效服务和不同进程阻断，移动服务保留原链路供修正。桌面在“能力与连接”直接添加/编辑/移除，不要求手写JSON。

ServiceBusiness新增接受ServiceCallContext的executeAsync重载与三参数asynchronous适配，既有同步与两参数异步不变。业务调用context.call(链路ID, 请求)进入固定目标业务；目标仍拥有自己的状态，身份从已认证调用方继承且须被两端允许，不转发token。原请求期限沿异步续段显式传递，不重新起算；源实际阶段完成后上下文不能再发起调用。边界复制有界JSON，内部错误不自动重试/回退，未知写仍由业务查询原操作结果。

ServiceCallRuntime仅在选了调用时生成，按所选进程注册实际服务，借用目标ServiceNetwork已有执行器，不新建线程池或监听。内部调用和目标网络业务共用目标maxInflight，观察超时/取消不提前归还实际名额。所有服务先停止准入，内部调用与网络共享同一起点的各服务drainMillis，不逐阶段续期。无调用工程不创建路由资源；ServiceCallContext为无资源的不可变接口。

升级需正式再生成并重建；不要只手拷新接口。非受管用户Service仍由writer保护，链路清单/目标状态owner/实际预算/资源owner写入reports/service-assembly.json。独立工程goal027-service-links-in-process-20261107-01原quality21项及用户扩展quality、真实独立Java客户端经TLS TCP/WSS调用alpha→beta与直接beta入口共享一个目标状态、身份拒绝与关闭端口释放通过。证据.tmp-evidence/20261105-goal027/M04/service-links/in-process-*。首次质量失败暴露响应编码错误分类回退，已修处理边界并保持原断言，失败日志保留。

完整工具15步1477项、770输入无漂移、两guard通过；Windows从空白两自定义服务/显式调用生成、独立quality12/用户Service真实双端调用/再生保护、草稿恢复与对话框间距修复复验通过。末次间距变动有独立分析/9测试/Windows build02证据。CLI334来源366文件、桌面255来源286文件再生无漂移，受管修改拒绝且无部分写。集中证据 .tmp-evidence/20261105-goal027/M04/service-links/in-process-result.md。启动间歇白屏仍未解决；此处只说明同进程传输，不表示跨进程Kafka/动态发现/owner lease/内部无监听服务和多节点已接通；它们继续作为C06后续A/B，不降级。productionReady=false。

## M04-C06-C 前置：owner调用继承总期限

OwnerRpcClient原构造与commit(command, traceId)签名保留，但0.x timeout起点从发送前移到commit入口，包含受管队列、权威路由和编码/签名前置。慢路由不再获得新的完整发送窗口；旧调用在相同配置下可能更早返回REQUEST_TIMEOUT。需要更大业务预算时应显式调整合法requestMillis并复验，不把每层重置当作迁移方案。

新增commit(command, traceId, remainingBudget)，OwnerPrototypeRuntime提供commit(command, remainingBudget)透传；上游传当前剩余Duration，取配置和上游较小值。零表示已过期、负数非法，不作为默认或无限。单调耗时约束本机预算，RPC绝对截止不续期；墙钟回退不会刷新本机窗口。没有新增计时器、线程池、重试或provider回退；不强制中断阻塞路由IO，未知结果与原操作查询责任保持。

已生成工程须显式重新审查来源并正式再生成、重建；非受管用户文件保持。原相关quality（owner-rpc28项及完整prototype依赖Reactor）通过；新仓库外工程原quality3、用户公开API独立JVM、316来源三方SHA与330文件再生成保护有匹配证据。该独立API运行显式使用模拟transport/内存存储；另有两份新独立provider/caller工程原quality与真实Kafka/PostgreSQL验收：36项通过、61个Java子进程均退出，未知提交/显式核对、故障恢复、租约和关闭通过；未选Nacos的3项未执行。临时ACL和暂停均恢复，两容器归还原停止状态。完整自定义owner装配仍未完成，有限结论见owner-deadline/result.md。证据 .tmp-evidence/20261105-goal027/M04/service-links/owner-deadline。productionReady=false。
## M04-C06-C：内部服务可不开放监听（装配依赖）

服务执行域现在由ServiceApplication按所选服务创建和关闭，TCP/WebSocket只是借用该执行域；ServiceNetwork独立公开构造仍拥有自身执行资源，不改变已有独立用法。网络只关闭自己的监听、IO和空闲定时任务，组合根在内部调用和网络共同排空后关闭执行域，再关闭状态。

有明确入站服务调用的目标可以取消全部TCP/WebSocket，不再生成运行中的监听、Netty IO或网络定时任务；孤立服务、无效引用和循环仍阻断。移除最后一条入站调用后须恢复入口或调整职责，工具不会自动添加端口。现有受保护凭据文件仍作为内部服务的允许主体名单；内部调用只接受上游已认证主体，不传递token，也不能通过executeLocal绕过认证。运行参数稳定ID和蓝图链接ID不变。

升级需重新审查来源、正式再生成并重建；用户业务文件保持。新CLI独立工程原quality10项、用户Service/两个实际Java客户端调用无监听目标、认证拒绝、预算与关闭等待、255来源三方SHA和286文件再生成保护通过。此处不是新的桌面验证，也不代表跨进程RPC、完整owner路由或多节点装配完成；后续仍按本轮A/B矩阵实施。证据M04/service-links/internal-service。productionReady=false。

本切片补充验收（2026-11-07 04:20）：实际Windows恢复此前从空白建立的双服务草稿，取消目标TCP，保留调用和进程，生成新的仓库外工程goal027-internal-service-desktop-20261107-01；原quality10、用户Service扩展/真实调用/关闭及255来源286文件再生保护通过。完整工具第二轮仅旧Flutter文案断言失败，修断言后完整287通过；生产SHA未变化，原失败保留。具体命令和边界见M04/service-links/internal-service/result.md。通用跨进程与写/owner路由尚未完成。

### M04-C06-C 操作语义与可信委托前置（实现中）

服务调用保留原transport=inProcess和operations语义，缺少semantics的旧蓝图读取为unspecified，不从read/submit等名称猜测只读或幂等。可选明确声明readOnly、idempotentWrite、singleAttemptWrite；同一声明中的操作共享该行为，不同操作行为应分别建调用。编辑仅修改操作名时保留已有传输/行为和稳定ID。空值/未知值拒绝，不能默认为安全策略。生成报告新增operationSemantics及显示名称，已有受管报告通过正常再生成更新，用户业务文件不改。

transport=kafka目前可保存跨进程设计，但共享准入明确阻断：实际adapter/身份材料/生命周期/写入恢复尚未装配，UI不得显示已可运行。该边界属于本轮正在实施的A/B缺口，不是长期不支持；下一步继续真实装配。

zero-rpc新增RpcRequestAssertion，将路由、载荷、关联及期限摘要绑定到已有SecurityMetadataSnapshot.assertionReference，再由既有签名器签名；没有更换Kafka线格式或自动修改旧客户端。接收端verify先校验绑定，再调用部署验证器，异步完成时仍受原墙钟/单调期限约束。取消观察不取消真实验证；不产生线程或网络资源。这里只提供可信委托框架接点，不能当成业务授权、反重放、持久幂等或完整远程接线。需要后续组合根显式调用，新旧身份策略不隐式互换。

本轮证据remote-assembly：原zero-rpc及依赖quality通过（含6个请求绑定用例），工具应用6/基础设施5/Flutter编辑测试及分析、两guard通过；完整工具/新桌面/真实跨进程未执行。本前置不替代C06完整验收。Checkstyle首次星号import失败与首次Flutter错误测试路径命令保留，修正后按真实范围重验。

### M04-C06-C 通用RPC接收与部署材料（仍在装配）

zero-rpc新增RpcRequestGate：同一服务的多个固定路由共享验签/排队/实际阶段预算，可信主体与权限显式传入业务，原墙钟和单调期限不续期。取消观察不能释放实际名额；stop阻止新准入和未开始的排队业务，已执行阶段仍须实际结束。组合根负责先stop/排空，再关闭精确注册、adapter和借用执行器。该门不提供防重放/持久幂等，不改变写入结果核对责任。

0.x源码类型迁移：原zero-rpc-query的QueryConnectionOptions移到zero-rpc-kafka，改名KafkaRpcConnectionOptions。QueryRuntimeOptions.connection()及对应构造参数采用新类型；直接调用者将import和构造类名替换为group.zn.zero.rpc.kafka.KafkaRpcConnectionOptions。八项字段、单位、默认值、范围与跨字段限制保持，已有properties、QueryRuntimeOptions便捷构造和RPC线格式不变。必要调用方和旧Query质量测试已同步；不保留第二份重复预算实现。

KafkaRpcDeployment提供通用组合根的显式外部材料预检与请求绑定签名，六键为bootstrap、username、password、trustCertificate、hmacKeyFile、expiresAt，文件必须为绝对路径、Java properties中的路径使用正斜杠。当前接线契约固定SASL_SSL/PLAIN/PEM及主机名校验，部署委托最多24小时、单请求委托最多300秒；非法/过期不回退。公钥证书读取并验证成快照，实际客户端不重新读取证书路径；秘密不能写入蓝图/报告。连接预算复用KafkaRpcConnectionOptions，业务名/权限/subject均不绑定固定QueryService场景。

当前仅框架组件、现有RPC回归工程中的用户API扩展和相应运行验收；通用ServiceCallContext的生成组合根、完整参数UI/CLI接线、真实桌面、写入与owner接入仍未完成，transport=kafka仍明确阻断。证据M04/service-links/remote-assembly，按result.md记录实际成功与失败，不以新增API代替装配交付。

### M04-C06-C 自定义只读服务跨进程装配（2026-11-07，桌面/整批验收仍待完成）

本段更新前述“Kafka一律阻断”的实施状态：同一服务调用模型现在对明确不同进程、readOnly操作、无声明权威状态的目标生成真实Kafka组合根。写入/幂等记录/原结果查询及owner路由仍是本轮必做缺口，保留设计与阻断，不以只读声明代替写实现；没有新增固定业务profile。

每个参与服务选择zero-rpc-kafka来源、十二项已有RPC参数和独立rpc.credentialsFile引用。无Kafka链路的工程不取得这些资源；沿用项目默认→服务合法覆盖，不加入隐式环境或实例覆盖。固定路由由项目稳定ID摘要、服务和链路稳定ID推导，报告列出主题/消费组/reply前缀。请求JSON仍为131072字节，RPC envelope为262144字节，发送缓冲小于envelope在资源前拒绝。两端RPC材料与原服务身份均明确；未选进程的无效材料路径不读取。

ServiceBusiness三参异步函数通过ServiceCallContext.call发起，框架处理签名身份委托、固定操作/路由、原剩余期限、实际在途和资源关闭。traceId为显式关联上下文，不称为完整分布式追踪。没有自动重试、内存回退或未知结果伪装；只读业务也须由开发者遵守语义声明。目标实际名额与入口共享，取消观察不提前释放。Kafka消费组用于无状态处理，不能替代权威owner。

0.x生成迁移：重新审查来源并生成，带Kafka的项目新增ServiceRemoteRuntime及真实外部测试；运行与mvn -Pquality verify均须按生成README提供外部Kafka及受保护材料路径，测试参数为-Dservice.test.settingsFile=<配置文件路径>，缺前置明确失败而非跳过。旧同进程/离线设计保持原选择，不自动升级为Kafka。业务自有文件和受管修改拒绝规则不变。KafkaRpcTopics从Query的Admin启动逻辑提取为传输模块共享实现，Query保留自身主题声明，旧启动/关闭预算不放宽。

当前证据：generated-wiring下根rpc-query -am quality03、两个guard、新独立工程原quality15项及用户扩展quality通过；真实TCP→调用进程→Kafka→无监听目标进程，身份/操作拒绝、关联上下文、200ms预算约211ms与700ms预算下450ms操作成功、目标停机无回退、未选材料不读、关闭端口释放通过。350框架来源三方SHA、387文件再生不变、用户扩展保留、受管修改拒绝且零部分写通过。完整工具门禁与实际Windows结果以主plan和该证据目录最终报告为准；不借上述证据宣称桌面、owner、性能容量或全Goal完成。首次模板替换顺序、缺Maven dependency:copy-dependencies前置、未注册来源及旧测试全集计数失败均保留并按原因修复。

2026-11-07 06:13验收更新：上述无状态只读范围现已完成原生Windows从空白建模→生成→仓库外quality→ServiceBusiness扩展→真实双JVM→再生成。700ms桌面默认与200ms运行覆盖实际生效。完整工具1479及773输入无漂移、Windows release通过；独立工程15+15测试、350来源/387文件保护通过，证据generated-wiring/desktop/result.md。仍非owner/写入或完整Goal通过；白屏与其余矩阵继续开放。

### M04-C06-C owner写入请求绑定（2026-11-07，外部复验中）

OwnerRpcClient现在将既有身份签名绑定到精确目标topic/group、资源分区、完整CAS/幂等命令、关联和原截止；原构造签名与外层Kafka编码保持。SecurityContext.withRequestIdentifiers仅派生可信调用标识，共享原单调身份到期状态，不续期。OwnerPrototypeRuntime复用RpcRequestGate验证绑定/主体/权限/reply前缀后显式传递身份和原单调剩余预算；OwnerRpcReceiver新重载在排队后、fence后和提交前保留原期限检查。组合根同时停止接收门与receiver并等待实际阶段，取消观察不提前释放。

0.x迁移：所有认证owner客户端/服务端应同步重新生成、重建；旧仅签身份而未绑定命令的请求明确拒绝，不能与新接收端混用。测试的null assertion只留在本地可信传输，不代表可运行的匿名网络路径。门先于业务的权限拒绝为RPC INVALID_REQUEST，停止接收为RPC TRANSPORT_UNAVAILABLE；已进入owner边界的WRONG_OWNER、STALE_FENCE、CAS冲突仍保持原码。QA协议夹具同步使用新绑定并保留精确错误码、无提交及恢复断言，不降低门槛。响应未作应用签名，Kafka TLS/ACL与broker信任前置保持。没有自动重试或未知结果回退。

相关模块原quality与两guard已通过；当前新独立工程和真实Kafka/PostgreSQL复验以M04/service-links/owner-boundary最终报告为准，尚不能据本段宣布外部通过或自定义owner装配完成。

2026-11-07 06:29验收更新：owner-boundary相关原quality及两guard、工具23+最终CLI8、两份独立工程原quality各5、真实Kafka/PostgreSQL正式36项及61个Java生命周期、两份各321来源/340文件再生保护通过。live-01旧wrong-subject错误码断言失败保留，校准精确接收门边界后新表族/代际live-02完整通过，持久状态不变断言保持。三个未选择Nacos项未执行；两个容器已恢复停止/未暂停。完整证据owner-boundary/result.md；不是自定义owner或全Goal完成。现有幂等commit核对不等于无副作用收据查询，继续补齐。

### M04-C06-C 提交收据的只读查询（实施中，未验收）

FencedStateStore新增findReceipt(StateCommitKey)，所有实现必须返回已提交StateCommitReceipt或明确未观察到；不允许默认空实现掩盖缺失provider。容量装饰器、内存和PostgreSQL及测试/生成QA装饰器同步实现。调用方必须自行授权资源/代际，返回空不证明未执行（可能在途或收据已归档），不得触发自动重发。历史结果不可用当前状态替代；DB错误继续失败。PostgreSQL表结构不变，按现有收据主键读取，不要求活租约。

0.x源接口调整：自有FencedStateStore实现需实现纯查询；StateCommitRequest与StateCommitKey的请求ID统一1..512个UTF-16单元，不可空白。旧内存超长ID不得截断或重新命名以继续提交，须由所有者核对归档/迁移；既有受限owner RPC样本ID范围保持。StateCommitReceipt结果版本必须等于原CAS期望版本加一。

新增PostgresqlOwnershipDatabase.existingSchema纯绑定入口；仅查询时不初始化schema。生成主类receipt requestId及OwnerPrototypeReceipts.lookup仅使用caller数据库材料，拒绝过期/不符部署主体配置，不构造Kafka/Nacos/租约/业务工厂。CONFIRMED是历史已提交，UNOBSERVED不是未执行；DB故障为非零失败。同步API须在业务受管IO域或独立管理命令运行，不在事件循环执行。数据库权限仍是实际授权边界，不宣称玩家/租户鉴权。

当前开发/证据位于M04/service-links/commit-receipts，尚未关闭本切片或自定义owner装配。

2026-11-07 07:02验收更新：纯查询有限切片已通过原quality、两guard、独立原quality/用户SPI质量、真实PG只读账号/未提交事务/历史结果/代际隔离/无活owner与Kafka/明确连接失败。324来源三方SHA、338文件再生保护通过；完整工具15步1479测试、773冻结输入无漂移，421文本4秘密模式零命中。证据commit-receipts/result.md。原实现记录保留为实施时点；自定义服务owner装配与最终Goal仍未完成。

### M04-C06-C 通用服务状态声明（2026-11-07，运行接线未完成）

既有architecture.dataDomains增加purpose=serviceState的类型化视图，明确ownerRef/componentRef、稳定ID、非负整数generation及postgresql-fenced来源。ServiceAssemblyPlan.stateDomains是派生只读视图，不是另一份可编辑事实。旧userData声明不自动转换，不改变已保存ID和代际；未知字段、来源或不一致归属明确拒绝，不回退到内存。该声明不要求选择任何游戏业务能力。

当前只完成模型与共享诊断，SERVICE-STATE-02明确阻断尚未接通的通用状态运行；不是plan-only交付，也不是已经可运行的选项。新增声明可保存不代表可以生成，后续必须接通同一组合根、业务变更SPI、参数、独立运行与桌面验收。domain150/application533及infra/app分析通过，证据owned-service/result.md；前一完整1479门禁不代表本次后续源码全量通过。

### M04-C06-C 通用状态变更与原响应（2026-11-07，框架SPI有限通过）

新增OwnedStateService及显式OwnedStatePayloadCodec。输入、状态和响应是不可变UTF-8文本，独立预算为1..1048576字节；标识和资源也有结构边界。业务Mutation仅做线程安全纯计算，不能把外部副作用纳入状态事务；并发可能多次计算，但同意图只提交一次并返回同一个原响应。组合根负责身份认证/授权、在途与资源生命周期；新接口本身不取得资源。

新codec版本1将意图SHA-256、业务状态及原响应编码在同一持久payload，不改PG表结构。旧String codec与原始OwnerRpc协议保持；不能让旧资源/代际直接使用新codec，迁移需明确转换或使用新代际，不能解码失败后清空。新增DEADLINE_EXCEEDED与CORRUPT_STATE稳定错误码；匹配枚举的调用方应覆盖新码。超时包括提交已经成功但期限耗尽，绝不等同未执行。lookup缺失继续只代表未观察到，provider故障不转为空。

证据owned-service：原prototype -am quality、两guard、新仓库外原quality/公开SPI编译、真实PG两个JVM及326来源/340文件再生成保护通过。外测01失败是QA把暂停点落在接收fence事务且等待第二次计算，保留失败；02将暂停点限定在首次业务计算后的状态commit，并将并发计算竞争独立验证，未增加时限或降低唯一提交断言。PG已停止/未暂停，旧数据/凭据保留；这不是同一自定义Service生成根和完整桌面通过，SERVICE-STATE-02仍保留。
## 2026-11-07 通用状态组合根接线（仍未开放正式生成）

本段属于plan027/C06-C实施中状态，不能替代完整工具、桌面或最终候选验收。`SERVICE-STATE-02`继续阻断尚未闭环的设计；内部渲染工程已验证实际TCP/PostgreSQL及业务替换，不是正式CLI准入。

- `OwnerLeaseSession<T>`替代硬编码String恢复类型。既有String调用方声明`OwnerLeaseSession<String>`并使用构造器diamond；新`currentLease()`只返回不可变快照，不能替代权威接收/提交fence。未启动/失租/关闭拒绝调用，不自动重新取得租约。
- `PeriodicAsyncTask.quiesce()`先停止tick并返回实际IO屏障；取消观察者不取消工作。组合根从同一停止起点排空，仍须关闭租约和借用执行域。期限耗尽明确报告未排空，不对每个任务重新等待完整期限。
- `PostgresqlPool.validateBounded`供资源取得前纯预检，与`createBounded`共用规则，不创建池/线程/连接。驱动秒级阶段期限向下取整，保留URL更短有效期限；不宣称多次SQL总期限。
- 通用状态数据域贡献独立于聊天/数据等业务样本。共享`runtime.state.*`包括租约、数据库阶段、连接/实际操作及UTF-8输入/状态/响应预算，项目默认→具体服务覆盖。只有明确state owner输出这些参数；不因此选Kafka、房间或额外业务能力。
- 生成根预检所选服务的`<服务ID>.state.credentialsFile`，指向工程外受保护Java properties文件，严格四键`jdbcUrl/username/password/tablePrefix`。表前缀1..40合法SQL标识，须选择本项目自有表族；没有默认口令、系统属性或环境回退。未选服务不读材料。首次启动初始化所选表族，需要明确数据库权限；原数据不转换或删除。
- 组合根每服务一个有界PG池，每域一个租约/维护任务。业务借用`resources.state(domainId)`，不自行创建连接、线程或租约。可用`business(allowedActions, Mutation)`适配最小五字段协议：operation(commit/receipt)、action、requestId、expectedVersion十进制字符串、input。纯Mutation计算状态及原响应，细粒度业务权限由业务校验；并发可能重复计算，CAS保证唯一提交，不承诺任意外部副作用恰好一次。
- COMMITTED/REPLAYED/UNOBSERVED区分提交、原收据和未观察到；未知结果按原主体/操作/请求ID/版本/原输入查询，不自动重试。状态codec仍为显式OwnedStatePayloadCodec v1，不能把旧String数据域直接更换codec。历史收据没有本批新增自动清理，持久空间治理仍需后续模块审查，不能宣称无限期容量。
- 来源重审现在复用同一注册器识别既有Kafka调用及新状态绑定；未知、改过或重复的绑定继续拒绝，普通生成不静默刷新来源摘要。

证据：`.tmp-evidence/20261105-goal027/M04/service-links/state-assembly/`。真实探针是单个QA JVM中的真实TCP客户端/服务端及外部PG；尚不是桌面或跨进程owner路由验收。独立工程原quality测试模板、UI编辑、正式准入/报告、再生成和Kafka owner路由仍须完成。

2026-11-07 08:30：同一职责页已可编辑持久服务状态，使用共享ServiceStateEditing维护双向归属。新增extensions.serviceStateNextId为单调ID分配游标；旧蓝图缺省从1寻找未被引用的ID，删除域后不回收原ID，改名不改变ID。改owner/代际只改变设计，不自动迁移或清理数据库；旧来源确认保留，变更后须重新审查。未知声明拒绝覆盖并给出诊断。

ServiceSpec新增不可变stateDomains；原4/8参数构造显式表示不选择持久状态，同名服务不会隐式取得全局状态。完整生成根必须注入精确域集合，缺失不得回退内存。生成测试需显式-Dservice.test.settingsFile指向受保护测试配置；只读原材料，在同一受保护目录临时派生独立gtest表族材料并逐项清理，数据库测试表族保留。不要指向生产库；材料写入权限和创建独立表族权限是明确前置。内部独立原quality11通过，未开放正式准入，桌面及正式生成验收仍待完成。

## C06-C 持久状态与收据预算（2026-11-07，实施与验收中）

PostgresqlOwnershipDatabase原构造改为有界默认：同一表族10000条状态、100000条提交收据、268435456字节逻辑载荷；新增PostgresqlStateStorageLimits显式构造及storageUsage真实只读快照。逻辑载荷计状态payload与收据request_payload/result_payload全部副本，不含索引/WAL/备份，不是物理磁盘限制。原codec/状态版本/收据格式不变，没有0/负数/无限模式。

首次升级须停止旧写入进程并备份数据库，应用账户需具备建立预算表、函数、触发器的权限。安装在精确表锁事务内首次计数已有数据；超预算明确失败，保留数据，按容量计划提高配置后再启动。已有表族不同进程须使用同一预算；有有效owner时拒绝修改，上限降低不得小于已有使用量。预算由数据库事务触发器维护，提交/迁移写入与计数一起回滚；正常重启不重新扫描历史收据。受保护的只读existingSchema查询不执行DDL，也不要求活跃owner。

runtime.state.storageRecords/receiptRecords/storageBytes从项目默认、服务覆盖到生成运行配置直接传给provider。分别默认10000/100000/268435456；工具范围为1..1000000、1..10000000、1..1073741824。按同一数据库表族实际共享，误用相同表族却配置不同值会失败，不采用不透明最后写入优先级。满额新事务返回ZERO-OWNERSHIP-STORAGE-CAPACITY，原收据查询和回放仍可用；不自动删除、不改请求ID重试、不将未知结果改称未执行。降低范围未改变身份、fencing、CAS或载荷安全校验。

SQL表族前缀最大43个ASCII字符，给现有最长后缀保留空间；旧44..63字符在取得连接前拒绝，防止PostgreSQL将表名截断造成重名。生成服务既有40字符上限保持。需要人工核对旧长前缀实际表名和迁移，不能静默截断或自动重命名。

调用方为PG数据库绑定、既有ownership适配器和ServiceStateRuntime；业务Mutation无新增参数或胶水。原quality已通过；真PG专用IT四项通过，覆盖满额回滚、原回放/查询、重启计数、无活owner调整、不同资源争最后额度及旧数据计数。生成工程原quality正在执行；性能、最终桌面和完整回归尚未完成，证据M04/service-links/storage-budget，不以此宣称生产就绪。
2026-11-07 10:28验收更新：上述持久预算已完成有限CLI/Windows→独立真实TCP/PG→纯Mutation扩展→再生闭环。根原quality/全部相关16真PG、独立原quality13、工具完整1499/分析/锁定恢复、两守卫均通过。初始预算热行回退经commit内延迟检查和状态/收据CTE减少往返改善，保留fencing/CAS/收据格式与原子额度，无新增业务迁移。原ABBA门槛通过（1/4并发吞吐比1.070/1.081，p95比0.943/0.919）；CPU/启动开销及失败样本如实列于storage-budget/result.md，不代表生产容量或全部Goal完成。新独立03及原生预算样本有453来源三方SHA/486文件再生保护，旧01/02仍对应中间源码。

## 2026-11-07 通用服务就绪发布与状态路由声明（部分实施）

`OwnerLeaseSession<T>.prepare(claim)` 只取得租约和恢复状态，`publish()` 在接收入口就绪后发布路由。准备期可以续约，但 `currentLease()` 拒绝写入且续约不发布路由。原 `start(claim)` 继续依次调用这两个阶段，已有直接调用方语义保留；没有第二套生命周期实现。发布前重新核验租约，发布失败（包括远端可能已执行）精确尝试撤销与释放并停止准入，不自动恢复。

生成 `ServiceApplication` 迁移为先准备状态、创建业务与执行域/接收注册、最后发布状态路由。业务工厂只组装业务；过去在工厂内尝试写入状态的代码，现在得到 `ZERO-OWNERSHIP-STALE-FENCE`，应将实际操作放到启动成功后的受认证请求中。纯 Mutation SPI、数据/收据格式、存储前缀与参数不变，无数据库数据迁移。真实 PG 生成质量测试确认工厂期不可路由/写入、工厂失败回滚和再次启动；既有业务纯扩展与原结果查询仍通过。

服务调用可保存可选 `stateDomainRef`；统一 `refs` 同时包含源、目标和状态域。未给该字段的旧蓝图不变；显式 null、空值、未知格式、引用不一致均拒绝。普通编辑保留原引用，显式解除才移除；删除上游状态域或更改目标不暗换/删引用。目标必须是所选域的唯一负责服务，来源/代际由该域取得。

这个新增声明**尚未接通远程运行**，UI 明示运行接线未完成，共享计划仍阻断生成；不能据下拉框选择宣称 owner 路由或幂等写入成立。新 Windows 实际绑定编辑、精确 Kafka/PG 双进程和收据恢复仍待后续。有限证据在 `.tmp-evidence/20261105-goal027/M04/service-links/owner-routing/`；旧1499工具门禁不冒充本次源码结果，最终状态见该目录报告和 plan027。`productionReady=false`。

2026-11-07 11:08复核：上述准备/发布与显式引用增量已完成完整工具1503项及新Windows有限绑定编辑验收，见owner-routing/result.md、tool-full-terminal-01.json、native-path.md。仍不代表远程owner调用已接通，也不替代最终门禁。

2026-11-07 11:24：StaticOwnerRpcRoutes新增forService/serviceEndpoint，旧create与OwnerRpcRouteResolver公开构造仍限定原owned-state v1；新服务ID/物理进程ID保留，端点摘要长度定界，启动代际32位小写hex。新生成ServiceCallContext仅选状态时携带原fence，重生成受管运行源码后用户自有Mutation无需改变；不允许修改框架包内上下文来伪造fence。ServiceCallRuntime.Link内部增加绑定/语义，外部蓝图稳定ID不变。真实运行有限证据endpoint-fence/result.md；Kafka/只读路由装配尚未接通，不应启用新组合。

2026-11-07 11:39：开发中新增调用方stateQuery两个运行参数与<来源服务>.stateQuery.<目标服务>.credentialsFile（严格四键/仅SELECT材料），作用域项目→来源服务、每目标owner共享池。未选择状态绑定时不生成/读取，无数据格式迁移。内部PG参数/权限/owner独立收据已验，正式远程装配仍阻断；见query-resources/result.md。

2026-11-07 11:49：0.x新增zero-rpc.RpcWorkScope与ZERO-RPC-CLOSED/OVERLOADED，OwnerRpcClient/Receiver原公开构造和ownership机器码不变，内部OwnerRpcWork删除并共用实现。生成远程调用runtime.rpc.maxInflight现在覆盖本地排队到实际transport阶段，RPC请求预算在排队前起算；取消观察不提早归还名额。用户业务SPI无需修改，需按来源重审后整组再生受管代码，不只复制某个类；排空失败仍需保留未知结果查询责任。root原quality通过，真实Kafka验收正在进行，owner绑定仍阻断。
后续验证：actual-work/attempt-02原生成quality和六JVM验收通过；六进程退出，Kafka已停止未暂停。351来源/388文件再生与受管拒绝通过。新有状态远程组合仍未完成。

## C06-C 精确状态调用接线（内部双进程验证，正式准入尚未放开）

0.x生成根现在使用模型物理进程ID及一次启动的32位代际，同一进程内的服务共享启动身份；旧服务ID/local-service租约不会被新实例自动改写，迁移须先正常停止旧实例或等待原租约失效。普通本地入口仍发布local-service地址；明确绑定状态域的Kafka调用发布独占服务/进程/启动代际主题，并在接收绑定和工厂全部完成后才发布就绪路由。

框架新增FencedRpcPayload（zero-ownership-rpc），保存原完整租约与有界opaque业务载荷；外层签名覆盖全部字节。旧OwnerRpcCodec不变。目标校验原资源、进程代际、epoch和存储fence，不用接收时租约刷新请求。调用方的排队、只读PG定位、签名和实际发送共用RpcWorkScope及原总期限，不自动重发。receipt在调用方只读PG核对原主体/操作/输入/版本，即使owner已经停止仍可查原结果；UNOBSERVED不证明未执行。

业务工厂对需要远程调用的每个域使用resources.state(domain).bind(actions, mutation)注册一次纯Mutation；返回值可直接作为ServiceBusiness。多域分别注册，根按固定链路分派，用户不补provider/线程/路由胶水。已有business(actions, mutation)继续用于本地直接适配，不替代远程注册；缺少、重复或启动后注册明确拒绝。Mutation仍只负责业务权限、输入规则与纯计算，不自动具备任何完整游戏业务或反作弊能力。

新KafkaRpcInstanceTopics位于已有Kafka模块，仅为显式状态路由组合创建/持有本次启动独占主题。需要对项目服务/进程摘要前缀的Create/Delete权限；共享业务主题只验证、不删除。停止先排空并关闭adapter，再删除确认由本句柄创建的精确主题。启动部分失败只回滚已确认创建的主题；网络导致创建结果未知时错误明确保留未知责任，需按本启动前缀核对，不能宣称不存在。运行期不保留Admin线程。

受管代码应整组再生并重新审查来源，不能只复制单个类。当前完整链路在仓库外内部组合中已验证真实TCP、Kafka SASL_SSL和PostgreSQL、纯Mutation扩展、原收据、无owner查询、重启新代际和并发CAS；正式CLI/UI准入、生成测试适配和正式用户路径仍待完成，不把内部探针当成交付。证据owner-routing/directed-call。productionReady=false。

## C06-C 正式状态调用与默认脚手架入口（2026-11-07）

有效的显式状态域绑定进入共享准入：只读语义仅允许receipt，幂等写入允许commit/receipt；未知、错域、错进程、循环、未声明语义和任意非幂等远程写入仍拒绝。已保存稳定ID不变；修改部署后显式调整传输、删除空进程并重审来源。同进程绑定使用目标原租约后入队，不生成Kafka或只读查询池；远程查询使用单独SELECT-only材料，不能把调用方writer账号冒充只读身份。生成报告列明域、负责服务/进程、真实实例主题前缀与查询资源。

生成默认入口增加DefaultServiceCalls最小参考工厂：注册replace纯记录替换，通过operation=call、link=<已有链路ID>、request=<五字段状态请求>演示所选调用。参考规则允许已认证主体共享记录，不能视为生产数据权限或完整业务。自定义工厂使用resources.state(domain).bind(actions, mutation)明确替换；缺少注册仍拒绝，不偷偷注入默认规则。未选择状态调用不产生该参考文件。无需业务补路由、provider或生命周期胶水。

这属于0.x受管输出行为调整，需整组重审和再生；用户扩展文件保持独立。新增测试沿用原质量阈值，外部材料缺失失败而非skip。内部两种部署原quality及正式跨进程01原quality已通过；默认入口末次改动、正式同进程/独立业务再生和桌面仍在验收中。最终证据以owner-routing/formal-call/result.md和主plan为准，productionReady=false。

2026-11-07 13:19 后续验证：上述正式状态调用现已完成远程/本地原quality、默认main与用户纯Mutation真实TCP/Kafka/PG、Windows导入/审查/生成与桌面输出同等验收、477来源及522文件再生保护。完整工具1507通过，运行期间/之后末次显示修改以额外定向检查和build03原生验证单列，不声称最终全Goal通过。界面状态协议改为名称勾选，commit/receipt稳定ID及序列化保持；清除绑定保留操作，未知值在详情修正。集中证据formal-call/result.md，productionReady=false。

## M19 自定义服务追踪接线：中立异步owner（实施中）

2026-11-07：新增zero-log.TraceOperationOwner，提取QueryTracing既有活跃span/真实导出责任、采样与关闭实现，后者仍保留原构造、Snapshot及业务结果契约，不增加模块依赖。新API围绕明确实际stage记录，调用方只能读取span上下文/附加有界安全属性，由owner关闭；完成分类回调异常计入观测失败并归还实际已结束名额，不改写原业务stage。关闭仍为活跃与导出两个阶段预算，并非单一进程硬退出期限。源码与原quality验证进度见M19/service-tracing；Service生成器尚未接入时仍只能称关联日志，不能因新增类宣布追踪完成。

## M26 画板与通用调用增量（2026-11-07）

画板布局保存在可选 `editorView.architectureCanvas` 版本 1，旧蓝图自动排布。布局变动不改变受管 Java 或运行配置。架构内容仍按稳定角色、进程、数据域与连线 ID 保存。旧连线缺省单次，显式 `retryReadOnly` 仅适用于无状态 Kafka 只读。预算由同一来源服务的 `runtime.rpc.retry.*` 约束。签名父子传播按已选服务的 `runtime.rpc.trace.enabled` 激活，默认关闭；未选中的生成物保持原配置范围。

通用 Kafka 服务重新生成前，向该服务自己的实例回复主题前缀增加 Delete ACL。固定请求主题仍由部署方提供，只验证。正常关闭删除已确认由本实例创建的回复主题，已有旧主题由部署方独立处理。整组重审来源并再生，用户业务文件由输出所有权保护。M26 原生画板与房间移除、M15 两份独立双 JVM、M17 前后主题清单与三 JVM 持久状态对照均已有限通过，证据由 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 索引。productionReady=false。

### 服务内本地缓存

服务角色可选 `attributes.localCache: true`。旧蓝图缺省关闭。启用后生成 `ServiceResources.localCache()`，用户业务按 `CacheService<String, String>` 使用读、写、失效；操作在本进程完成。参数 `runtime.cache.local.maxEntries`、`ttlMillis`、`maxValueBytes` 只进入选中服务的启动配置，项目值和服务覆盖沿用已有规则。缓存按实例独立，键为至多 128 字节 UTF-8，退出后丢失。权限与缓存键作用域由用户业务定义。

取消选择会移除无其他用途的缓存受管源码和启动键，设计参数继续保留供以后启用，用户文件保留。如果用户入口直接调用缓存 API，应随取消选择迁移其实现。两份独立生成的原 quality、真实双监听、作用域/预算/关闭与再生证据见 [plan027](../../plans/plan027-需求驱动架构与运行闭环.md) 的 `M26/local-cache`。范围为本地缓存，异步加载与 Redis 尚未接入这一装配。productionReady=false。

### 通用服务发现与网络响应排空

服务角色可选 `attributes.nacosDiscovery: true`。旧蓝图缺省关闭。选中时部署覆盖提供 `<服务ID>.discovery.credentialsFile`，指向工程外受保护四键材料 `serverAddr`、`namespace`、`username`、`passwordFile`。发布使用具体 IP、实际端口、工程分组和本次启动代际。需授予本应用对选定命名空间的发布、查询、撤销权限。旧状态 owner 的材料格式和目录责任继续使用原入口。用户可借用 `ServiceResources.discovery()` 查询本工程入口。

TCP/WebSocket 原 `stopAccepting()` 保留已连接客户端的帧接入行为。生成根改用新增 `drainRequests()`，在原 `drainMillis` 内等待已接纳帧的响应写入、实际业务和推送，再关连接。关闭期间新应用帧不再接纳。受管运行源码应随来源整组再生，用户业务文件不需要修改。CLI/Windows 独立原 quality、真实 Nacos/TCP、再生及 provider 停止对照见 `M26/service-discovery/result.md`。真实 WebSocket 写入排空已通过根网络回归，WebSocket 的 Nacos 实地注册仍待验。productionReady=false。

### 可编辑部署材料键

通用服务可在 `attributes.materialAliases` 按用途配置非秘密别名，外部配置键为 `material.<别名>`。留空继续使用现有服务键。选中别名后，将受保护覆盖文件内对应的属性键改为报告列出的实际键，再整组重审来源、再生和构建。外部材料的内容、路径保管、身份作用域和程序化稳定键保持原契约。别名已停用的用途继续保留设计值，只在重新选择后出现在生成配置。

同一活动别名必须唯一，旧键与新键同时提交也会在资源取得前拒绝。CLI 和实际 Windows 对 TCP 身份及 Kafka 两端材料已验默认与用户双 JVM、错误输入和再生。证据 `M26/material-references/`。productionReady=false。

### 通用调用链的本机 Collector

在画板的服务器模块启用本机 OTLP 出口，并为同一 Kafka 参与服务开启调用链诊断。该选择保存为角色 `attributes.otlpTrace=true`，使用仓库来源整组重审、再生并构建。旧蓝图缺省使用原内存诊断设置。业务扩展继续通过 `ServiceBusiness` 注入，诊断通过 `ServiceApplication.traceSnapshot` 读取。

所选服务的 `runtime.rpc.trace.otlp.port` 缺省 `4318`，`exportTimeoutMillis` 缺省 `1500`。端点为 `127.0.0.1` 的 `/v1/traces`。`runtime.rpc.trace.otlp.enabled=false` 可在已装配工程中切回纯内存观察。Collector 应在服务所在主机接收 OTLP/HTTP JSON。启动参数及失败、关闭边界见[观测指南](../logging-observability.zh-CN.md)。

根模块原 quality、CLI 与 Windows 独立工程各两轮原 quality 19 项、真实 Kafka 双 JVM 和官方 Collector、禁用及断开对照、428 来源与 466 文件再生保护均已验。证据 `M19/otlp-http/`。适用范围为本机出口，正式性能与完整发布验收继续按 plan027 核对。productionReady=false。

### 缓存实际回源名额

`InMemoryCacheService.getOrLoad` 与 `CacheLoadCoordinator` 将等待期限和实际阶段分别结算。等待超时或取消后，其他键可能继续收到 `BACKPRESSURE_REJECTED`，直到原 loader 实际完成。`pendingCount()` 表示等待组数量。loader 应返回能证明实际结束的 stage，并负责自己的 I/O 期限。同步抛出按实际失败结算，无法观察的阶段继续占用许可。分层缓存的已接纳物理写入继续按自己的写入预算和代际排队。

按需缓存工程从新来源整组再生并构建。仓库外 Java 探针覆盖容量 1、超时、取消、迟到与实际完成，根缓存 63 项及 Redis adapter 原 quality 通过，实际 TCP 默认与用户扩展和 274 来源再生通过。证据 `M26/local-cache/actual-load-budget/`。productionReady=false。

### 商业快速开局的运行草稿

商业 `quickStart` 2.0.0 规划可在画板明确选择一个角色，另存完整原规划并新建运行草稿。新项目保留原始需求文字、项目说明和所选角色 ID 及名称。新运行边界是无房间单进程，默认回环 TCP 自动分配端口。其他需求、角色、策略、绑定、配置和视图仍在原规划导出中。两份蓝图分别打开与再生成，生成后的身份材料按新草稿的稳定服务 ID 提供。旧规划导入时继续按原规划解释。

实际 Windows、仓库外默认和用户入口、缓存借用、受管拒绝与原规划恢复见 `M26/commercial-runtime-draft/`。productionReady=false。

### 已生成双玩家房间的来源重审

生成的房间蓝图位于 `plans/blueprint.json`。双玩家房间可用既有来源重审入口刷新源码摘要。移除房间并切换到通过准入的服务设计时，同一入口显示旧房间绑定移除、新服务绑定及实际源码闭包。应用差异保留项目、需求和画板位置，普通生成继续要求源码与绑定一致。稳定诊断 `GENERATION-REPOSITORY-SOURCE-CHANGED` 和 `GENERATION-REPOSITORY-BINDINGS-CHANGED` 分别定位 `/artifacts` 和 `/bindings`。无需更改蓝图版本、运行协议或业务接口。证据见 `M25/review-candidate-01/`，productionReady=false。

### 已生成的 OTLP 服务来源重审（2026-11-08）

已生成通用服务中选用的 `contract.serviceTraceOtlp.<role>` 由正常绑定规则识别，可通过画板或 CLI 显式刷新来源。审查仍要求角色、模块、模板与生成文件等既有绑定逐项匹配，并显示实际源码变动。普通生成继续要求蓝图与实际来源一致。保存新蓝图后按原路径再生成，用户文件与受管所有权规则继续生效。原拒绝、定向回归及实际迁移见 `M19/otlp-performance-01/`。

### Kafka 调用方的出站准入错误（2026-11-08）

所选通用 Kafka 链路的调用方名额满时，`ServiceCallContext.call` 的失败阶段包含 `ZeroException`。`errorCode()` 现在为 `ServiceCallContext.AdmissionFailure.OUTBOUND_CAPACITY_EXCEEDED`，对外码 `SERVICE_CALL_OUTBOUND_CAPACITY_EXCEEDED`。旧扩展若在这个调用边界捕获 `RpcErrorCode.OVERLOADED`，重新生成和构建时改用新枚举实例判断。它确认的是该次出站连线未进入运输。业务按自己已经执行的动作选择是否显式回传。未经业务处理的异常仍由网络入口按原规则返回整次请求结果未知，并保留查询原操作的责任。

更新脚手架后使用原蓝图整组再生，保留用户文件，核对来源并运行原质量门禁。两份独立工程在真实 Kafka 暂停时验证原期限、有界尝试、无运输的拒绝、本地业务和原进程恢复。修订版默认和扩展各 19 项，424 来源和 462 文件再生通过。证据 `M18/broker-admission-02/result.md`。productionReady=false。

### 发现轮询的 Kafka 只读连线（2026-11-08）

从画板或表单在无权威状态的 Kafka 只读连线打开“按发现轮询可用实例”。蓝图保存可选布尔字段 `discoverTarget`，旧蓝图缺省使用原固定消费组。两端启用 Nacos，目标启用真实 TCP 并独占一个部署进程。同一部署 ID 可运行多个独立 JVM，分别使用自动分配或独立覆盖的端口。一个目标使用同一种 Kafka 入站策略。权威状态和原结果查询沿用原状态域合同。

配置两端的 Nacos 与 Kafka 材料。按 `reports/service-assembly.json` 中的实例请求前缀授予调用方 Write/Describe，目标取得相同前缀内的创建、读和删除权限，以及独立消费者组权限。回复前缀沿用原协议。每次启动创建自己的请求和回复主题，目标取得实际 Kafka 分区后才发布带启动代际的 TCP 记录。消费者当前查同工程健康目录，按角色、部署和启动代际推导地址。只读重试保持本次已选实例，关闭先撤销发布并按原期限等待已接纳业务与实际回复提交。

新生成需整组审查来源及再生，受管冲突仍拒绝。原扩展继续通过 `ServiceBusiness` 和 `ServiceCallContext.call` 接入。独立 CLI 的原 quality 26 项、真实 Kafka/Nacos、拒绝分区时不发布、轮询、目录暂停恢复、期限内摘除回包和换代已验。原期限不足的验收对照保留。原生 Windows 同一蓝图已完成选择、显式重审与生成，仓库外复验单独记录。证据 `M17/discovered-read-01/`，productionReady=false。

### 通用服务的 OTLP/HTTP 批次（2026-11-09，实施验证中）

更新工具和框架来源后，按原蓝图显式重审来源并再生，保留用户扩展。已选 OTLP 的角色由原 `trace.maxInflight` 同时限定等待及发送中的 span。一个请求最多 32 个 span，共用资源和 scope。排队时间纳入首条 span 的原导出期限，收到实际回执才完成各条导出。Collector 部分拒收时整批记录失败。直接用四参数构造框架传输的调用方沿用逐条发送。

旧候选的正式出口单调用方分配比为 1.526244，四调用方分配比为 1.802628、吞吐比为 0.749988。批量候选已通过根 quality、Dart 和新独立输出的回环批次、用户测试扩展与再生保护。真实 Kafka/官方 Collector 的批量对照及正式性能仍开放。证据 `M19/otlp-batching-01/`。productionReady=false。

### OTLP 时间戳编码（2026-11-09）

直接依赖框架的调用方按原 Maven 入口重新构建。请求继续使用原 JSON 字段和无符号 64 位纳秒十进制字符串。超出时间范围沿用原异常。已生成工程更新来源时，使用工具显式重审并应用新摘要，再对同一目录生成。业务与测试扩展继续保留在用户文件中。

已在隔离副本核对 429 项来源、4 份实际变更、468 份精确再生和受管拒绝。再生前后各 5 项通过，含用户回环批次。本地编码对照在三种批次平均少分配 1568 B/span。正式外部与出口性能使用原矩阵验收。

### Windows 打包的源码路径（2026-11-09）

现有打包入口提供 `-StagingDirectory` 和 `-Offline`。从含中文的源码目录打包时，传入已有父目录下的本地 ASCII 新路径。脚本复制构建输入，在暂存目录按锁文件恢复依赖并构建。工作台 ZIP 与 SHA-256 可写入含中文的输出目录。已有产物按原保护规则处理。

已有依赖状态的原目录继续使用 `-SkipPubGet`。构建阶段使用 `--no-pub`，由明确的恢复步骤负责依赖。独立暂存目录需恢复锁定依赖，可用 `-Offline` 读取本机缓存。 [Windows 打包说明](../../tools/prototype-builder/README.md)

### 监听与发现的 IP 字面值（2026-11-09）

用同一蓝图重新生成并构建。外部配置的 IPv4 各段使用无前导零的十进制，IPv6 可使用标准点分尾部。监听校验和发现发布使用相同解析。TLS 监听仍支持通配地址，已选发现的入口需配置具体数字 IP。传输保护和材料键按原蓝图使用，用户文件照常保留。

实际验证覆盖 34 项解析对照、生成配置和覆盖拒绝、IPv6 回环监听及端口归还、446 项来源和 489 项精确再生。跨主机运行与外部目录负载另有验收。

### 生成工程的覆盖率数据（2026-11-09）

用同一蓝图和已确认的来源再生成含共享 `quality` profile 的工程。该迁移更新受管 POM 及其归属摘要。手改受管 POM 时，按原冲突规则审查和处理。用户业务文件仍由用户负责并在再生成时保留。

`mvn -Pquality clean verify` 在项目的 `target` 中准备 JaCoCo 代理。测试 JVM 使用相对代理和数据路径。quality profile 的预处理仅清理上次的 `target/jacoco.exec`，随后核对本次执行数据和原 LINE 60%、BRANCH 50% 门槛。用 `-Pquality -DskipTests verify` 会因缺少本次数据失败。只需编译和测试时可直接使用 `mvn test`。离线构建需要对应 Maven 插件和代理已在本机缓存中。

中文路径的独立最小和双服务工程实际通过 4 项及 10 项测试和覆盖率检查。实测保留 `-DargLine`、用户扩展和归属，旧覆盖文件及跳过测试的组合按预期失败。
