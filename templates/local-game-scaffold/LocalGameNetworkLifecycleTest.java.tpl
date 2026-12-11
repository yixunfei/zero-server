package __PACKAGE__;

import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;

import java.util.Map;
import org.junit.jupiter.api.Test;

/** Verifies that the selected network adapter binds and releases its local listener. @author zn */
class LocalGameNetworkLifecycleTest {
    @Test
    void selectedTransportBindsAndCloses() {
        String host = "true".equals("__ALLOW_EXTERNAL_BIND__") ? "0.0.0.0" : "127.0.0.1";
        var server = __SERVER_CLASS__.start(__SERVER_CLASS__.overrides(Map.of(
                "zero.net.host", host, "zero.net.port", "0")));
        try (server) {
            assertTrue(server.running());
            assertTrue(server.bindAddress().contains(":"));
        }
        assertFalse(server.running());
    }
}
