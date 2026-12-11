package __PACKAGE__;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;
import __PACKAGE__.generated.dto.GameLoginProtocolDTO;
import __PACKAGE__.generated.protocol.ProtocolIds;
import __PACKAGE__.protobuf.GameMessages;
import org.junit.jupiter.api.Test;

/** 官方 protobuf DTO 与业务 DTO 的边界测试；TCP 测试另验证完整登录回包。 @author zn */
class LocalGameProtobufTest {
    @Test void mapsOfficialClientMessageAndPreservesUnicode() throws Exception {
        var official = GameMessages.Login.newBuilder().setAccountId("玩家").setToken("test").setTraceId("trace").build();
        var dto = LocalGameProtobufAdapter.decode(ProtocolIds.GAME_LOGIN_PROTOCOL, official.toByteArray(), GameLoginProtocolDTO.class);
        assertEquals("玩家", dto.accountId);
        assertEquals(official, GameMessages.Login.parseFrom(LocalGameProtobufAdapter.encode(ProtocolIds.GAME_LOGIN_PROTOCOL, dto)));
        assertThrows(IllegalArgumentException.class, () -> LocalGameProtobufAdapter.decode(
                ProtocolIds.GAME_LOGIN_PROTOCOL, new byte[] {10, 100}, GameLoginProtocolDTO.class));
        assertThrows(IllegalArgumentException.class, () -> LocalGameProtobufAdapter.inbound(
                new group.zn.zero.protocol.ProtocolFrame(ProtocolIds.GAME_LOGIN_PROTOCOL, 2, 0, null, official.toByteArray())));
    }
}
