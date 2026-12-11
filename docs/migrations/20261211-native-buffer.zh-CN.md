# Java 21 原生协议缓冲区与 WebSocket 写超时

使用 `ZeroBuffers.nativeMemory` 或直接构造 `NativeMemoryZeroBuffer` 的应用，应将 `net.java.dev.jna:jna:5.19.1` 加为运行依赖。只使用堆缓冲区或 JDK direct 缓冲区的应用沿用原配置。

启动时可用 `ZeroBuffers.nativeMemoryAvailable()` 检查当前平台能否加载 JNA。原生缓冲区由单一调用方持有，使用 try-with-resources 可在作用域结束时立即释放内存。扩容会释放旧分配，`toByteBuffer` 返回的只读副本在关闭后仍可读取。

升级到 Netty 4.2.19.Final 后，若慢读端耗尽出站写时限，服务端会直接关闭该连接。客户端应将这种情况视为传输中断。正常 WebSocket 关闭仍走协议握手。

运行 `BufferLifecycleTest` 可以复验扩容、重叠复制和显式关闭，`NettyOutboundProviderTest` 使用真实 TCP 和 WebSocket 慢读端检验出站写时限。
