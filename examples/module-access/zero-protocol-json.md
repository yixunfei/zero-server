# zero-protocol-json 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-protocol-json</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

为每个消息类型注册对应 codec，传入恰好一个 UTF-8 JSON 值。非法字节或非标准语法返回 DECODE_FAILED；编码无法表示为 UTF-8 的文本返回 ENCODE_FAILED。

DTO 和 ProtocolDefinition 由组合根提供。编码使用 codec.encode(definition, message)，解码使用 codec.decode(definition, bytes, Message.class)，同一个 codec 两侧的消息类型必须一致。

实现入口见 [JsonProtocolCodec.java](../../zero-protocol-json/src/main/java/group/zn/zero/protocol/codec/JsonProtocolCodec.java)。调用示例或验收入口见 [JsonProtocolCodecTest.java](../../zero-protocol-json/src/test/java/group/zn/zero/protocol/codec/JsonProtocolCodecTest.java)。

## 验证

验证 DTO 往返、非法字节、多个值、非标准语法以及 UTF-8 编码失败。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-protocol-json -am "-Dtest=JsonProtocolCodecTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
