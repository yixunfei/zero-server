# zero-ownership-nacos 接入卡片

## 依赖选择

```xml
<dependency>
  <groupId>group.zn.zero</groupId>
  <artifactId>zero-ownership-nacos</artifactId>
  <version>0.1.2-SNAPSHOT</version>
</dependency>
```

## 接入入口

使用 register 公布端点并保留返回的注销句柄，resolver 供 RPC 查询。所有权仍由有权判定租约的存储端验证，发现到实例本身不能授权写入。

在同一组合根创建 NacosOwnerPrototypeDirectory(settings)。将 resolver() 传给路由组件；退出时先关闭 register(instance) 返回的句柄，再关闭目录。

实现入口见 [NacosOwnerPrototypeDirectory.java](../../zero-ownership-nacos/src/main/java/group/zn/zero/ownership/nacos/NacosOwnerPrototypeDirectory.java)。调用示例或验收入口见 [run_owner_acceptance.dart](../../tools/prototype-builder/packages/prototype-infrastructure/tool/run_owner_acceptance.dart)。

## 验证

本模块无独立单元测试。下列命令编译适配器并运行其依赖模块测试；真实注册、定位与撤销需隔离 Nacos 等服务和生成工程验收。

在仓库根目录使用 JDK 21、Maven 3.9+ 执行下列命令。

```powershell
mvn -B -ntp -pl zero-ownership-nacos -am package
```

[全部模块卡片](README.md)
