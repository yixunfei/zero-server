package __PACKAGE__;

import __PACKAGE__.protobuf.GameMessages;
import __PACKAGE__.generated.protocol.ProtocolIds;
import group.zn.zero.protocol.ProtocolFrame;
import group.zn.zero.protocol.ProtocolFeature;
import group.zn.zero.protocol.buffer.ZeroReader;
import group.zn.zero.protocol.buffer.ZeroWriter;

import __PACKAGE__.generated.dto.GameLoginProtocolDTO;
import __PACKAGE__.generated.dto.codec.GameLoginProtocolDTOCodec;
import __PACKAGE__.generated.dto.GameEnterSceneProtocolDTO;
import __PACKAGE__.generated.dto.codec.GameEnterSceneProtocolDTOCodec;
import __PACKAGE__.generated.dto.GameMoveProtocolDTO;
import __PACKAGE__.generated.dto.codec.GameMoveProtocolDTOCodec;
import __PACKAGE__.generated.dto.GameLoginResultProtocolDTO;
import __PACKAGE__.generated.dto.codec.GameLoginResultProtocolDTOCodec;
import __PACKAGE__.generated.dto.GameSceneResultProtocolDTO;
import __PACKAGE__.generated.dto.codec.GameSceneResultProtocolDTOCodec;

/** Protobuf v1 与内部业务 DTO 的显式映射；无反射、无 IO、每次调用拥有独立对象。 @author zn */
final class LocalGameProtobufAdapter {
    private LocalGameProtobufAdapter() { }

    /** 编码客户端/服务端 DTO，类型与协议号不匹配时拒绝。 */
    static byte[] encode(final int id, final Object value) {
        return switch (id) {
            case ProtocolIds.GAME_LOGIN_PROTOCOL -> encodeLogin((GameLoginProtocolDTO) value);
            case ProtocolIds.GAME_ENTER_SCENE_PROTOCOL -> encodeEnterScene((GameEnterSceneProtocolDTO) value);
            case ProtocolIds.GAME_MOVE_PROTOCOL -> encodeMove((GameMoveProtocolDTO) value);
            case ProtocolIds.GAME_LOGIN_RESULT_PROTOCOL -> encodeLoginResult((GameLoginResultProtocolDTO) value);
            case ProtocolIds.GAME_SCENE_RESULT_PROTOCOL -> encodeSceneResult((GameSceneResultProtocolDTO) value);
            default -> throw new IllegalArgumentException("unknown protobuf protocol: " + id);
        };
    }

    /** 解码官方 protobuf 消息为内部 DTO；畸形消息失败，不改变业务状态。 */
    static <T> T decode(final int id, final byte[] bytes, final Class<T> type) {
        try {
            Object value = switch (id) {
                case ProtocolIds.GAME_LOGIN_PROTOCOL -> decodeLogin(bytes);
                case ProtocolIds.GAME_ENTER_SCENE_PROTOCOL -> decodeEnterScene(bytes);
                case ProtocolIds.GAME_MOVE_PROTOCOL -> decodeMove(bytes);
                case ProtocolIds.GAME_LOGIN_RESULT_PROTOCOL -> decodeLoginResult(bytes);
                case ProtocolIds.GAME_SCENE_RESULT_PROTOCOL -> decodeSceneResult(bytes);
                default -> throw new IllegalArgumentException("unknown protobuf protocol: " + id);
            };
            return type.cast(value);
        } catch (com.google.protobuf.InvalidProtocolBufferException ex) {
            throw new IllegalArgumentException("invalid protobuf payload", ex);
        }
    }

    /** 保留帧 metadata；只转换已知业务协议，未知 ID 留给 dispatcher 的标准拒绝路径。 */
    static ProtocolFrame inbound(final ProtocolFrame frame) {
        if (frame.protocolVersion() != 1) throw new IllegalArgumentException("unsupported protobuf schema version");
        byte[] payload;
        try (var writer = new ZeroWriter()) {
            switch (frame.protocolId()) {
                case ProtocolIds.GAME_LOGIN_PROTOCOL -> GameLoginProtocolDTOCodec.INSTANCE.write(writer,
                        decode(frame.protocolId(), frame.payload(), GameLoginProtocolDTO.class));
                case ProtocolIds.GAME_ENTER_SCENE_PROTOCOL -> GameEnterSceneProtocolDTOCodec.INSTANCE.write(writer,
                        decode(frame.protocolId(), frame.payload(), GameEnterSceneProtocolDTO.class));
                case ProtocolIds.GAME_MOVE_PROTOCOL -> GameMoveProtocolDTOCodec.INSTANCE.write(writer,
                        decode(frame.protocolId(), frame.payload(), GameMoveProtocolDTO.class));
                default -> { return frame; }
            }
            payload = writer.toByteArray();
        }
        return copy(frame, payload);
    }

    /** 标准错误帧不重新编码；成功响应使用 protobuf v1。 */
    static ProtocolFrame outbound(final ProtocolFrame frame) {
        if (ProtocolFeature.ERROR.enabledIn(frame.flags())) return frame;
        var reader = new ZeroReader(frame.payload());
        Object value = switch (frame.protocolId()) {
            case ProtocolIds.GAME_LOGIN_RESULT_PROTOCOL -> GameLoginResultProtocolDTOCodec.INSTANCE.read(reader);
            case ProtocolIds.GAME_SCENE_RESULT_PROTOCOL -> GameSceneResultProtocolDTOCodec.INSTANCE.read(reader);
            default -> throw new IllegalArgumentException("unknown protobuf response");
        };
        if (reader.isReadable()) throw new IllegalArgumentException("trailing binary payload");
        return copy(frame, encode(frame.protocolId(), value));
    }

    private static ProtocolFrame copy(final ProtocolFrame frame, final byte[] payload) {
        return new ProtocolFrame(frame.protocolId(), frame.protocolVersion(), frame.flags(), frame.extension(), payload);
    }

    private static byte[] encodeLogin(final GameLoginProtocolDTO value) {
        return GameMessages.Login.newBuilder()
                .setAccountId(value.accountId)
                .setToken(value.token)
                .setTraceId(value.traceId)
                .build().toByteArray();
    }

    private static GameLoginProtocolDTO decodeLogin(final byte[] bytes)
            throws com.google.protobuf.InvalidProtocolBufferException {
        var message = GameMessages.Login.parseFrom(bytes);
        var value = new GameLoginProtocolDTO();
        value.accountId = message.getAccountId();
        value.token = message.getToken();
        value.traceId = message.getTraceId();
        return value;
    }

    private static byte[] encodeEnterScene(final GameEnterSceneProtocolDTO value) {
        return GameMessages.EnterScene.newBuilder()
                .setUid(value.uid)
                .setSceneId(value.sceneId)
                .setTraceId(value.traceId)
                .build().toByteArray();
    }

    private static GameEnterSceneProtocolDTO decodeEnterScene(final byte[] bytes)
            throws com.google.protobuf.InvalidProtocolBufferException {
        var message = GameMessages.EnterScene.parseFrom(bytes);
        var value = new GameEnterSceneProtocolDTO();
        value.uid = message.getUid();
        value.sceneId = message.getSceneId();
        value.traceId = message.getTraceId();
        return value;
    }

    private static byte[] encodeMove(final GameMoveProtocolDTO value) {
        return GameMessages.Move.newBuilder()
                .setUid(value.uid)
                .setSceneId(value.sceneId)
                .setX(value.x)
                .setY(value.y)
                .setTraceId(value.traceId)
                .build().toByteArray();
    }

    private static GameMoveProtocolDTO decodeMove(final byte[] bytes)
            throws com.google.protobuf.InvalidProtocolBufferException {
        var message = GameMessages.Move.parseFrom(bytes);
        var value = new GameMoveProtocolDTO();
        value.uid = message.getUid();
        value.sceneId = message.getSceneId();
        value.x = message.getX();
        value.y = message.getY();
        value.traceId = message.getTraceId();
        return value;
    }

    private static byte[] encodeLoginResult(final GameLoginResultProtocolDTO value) {
        return GameMessages.LoginResult.newBuilder()
                .setUid(value.uid)
                .setAccountId(value.accountId)
                .setSessionId(value.sessionId)
                .setTraceId(value.traceId)
                .build().toByteArray();
    }

    private static GameLoginResultProtocolDTO decodeLoginResult(final byte[] bytes)
            throws com.google.protobuf.InvalidProtocolBufferException {
        var message = GameMessages.LoginResult.parseFrom(bytes);
        var value = new GameLoginResultProtocolDTO();
        value.uid = message.getUid();
        value.accountId = message.getAccountId();
        value.sessionId = message.getSessionId();
        value.traceId = message.getTraceId();
        return value;
    }

    private static byte[] encodeSceneResult(final GameSceneResultProtocolDTO value) {
        return GameMessages.SceneResult.newBuilder()
                .setUid(value.uid)
                .setSceneId(value.sceneId)
                .setX(value.x)
                .setY(value.y)
                .build().toByteArray();
    }

    private static GameSceneResultProtocolDTO decodeSceneResult(final byte[] bytes)
            throws com.google.protobuf.InvalidProtocolBufferException {
        var message = GameMessages.SceneResult.parseFrom(bytes);
        var value = new GameSceneResultProtocolDTO();
        value.uid = message.getUid();
        value.sceneId = message.getSceneId();
        value.x = message.getX();
        value.y = message.getY();
        return value;
    }
}
