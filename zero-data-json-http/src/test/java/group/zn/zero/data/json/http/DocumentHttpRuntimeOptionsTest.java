package group.zn.zero.data.json.http;

import group.zn.zero.core.error.ZeroException;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertFalse;

/** 完整配置先校验、失败不回退及无秘密诊断；不启动任何业务资源。 @author zn */
class DocumentHttpRuntimeOptionsTest {
    /** 非默认参数，验证读取顺序与实际数值。 */
    private static final String VALID = """
            runtime.documentHttp.maxInflight=7
            runtime.documentHttp.maxConnections=11
            runtime.documentHttp.executionTimeoutMillis=123
            runtime.documentHttp.transportTimeoutMillis=456
            runtime.documentHttp.drainMillis=234
            runtime.documentHttp.closeMillis=345
            """;

    @Test void parsesCompleteSnapshotAndNamedDefaults() {
        assertEquals(new DocumentHttpRuntimeOptions(7, 11, 123, 456, 234, 345), DocumentHttpRuntimeOptions.parse(VALID));
        assertEquals(new DocumentHttpRuntimeOptions(64, 256, 3000, 10000, 5000, 5000), DocumentHttpRuntimeOptions.defaults());
        assertEquals(DocumentHttpRuntimeOptions.parse(VALID), DocumentHttpRuntimeOptions.loadResource("/http-runtime-test.properties"));
    }

    @Test void rejectsUnknownDuplicateMissingAndInvalidNumericInputsWithoutLeakingText() {
        for (String text : new String[]{null, "", "x".repeat(16_385), VALID + "password=not-a-real-secret",
                VALID + "runtime.documentHttp.maxInflight=7", VALID.replace("runtime.documentHttp.closeMillis=345\n", ""),
                VALID.replace("=7\n", "=0\n"), VALID.replace("=7\n", "=-1\n"), VALID.replace("=7\n", "=01\n"),
                VALID.replace("=7\n", "=+1\n"), VALID.replace("=7\n", "=1.5\n"), VALID.replace("=7\n", "=1000000000\n"),
                VALID.replace("=7\n", "=65537\n"), VALID.replace("=11\n", "=65537\n"),
                VALID.replace("=123\n", "=300001\n"), VALID.replace("=456\n", "=122\n"),
                VALID.replace("=456\n", "=300001\n"), VALID.replace("=234\n", "=300001\n"),
                VALID.replace("=345\n", "=300001\n"), VALID.replace("=7\n", "=\\uZZZZ\n")}) {
            var failure = assertThrows(ZeroException.class, () -> DocumentHttpRuntimeOptions.parse(text));
            assertEquals(DocumentHttpErrorCode.INVALID_REQUEST, failure.errorCode());
            assertFalse(failure.getMessage().contains("not-a-real-secret"));
            assertNull(failure.getCause());
        }
    }

    @Test void missingAndInvalidResourcesNeverUseDefaults() {
        for (String resource : new String[]{null, "http-runtime-test.properties", "/missing.properties",
                "/http-runtime-invalid.properties", "/http-runtime-invalid-utf8.properties", "/http-runtime-oversize.properties"}) {
            var failure = assertThrows(ZeroException.class, () -> DocumentHttpRuntimeOptions.loadResource(resource));
            assertEquals(DocumentHttpErrorCode.INVALID_REQUEST, failure.errorCode());
            assertNull(failure.getCause());
        }
    }
}
