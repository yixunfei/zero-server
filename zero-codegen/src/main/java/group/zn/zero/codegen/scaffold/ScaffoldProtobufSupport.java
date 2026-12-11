package group.zn.zero.codegen.scaffold;

import java.util.Map;

/** 官方 protoc 构建配置及显式 DTO 映射；协议源是生成工程的版本化输入。 @author zn */
final class ScaffoldProtobufSupport {
    private ScaffoldProtobufSupport() { }

    /** 填充可选 protobuf 构建与网络映射；仅修改渲染字典，无 IO。 */
    static void placeholders(final Map<String, String> values, final ProjectScaffoldRequest request) {
        boolean enabled = request.selections().protocol() == ScaffoldSelections.ApplicationProtocol.PROTOBUF;
        values.put("__PROTOBUF_DEPENDENCY__", enabled ? """
                    <dependency>
                        <groupId>com.google.protobuf</groupId><artifactId>protobuf-java</artifactId><version>3.25.5</version>
                    </dependency>
                """ : "");
        values.put("__PROTOBUF_BUILD__", enabled ? """
                    <extensions><extension>
                        <groupId>kr.motd.maven</groupId><artifactId>os-maven-plugin</artifactId><version>1.7.1</version>
                    </extension></extensions>
                """ : "");
        values.put("__PROTOBUF_PLUGINS__", enabled ? """
                        <plugin>
                            <groupId>org.xolstice.maven.plugins</groupId><artifactId>protobuf-maven-plugin</artifactId><version>0.6.1</version>
                            <configuration>
                                <protocArtifact>com.google.protobuf:protoc:3.25.5:exe:${os.detected.classifier}</protocArtifact>
                                <writeDescriptorSet>true</writeDescriptorSet><includeDependenciesInDescriptorSet>true</includeDependenciesInDescriptorSet>
                                <descriptorSetFileName>game-v1.pb</descriptorSetFileName>
                            </configuration>
                            <executions><execution><goals><goal>compile</goal><goal>compile-csharp</goal></goals></execution></executions>
                        </plugin>
                """ : "");
        if (!enabled) return;
        String ids = request.packageName() + ".generated.protocol.ProtocolIds.";
        values.put("__CLIENT_LOGIN_PAYLOAD__", "LocalGameProtobufAdapter.encode(" + ids + "GAME_LOGIN_PROTOCOL, request)");
        values.put("__SERVER_TEST_MOVE_PAYLOAD__", "LocalGameProtobufAdapter.encode(" + ids + "GAME_MOVE_PROTOCOL, request)");
        values.put("__CLIENT_LOGIN_RESPONSE__", "var login = LocalGameProtobufAdapter.decode(" + ids
                + "GAME_LOGIN_RESULT_PROTOCOL, response.payload(), " + request.packageName()
                + ".generated.dto.GameLoginResultProtocolDTO.class);");
        values.put("__FRAME_HANDLE_BODY__", """
                        try {
                            return handleEndpoint(LocalGameProtobufAdapter.inbound(frame)).thenApply(LocalGameProtobufAdapter::outbound);
                        } catch (IllegalArgumentException ex) {
                            return java.util.concurrent.CompletableFuture.completedFuture(
                                    group.zn.zero.protocol.ProtocolErrorFrames.response(frame,
                                            group.zn.zero.core.error.SystemErrorCode.INVALID_ARGUMENT.code()));
                        }
                """);
    }
}
