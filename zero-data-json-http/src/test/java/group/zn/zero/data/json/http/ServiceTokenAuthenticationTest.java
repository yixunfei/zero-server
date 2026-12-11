package group.zn.zero.data.json.http;

import group.zn.zero.security.AuthenticationProvider.AuthenticationRequest;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 启动配置、摘要匹配与撤销快照验证。 @author zn */
class ServiceTokenAuthenticationTest {
    /** 外部配置目录。 */
    @TempDir Path directory;

    @Test void acceptsOnlyMatchingTokenAndExactGrant() throws Exception {
        var auth = HttpTestSupport.auth(directory, "\"read\"");
        var result = auth.authenticate(request(HttpTestSupport.TOKEN)).toCompletableFuture().get();
        assertTrue(result.accepted());
        assertTrue(result.context().allows("data.players:read"));
        assertFalse(result.context().allows("data.players:delete"));
        assertFalse(auth.authenticate(request("z".repeat(64))).toCompletableFuture().get().accepted());
        assertFalse(result.context().toString().contains("test-service"));
    }

    @Test void rejectsMalformedExpiredDuplicateOrWildcardConfiguration() throws Exception {
        var file = directory.resolve("auth.json");
        for (String invalid : new String[]{"{}", HttpTestSupport.config("\"*\"", Instant.now().plusSeconds(60)),
                HttpTestSupport.config("\"read\"", Instant.now().minusSeconds(10)),
                HttpTestSupport.config("\"read\",\"read\"", Instant.now().plusSeconds(60)),
                HttpTestSupport.config("\"read\"", Instant.now().plusSeconds(60)).replace("\"subject\":", "\"extra\":true,\"subject\":")}) {
            Files.writeString(file, invalid);
            assertEquals("invalid authentication configuration",
                    assertThrows(IllegalArgumentException.class, () -> ServiceTokenAuthentication.load(file)).getMessage());
        }
    }

    @Test void replacementRequiresReloadAndOldSnapshotRemainsImmutable() throws Exception {
        var previous = HttpTestSupport.auth(directory, "\"read\"");
        var next = HttpTestSupport.auth(directory, "\"update\"");
        assertTrue(previous.authenticate(request(HttpTestSupport.TOKEN)).toCompletableFuture().get().context().allows("data.players:read"));
        assertFalse(next.authenticate(request(HttpTestSupport.TOKEN)).toCompletableFuture().get().context().allows("data.players:read"));
    }

    private static AuthenticationRequest request(final String token) {
        return new AuthenticationRequest(token, "http", "unavailable", "trace-test", Instant.now());
    }
}
