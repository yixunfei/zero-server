# 0.x 新建 HTTPS 类型化操作关系

在 schema 2.0.0 蓝图中，给两个不同进程间的职责新建直连接口，启用 HTTPS 只读运行，选择 POST 和接收方的只读提供端口。表单显示所选版本、请求与响应字段。填写接口路径、接收端端口及部署地址。未填地址使用回环，未填关系期限使用 1500 毫秒。生成的工程 README 列出接收端证书、调用端信任文件和两端签名材料的配置键。

CLI 可通过 edit_service_modules.dart replay 回放同一操作。下面的输入假定两端职责、提供端口已存在，下一可用关系 ID 为 link.call1。重新生成前通过 review_service_source.dart 审查并应用新的来源闭包。

```json
[{
  "op": "connectHttpsOperation",
  "baseRevision": 0,
  "id": "link.call1",
  "source": "role.alpha",
  "target": "role.beta",
  "providePort": "port.role.beta.provide",
  "binding": {
    "transport": "https",
    "execution": "async",
    "deadlineMillis": 1500,
    "route": {"path": "/inspect", "port": 28443, "listenAddress": "127.0.0.1", "destination": "127.0.0.1"}
  }
}]
```

旧蓝图仍可按原绑定生成。要更改已有 HTTPS POST，先声明同名只读契约，在旧关系上预览并确认迁移，再另存蓝图；旧 GET 继续使用原方法。用户将类型化调用与处理器接入生成的 Operation 类。配置、重试与原位再生成实测见[本轮验收](../../plans/plan030-工程质量与场景装配.md)。
