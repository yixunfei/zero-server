import 'repository_source_snapshot.dart';

/// 网络工程共享依赖及构建基线；来源依赖已由快照拒绝冲突。
String networkProjectPom(RepositorySourceSnapshot snapshot,
    {required bool hasHandler, String artifactId = 'network-probe'}) {
  final roots = snapshot.modules
      .map((m) => '<source>vendor/${m.id}/src/main/java</source>')
      .join();
  final deps = snapshot.externalDependencies
      .map((d) => '<dependency><groupId>${d.group}</groupId>'
          '<artifactId>${d.artifact}</artifactId><version>${d.version}</version>'
          '${d.exclusions.isEmpty ? '' : '<exclusions>${d.exclusions.map((e) => '<exclusion><groupId>${e.split(':')[0]}</groupId><artifactId>${e.split(':')[1]}</artifactId></exclusion>').join()}</exclusions>'}</dependency>')
      .join();
  return '''<project xmlns="http://maven.apache.org/POM/4.0.0">
  <modelVersion>4.0.0</modelVersion>
  <groupId>group.zn.zero.prototype</groupId><artifactId>$artifactId</artifactId><version>0.1.0-SNAPSHOT</version>
  <properties><maven.compiler.release>21</maven.compiler.release><project.build.sourceEncoding>UTF-8</project.build.sourceEncoding></properties>
  <dependencies>$deps${hasHandler ? '<dependency><groupId>org.junit.jupiter</groupId><artifactId>junit-jupiter</artifactId><version>5.11.4</version><scope>test</scope></dependency>' : ''}</dependencies>
  <build><plugins>
    <plugin><groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version>
      <executions><execution><id>vendor</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals><configuration><sources>$roots</sources></configuration></execution></executions>
    </plugin>
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-compiler-plugin</artifactId><version>3.14.0</version></plugin>
    ${hasHandler ? '<plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId><version>3.2.5</version></plugin>' : ''}
    <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-dependency-plugin</artifactId><version>3.8.1</version></plugin>
  </plugins></build>
</project>
''';
}
