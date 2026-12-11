package group.zn.zero.ownership.prototype;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import group.zn.zero.core.error.ZeroException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** 严格外部配置与传输策略边界，不连接外部服务。 @author zn */
class OwnerPrototypeSettingsTest {
    /** 每项测试独占材料目录。 */
    @TempDir Path directory;

    /** 正常快照有正预算，Kafka 实例 topic 隔离且 TLS 不能被放松。 */
    @Test void validatesSettingsAndFixedTransportBudgets() throws Exception {
        var f = new OwnerPrototypeFixture(directory);
        var settings = f.load();
        assertEquals("one", settings.resource().resourceId());
        assertEquals(6000, settings.leaseDuration().toMillis());
        var kafka = OwnerPrototypeKafka.settings(settings, "boot");
        assertEquals("zero.owner.unit.reply.caller.boot", kafka.replyTopic());
        assertEquals("zero.owner.unit.group.caller.boot", kafka.consumerGroupId());
        Files.writeString(directory.resolve("kafka.properties"), "security.protocol=PLAINTEXT\n");
        assertThrows(ZeroException.class, () -> OwnerPrototypeKafka.settings(settings, "boot"));
    }

    /** 未知/重复键、错误模式、超预算和非本机依赖均不得静默接受。 */
    @Test void rejectsInvalidConfigurationBeforeSideEffects() throws Exception {
        var f = new OwnerPrototypeFixture(directory);
        for (var invalid : Map.of("unknown", "true", "processes", "node-a,node-a", "discovery", "nacos",
                "bootstrap", "remote:9092", "leaseMillis", "4999", "requestMillis", "30001",
                "databasePasswordFile", "relative.txt", "claim", "auto").entrySet()) {
            String old = f.values.put(invalid.getKey(), invalid.getValue());
            assertThrows(ZeroException.class, f::load);
            if (old == null) f.values.remove(invalid.getKey()); else f.values.put(invalid.getKey(), old);
        }
        f.load();
        Files.writeString(f.path, "role=caller\nrole=provider\n");
        assertThrows(ZeroException.class, () -> OwnerPrototypeSettings.load(f.path, "static"));
    }

    /** 空/过长 HMAC 和损坏 UTF-8 不得成为有效安全材料。 */
    @Test void rejectsInvalidExternalMaterials() throws Exception {
        var f = new OwnerPrototypeFixture(directory);
        var settings = f.load();
        Files.write(directory.resolve("key.bin"), new byte[31]);
        assertThrows(ZeroException.class, () -> new OwnerPrototypeSecurity(settings));
        Files.write(directory.resolve("key.bin"), new byte[33]);
        assertThrows(ZeroException.class, () -> new OwnerPrototypeSecurity(settings));
        Files.write(f.path, new byte[]{(byte) 0xff});
        assertThrows(ZeroException.class, () -> OwnerPrototypeSettings.load(f.path, "static"));
    }
}
