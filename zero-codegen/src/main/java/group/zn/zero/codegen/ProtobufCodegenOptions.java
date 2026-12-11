package group.zn.zero.codegen;

import java.nio.file.Path;
import java.time.Duration;
import java.util.List;
import java.util.Objects;

/**
 * protoc 标准生成链参数。
 *
 * @param protoFiles 输入 proto 文件；不可为空。
 * @param outputDir Java 生成输出目录；不可为空。
 * @param protocExecutable protoc 可执行文件；为空时使用 PATH 中的 {@code protoc}。
 * @param includeDirs proto import 搜索目录；可为空。
 * @param descriptorSetPath 可选 descriptor set 输出路径。
 * @param timeout protoc 最大运行时间；必须为正数。
 * @author zn
 */
public record ProtobufCodegenOptions(
        List<Path> protoFiles,
        Path outputDir,
        Path protocExecutable,
        List<Path> includeDirs,
        Path descriptorSetPath,
        Duration timeout) {

    /** 默认 protoc 执行超时。 */
    public static final Duration DEFAULT_TIMEOUT = Duration.ofMinutes(2);

    /** 创建使用 PATH 中 protoc 的默认配置。 */
    public ProtobufCodegenOptions(final List<Path> protoFiles, final Path outputDir) {
        this(protoFiles, outputDir, null, List.of(), null, DEFAULT_TIMEOUT);
    }

    /** 校验不可变参数。 */
    public ProtobufCodegenOptions {
        Objects.requireNonNull(protoFiles, "protoFiles");
        Objects.requireNonNull(outputDir, "outputDir");
        Objects.requireNonNull(includeDirs, "includeDirs");
        Objects.requireNonNull(timeout, "timeout");
        if (protoFiles.isEmpty()) {
            throw new IllegalArgumentException("protoFiles must not be empty");
        }
        if (timeout.isZero() || timeout.isNegative()) {
            throw new IllegalArgumentException("timeout must be positive");
        }
        timeout.toMillis();
        protoFiles = List.copyOf(protoFiles);
        includeDirs = List.copyOf(includeDirs);
    }
}
