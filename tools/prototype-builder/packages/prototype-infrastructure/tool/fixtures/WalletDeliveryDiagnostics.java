import org.slf4j.LoggerFactory;

/** 无provider的诊断绑定准入，不把NOP或源码存在当实际日志可用。 @author zn */
public final class WalletDeliveryDiagnostics {
    private WalletDeliveryDiagnostics() { }

    /** 只初始化日志工厂；不读取能力凭据或连接中间件。 */
    public static void main(final String[] args) {
        String factory = LoggerFactory.getILoggerFactory().getClass().getName();
        if (factory.contains("NOP")) {
            System.err.println("DELIVERY_DIAGNOSTICS_UNAVAILABLE");
            System.exit(1);
        }
        System.out.println("DELIVERY_DIAGNOSTICS_READY factory=" + factory);
    }
}
