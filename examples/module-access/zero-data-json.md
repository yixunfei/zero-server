# zero-data-json 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-data-json</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

每个数据域注入独立的信封 store。mutate 使用版本和操作标识执行 CAS；删除写入墓碑，后续更新覆盖最后一次操作后无法再用该标识重放旧结果。

创建的 expectedVersion 为 0，例如 `repository.mutate("create", "p1", 0, "c1", "{\"score\":1}")`。下次 update 使用已返回的版本和新的 operationId。

实现入口见 [JsonDocumentRepository.java](../../zero-data-json/src/main/java/group/zn/zero/data/json/JsonDocumentRepository.java)。调用示例或验收入口见 [JsonDocumentRepositoryTest.java](../../zero-data-json/src/test/java/group/zn/zero/data/json/JsonDocumentRepositoryTest.java)。

## 验证

用内存信封 store 验证 CAS、墓碑与操作重放。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-data-json -am "-Dtest=JsonDocumentRepositoryTest" "-Dsurefire.failIfNoSpecifiedTests=false" test
```

[全部模块卡片](README.md)
