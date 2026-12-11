package group.zn.zero.codegen.scaffold;

import java.util.Map;

/** 业务协议选择的 codec/dispatcher/客户端模板映射；保持网络与协议装配职责独立。 @author zn */
final class ScaffoldProtocolSupport {
    private ScaffoldProtocolSupport() { }

    /** 只修改生成字典，所有 codec 均有显式选择；无 IO。 */
    static void placeholders(final Map<String, String> values, final ProjectScaffoldRequest request) {
        boolean json = request.selections().protocol() == ScaffoldSelections.ApplicationProtocol.JSON;
        values.put("__REQUEST_DISPATCH_BODY__", "        try (ZeroWriter writer = new ZeroWriter()) {\n"
                + "            codec.write(writer, request);\n"
                + "            return dispatch(id, writer.toByteArray());\n        }");
        values.put("__FRAME_HANDLE_BODY__", "        return handleEndpoint(frame);");
        values.put("__DISPATCH_METHOD__", json ? "dispatchJsonAsync" : "dispatchAsync");
        values.put("__LOGIN_ENDPOINT_METHOD__", "endpointGameLoginEventBOlogin" + (json ? "Json" : ""));
        values.put("__ENTER_ENDPOINT_METHOD__", "endpointGameEnterSceneEventBOenterScene" + (json ? "Json" : ""));
        values.put("__MOVE_ENDPOINT_METHOD__", "endpointGameMoveEventBOmove" + (json ? "Json" : ""));
        values.put("__CLIENT_LOGIN_PAYLOAD__", clientLoginPayload(request.selections(), request.packageName()));
        values.put("__CLIENT_LOGIN_RESPONSE__", clientLoginResponse(request.selections(), request.packageName()));
        values.put("__SERVER_TEST_MOVE_PAYLOAD__", serverTestMovePayload(request.selections(), request.packageName()));
        values.put("__LOGIN_RESPONSE_PAYLOAD_CODEC__", responsePayloadCodec(request.selections(), request.packageName(),
                "GameLoginResultProtocolDTO", "GAME_LOGIN_RESULT_PROTOCOL"));
        values.put("__SCENE_RESPONSE_PAYLOAD_CODEC__", responsePayloadCodec(request.selections(), request.packageName(),
                "GameSceneResultProtocolDTO", "GAME_SCENE_RESULT_PROTOCOL"));
        values.put("__LOCAL_LOGIN_PAYLOAD_CODEC__", responsePayloadCodec(request.selections(), request.packageName(),
                "GameLoginProtocolDTO", "GAME_LOGIN_PROTOCOL"));
        values.put("__LOCAL_ENTER_PAYLOAD_CODEC__", responsePayloadCodec(request.selections(), request.packageName(),
                "GameEnterSceneProtocolDTO", "GAME_ENTER_SCENE_PROTOCOL"));
        values.put("__LOCAL_MOVE_PAYLOAD_CODEC__", responsePayloadCodec(request.selections(), request.packageName(),
                "GameMoveProtocolDTO", "GAME_MOVE_PROTOCOL"));
        ScaffoldProtobufSupport.placeholders(values, request);
    }

    private static String clientLoginPayload(final ScaffoldSelections selections, final String packageName) {
        return selections.protocol() == ScaffoldSelections.ApplicationProtocol.JSON
                ? "LocalGameJsonAdapter.encode(" + packageName
                        + ".generated.protocol.ProtocolIds.GAME_LOGIN_PROTOCOL, request)"
                : "encodeLogin(request)";
    }

    private static String clientLoginResponse(final ScaffoldSelections selections, final String packageName) {
        return selections.protocol() == ScaffoldSelections.ApplicationProtocol.JSON
                ? "var login = LocalGameJsonAdapter.decode(" + packageName
                        + ".generated.protocol.ProtocolIds.GAME_LOGIN_RESULT_PROTOCOL, response.payload(), "
                        + packageName + ".generated.dto.GameLoginResultProtocolDTO.class);"
                : "ZeroReader reader = new ZeroReader(response.payload());\n"
                        + "        var login = " + packageName
                        + ".generated.dto.codec.GameLoginResultProtocolDTOCodec.INSTANCE.read(reader);\n"
                        + "        if (reader.isReadable()) throw new IllegalStateException(\"trailing response bytes\");";
    }

    private static String serverTestMovePayload(final ScaffoldSelections selections, final String packageName) {
        return selections.protocol() == ScaffoldSelections.ApplicationProtocol.JSON
                ? "LocalGameJsonAdapter.encode(" + packageName
                        + ".generated.protocol.ProtocolIds.GAME_MOVE_PROTOCOL, request)"
                : "encodeMove(request)";
    }

    private static String responsePayloadCodec(final ScaffoldSelections selections, final String packageName,
            final String dto, final String protocol) {
        return selections.protocol() == ScaffoldSelections.ApplicationProtocol.JSON
                ? packageName + ".generated.dto.codec." + dto + "JsonCodec.INSTANCE.asPayloadCodec("
                        + packageName + ".generated.protocol.GeneratedProtocolDefinitions.require("
                        + packageName + ".generated.protocol.ProtocolIds." + protocol + "))"
                : packageName + ".generated.dto.codec." + dto + "Codec.INSTANCE";
    }

}
