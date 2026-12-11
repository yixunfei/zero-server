import 'catalog_document_row.dart';

const documentedCatalogRowsProto = <String, CatalogDocRow>{
  "PROTO.SERIALIZATION": CatalogDocRow(
      relation: "`S/LK`",
      candidates:
          "自定义二进制、自定义文本、JSON、Protobuf、MessagePack、FlatBuffers、CBOR、Avro、XML、表单编码",
      scenarios: "schema、字段 ID、版本、未知字段、枚举、null、精度；SQL 属于查询语言，不作为通用网络 codec",
      configPaths: [
        "protocols[].linkRefs[]",
        "protocols[].schemaSource",
        "protocols[].codec",
        "protocols[].messageIds",
        "protocols[].valueMapping",
        "protocols[].envelope",
        "protocols[].limits",
        "protocols[].compatibility",
        "protocols[].codegenTargets[]",
        "sync[].tickRate",
        "sync[].snapshot",
        "sync[].inputTimeline",
        "sync[].prediction"
      ],
      policyIds: const []),
  "PROTO.MESSAGE": CatalogDocRow(
      relation: "`M/LK`",
      candidates:
          "command、response、push、event、snapshot、delta、input frame、replay、batch、stream",
      scenarios: "correlation、幂等键、优先级、压缩",
      configPaths: [
        "protocols[].linkRefs[]",
        "protocols[].schemaSource",
        "protocols[].codec",
        "protocols[].messageIds",
        "protocols[].valueMapping",
        "protocols[].envelope",
        "protocols[].limits",
        "protocols[].compatibility",
        "protocols[].codegenTargets[]",
        "sync[].tickRate",
        "sync[].snapshot",
        "sync[].inputTimeline",
        "sync[].prediction"
      ],
      policyIds: const []),
  "PROTO.SYNC": CatalogDocRow(
      relation: "`S/LK`",
      candidates: "请求响应、状态快照、增量、事件流、帧同步、锁步、客户端预测/服务器校正、回放",
      scenarios: "编码格式不能代替同步语义",
      configPaths: [
        "protocols[].linkRefs[]",
        "protocols[].schemaSource",
        "protocols[].codec",
        "protocols[].messageIds",
        "protocols[].valueMapping",
        "protocols[].envelope",
        "protocols[].limits",
        "protocols[].compatibility",
        "protocols[].codegenTargets[]",
        "sync[].tickRate",
        "sync[].snapshot",
        "sync[].inputTimeline",
        "sync[].prediction"
      ],
      policyIds: const []),
  "PROTO.VERSION": CatalogDocRow(
      relation: "`G/LK`",
      candidates: "开发破坏式、字段向后兼容、双读、双写、版本协商、能力探测、灰度",
      scenarios: "协议 ID、弃用窗口、回滚",
      configPaths: [
        "protocols[].linkRefs[]",
        "protocols[].schemaSource",
        "protocols[].codec",
        "protocols[].messageIds",
        "protocols[].valueMapping",
        "protocols[].envelope",
        "protocols[].limits",
        "protocols[].compatibility",
        "protocols[].codegenTargets[]",
        "sync[].tickRate",
        "sync[].snapshot",
        "sync[].inputTimeline",
        "sync[].prediction"
      ],
      policyIds: const []),
  "PROTO.GEN": CatalogDocRow(
      relation: "`S/P`",
      candidates: "构建期生成、运行时反射、手写映射",
      scenarios: "选择代码产物的生成方式；目标语言和生成目录在“生成目标”中多选，所有权、编译器版本和摘要仍需确认",
      configPaths: [
        "protocols[].linkRefs[]",
        "protocols[].schemaSource",
        "protocols[].codec",
        "protocols[].messageIds",
        "protocols[].valueMapping",
        "protocols[].envelope",
        "protocols[].limits",
        "protocols[].compatibility",
        "protocols[].codegenTargets[]",
        "sync[].tickRate",
        "sync[].snapshot",
        "sync[].inputTimeline",
        "sync[].prediction"
      ],
      policyIds: const []),
  "PROTO.GEN.TARGET": CatalogDocRow(
      relation: "`M/P`",
      candidates: "Java、C#、Dart、TypeScript、Go、Rust",
      scenarios: "可同时生成多个目标语言；每种语言需确认生成目录、编译器版本和产物所有权",
      configPaths: [
        "protocols[].codegenTargets[]",
        "protocols[].schemaSource",
        "protocols[].compatibility"
      ],
      policyIds: const []),
  "PROTO.ERROR": CatalogDocRow(
      relation: "`M/LK`",
      candidates: "统一 envelope、稳定错误码、字段错误、重试提示、未知提交标记、trace 关联",
      scenarios: "可同时启用多个错误字段；客户端可见和内部诊断分开，字段是否可空和何时出现分别定义",
      configPaths: [
        "protocols[].linkRefs[]",
        "protocols[].schemaSource",
        "protocols[].codec",
        "protocols[].messageIds",
        "protocols[].valueMapping",
        "protocols[].envelope",
        "protocols[].limits",
        "protocols[].compatibility",
        "protocols[].codegenTargets[]",
        "sync[].tickRate",
        "sync[].snapshot",
        "sync[].inputTimeline",
        "sync[].prediction"
      ],
      policyIds: const []),
};
