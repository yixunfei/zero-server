package group.zn.zero.codegen;

import group.zn.zero.codegen.error.CodegenErrorCode;
import group.zn.zero.core.error.ZeroException;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Objects;
import java.util.Set;
import java.util.concurrent.TimeUnit;

/**
 * protoc 标准 Java 生成执行器。
 *
 * <p>执行器只负责工具边界、输入校验和产物目录，不把 protoc runtime 引入
 * zero-core 或 zero-protocol。生成的 Java DTO/服务接口由 protoc 官方插件负责，
 * 运行时可通过 {@code ProtobufProtocolCodec.reflective(...)} 绑定。</p>
 *
 * @author zn
 */
public final class ProtobufCodegenRunner {

    /** 执行 protoc。 */
    public Result run(final ProtobufCodegenOptions options) {
        Objects.requireNonNull(options, "options");
        List<Path> protoFiles = validateInputs(options);
        try {
            Files.createDirectories(options.outputDir());
            if (options.descriptorSetPath() != null && options.descriptorSetPath().getParent() != null) {
                Files.createDirectories(options.descriptorSetPath().toAbsolutePath().normalize().getParent());
            }
            List<String> command = command(options, protoFiles);
            Process process = new ProcessBuilder(command).redirectErrorStream(true).start();
            boolean finished = process.waitFor(options.timeout().toMillis(), TimeUnit.MILLISECONDS);
            if (!finished) {
                process.destroyForcibly();
                throw ZeroException.of(CodegenErrorCode.PROTOBUF_TOOL_FAILED,
                        "protoc timed out after " + options.timeout(), null);
            }
            String output;
            try (var stream = process.getInputStream()) {
                output = new String(stream.readAllBytes(), StandardCharsets.UTF_8);
            }
            if (process.exitValue() != 0) {
                throw ZeroException.of(CodegenErrorCode.PROTOBUF_TOOL_FAILED,
                        "protoc failed with exit code " + process.exitValue() + ": " + output.trim(), null);
            }
            return new Result(List.copyOf(command), output, options.outputDir(), options.descriptorSetPath());
        } catch (IOException ex) {
            throw ZeroException.of(CodegenErrorCode.PROTOBUF_TOOL_FAILED,
                    "cannot start protoc; configure protocExecutable or PATH", ex);
        } catch (InterruptedException ex) {
            Thread.currentThread().interrupt();
            throw ZeroException.of(CodegenErrorCode.PROTOBUF_TOOL_FAILED, "protoc execution interrupted", ex);
        }
    }

    private List<Path> validateInputs(final ProtobufCodegenOptions options) {
        List<Path> files = new ArrayList<>();
        for (Path input : options.protoFiles()) {
            Path file = Objects.requireNonNull(input, "protoFile").toAbsolutePath().normalize();
            if (!Files.isRegularFile(file) || !file.getFileName().toString().endsWith(".proto")) {
                throw ZeroException.of(CodegenErrorCode.PROTOBUF_INPUT_INVALID,
                        "proto input must be an existing .proto file: " + file, null);
            }
            files.add(file);
        }
        for (Path include : options.includeDirs()) {
            Path directory = Objects.requireNonNull(include, "includeDir").toAbsolutePath().normalize();
            if (!Files.isDirectory(directory)) {
                throw ZeroException.of(CodegenErrorCode.PROTOBUF_INPUT_INVALID,
                        "proto include directory does not exist: " + directory, null);
            }
        }
        return files;
    }

    private List<String> command(final ProtobufCodegenOptions options, final List<Path> files) {
        List<String> command = new ArrayList<>();
        String executable = options.protocExecutable() == null ? "protoc" : options.protocExecutable().toString();
        String executableName = executable.toLowerCase(Locale.ROOT);
        if (executableName.endsWith(".cmd") || executableName.endsWith(".bat")) {
            command.add(System.getenv().getOrDefault("ComSpec", "cmd.exe"));
            command.add("/c");
        }
        command.add(executable);
        command.add("--java_out=" + options.outputDir().toAbsolutePath().normalize());
        if (options.descriptorSetPath() != null) {
            command.add("--descriptor_set_out=" + options.descriptorSetPath().toAbsolutePath().normalize());
            command.add("--include_imports");
        }
        for (Path include : includeDirectories(options, files)) {
            command.add("--proto_path=" + include.toAbsolutePath().normalize());
        }
        for (Path file : files) {
            command.add(file.toString());
        }
        return command;
    }

    private Set<Path> includeDirectories(final ProtobufCodegenOptions options, final List<Path> files) {
        Set<Path> includes = new LinkedHashSet<>();
        for (Path include : options.includeDirs()) {
            includes.add(include.toAbsolutePath().normalize());
        }
        for (Path file : files) {
            Path parent = file.getParent();
            if (parent != null) {
                includes.add(parent);
            }
        }
        return includes;
    }

    /** protoc 执行结果；命令列表不可变且按实际执行顺序排列。 */
    public record Result(List<String> command, String output, Path outputDir, Path descriptorSetPath) {
        /** 校验结果快照。 */
        public Result {
            command = List.copyOf(command);
            Objects.requireNonNull(output, "output");
            Objects.requireNonNull(outputDir, "outputDir");
        }
    }
}
