package group.zn.zero.codegen;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.codegen.error.CodegenErrorCode;
import group.zn.zero.core.error.ZeroException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import java.time.Duration;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** protoc 边界和 protobuf 类型映射测试。 @author zn */
class ProtobufCodegenTest {

    /** 测试临时目录。 */
    @TempDir
    private Path root;

    /** scalar 与消息引用映射稳定，未知类型明确拒绝。 */
    @Test
    void mapperShouldRejectUnknownTypes() {
        ProtobufTypeMapper mapper = new ProtobufTypeMapper();
        assertEquals("int", mapper.map("sint32"));
        assertEquals("byte[]", mapper.map("bytes"));
        assertEquals("demo.LoginRequest", mapper.map(".demo.LoginRequest"));
        ZeroException failure = assertThrows(ZeroException.class, () -> mapper.map("map<string, int32>"));
        assertEquals(CodegenErrorCode.PROTOBUF_TYPE_UNSUPPORTED.code(), failure.errorCode().code());
    }

    /** protoc 命令可通过测试脚本验证，生成链不依赖 protobuf runtime。 */
    @Test
    void runnerShouldValidateInputsAndExposeCommand() throws Exception {
        Path source = Files.writeString(root.resolve("sample.proto"), "syntax = \"proto3\"; message Ping {}\n");
        Path executable;
        if (root.getFileSystem().supportedFileAttributeViews().contains("posix")) {
            executable = Files.writeString(root.resolve("protoc-test"), "#!/bin/sh\nexit 0\n");
            Files.setPosixFilePermissions(executable, PosixFilePermissions.fromString("rwx------"));
        } else {
            executable = Files.writeString(root.resolve("protoc-test.cmd"), "@echo off\r\nexit /b 0\r\n");
        }
        ProtobufCodegenRunner.Result result = new ProtobufCodegenRunner().run(new ProtobufCodegenOptions(
                List.of(source), root.resolve("out"), executable, List.of(root), null, Duration.ofSeconds(5)));
        assertTrue(result.command().contains(executable.toString()));
        assertTrue(Files.isDirectory(root.resolve("out")));
    }
}
