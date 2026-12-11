package group.zn.zero.ownership.prototype;

import group.zn.zero.core.error.ZeroException;
import group.zn.zero.ownership.StateVersion;
import group.zn.zero.ownership.rpc.OwnedStateCommand;
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.Base64;
import java.util.concurrent.TimeUnit;
import java.util.function.Function;

/** 生成工程共享的真实启动入口；业务状态与存储代码不复制到模板。 @author zn */
public final class OwnerPrototypeMain {
    private OwnerPrototypeMain() { }

    /**
     * 执行provider、单次commit或纯收据查询，全部资源在返回前关闭；配置路径由环境提供。
     * @param args provider，commit requestId expectedVersion value，或receipt requestId。
     * @param mode 生成时固定 static/nacos。
     * @param directories nacos 的工厂，静态返回 null；调用方无须清理已返回资源。
     * @return 0 成功、1 失败；超时错误不能证明业务未发生。
     */
    public static int run(final String[] args, final String mode,
            final Function<OwnerPrototypeSettings, OwnerPrototypeDirectory> directories) {
        try {
            if (args.length == 0) throw OwnerPrototypeSettings.invalid();
            var config = OwnerPrototypeSettings.load(Path.of(System.getenv("ZERO_OWNER_CONFIG_FILE")), mode);
            if (args.length == 2 && args[0].equals("receipt")) {
                var receipt = OwnerPrototypeReceipts.lookup(config, args[1]);
                if (receipt.isEmpty()) System.out.println("OWNER_RECEIPT_UNOBSERVED notProofOfNonExecution=true");
                else {
                    var found = receipt.orElseThrow();
                    String encoded = Base64.getEncoder().encodeToString(found.result().value().getBytes(StandardCharsets.UTF_8));
                    System.out.println("OWNER_RECEIPT_CONFIRMED expectedVersion=" + found.expectedVersion().value()
                            + " version=" + found.result().version().value() + " valueBase64=" + encoded);
                }
                return 0;
            }
            boolean provider = args.length == 1 && args[0].equals("provider") && config.role().equals("provider");
            boolean caller = args.length == 4 && args[0].equals("commit") && config.role().equals("caller");
            if (!provider && !caller) throw OwnerPrototypeSettings.invalid();
            try (var directory = directories.apply(config); var runtime = new OwnerPrototypeRuntime(config, directory)) {
                if (provider) serve(runtime);
                else {
                    var command = new OwnedStateCommand(config.resource(), args[1], new StateVersion(Long.parseLong(args[2])), args[3]);
                    var result = runtime.commit(command).toCompletableFuture().get(45, TimeUnit.SECONDS);
                    String encoded = Base64.getEncoder().encodeToString(result.payload().getBytes(StandardCharsets.UTF_8));
                    System.out.println("OWNER_COMMITTED version=" + result.newVersion().value()
                            + " replayed=" + result.replayed() + " valueBase64=" + encoded);
                }
            }
            return 0;
        } catch (Exception failure) {
            Throwable cause = failure;
            while (cause.getCause() != null && (cause instanceof java.util.concurrent.ExecutionException
                    || cause instanceof java.util.concurrent.CompletionException)) cause = cause.getCause();
            String code = cause instanceof ZeroException zero ? zero.code()
                    : cause instanceof group.zn.zero.ownership.OwnershipException owned ? owned.errorCode().code()
                    : "ZERO-OWNER-STARTUP-FAILED";
            System.err.println("OWNER_FAILED " + code);
            return 1;
        }
    }

    private static void serve(final OwnerPrototypeRuntime runtime) throws java.io.IOException {
        System.out.println("OWNER_READY process=" + runtime.process().processId() + " incarnation="
                + runtime.process().incarnationId() + " restoredVersion=" + runtime.restoredVersion());
        // 自然关闭使用明确 stop/EOF；强杀由租约失效与事务 fence 保护，不伪称优雅退出。
        var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
        for (String line = input.readLine(); line != null && !line.equals("stop"); line = input.readLine()) {
            System.out.println("OWNER_CONTROL_REJECTED");
        }
    }
}
