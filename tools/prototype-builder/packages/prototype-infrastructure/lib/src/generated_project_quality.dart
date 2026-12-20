import 'package:prototype_application/prototype_application.dart';
import 'package:xml/xml.dart';

/// Quality configuration copied into each self-contained operations project.
const generatedCheckstyleRules = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE module PUBLIC
        "-//Checkstyle//DTD Checkstyle Configuration 1.3//EN"
        "https://checkstyle.org/dtds/configuration_1_3.dtd">
<module name="Checker">
    <property name="charset" value="UTF-8"/>
    <module name="NewlineAtEndOfFile"/>
    <module name="FileLength"><property name="max" value="1500"/></module>
    <module name="TreeWalker">
        <module name="AvoidStarImport"/>
        <module name="MethodLength">
            <property name="max" value="100"/>
            <property name="countEmpty" value="true"/>
        </module>
        <module name="OuterTypeFilename"/>
    </module>
</module>
''';

/// Empty catches are rejected in generated glue and every vendored source root.
const generatedPmdRules = '''<?xml version="1.0" encoding="UTF-8"?>
<ruleset name="zeroServer Generated Project PMD Rules"
         xmlns="http://pmd.sourceforge.net/ruleset/2.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://pmd.sourceforge.net/ruleset/2.0.0 https://pmd.sourceforge.io/ruleset_2_0_0.xsd">
    <description>Reject empty catch blocks in generated and vendored code.</description>
    <rule ref="category/java/errorprone.xml/EmptyCatchBlock"/>
</ruleset>
''';

const _jacocoVersion = '0.8.15';
const _jacocoAgentName = 'zero-jacoco-agent.jar';
const _jacocoDataName = 'jacoco.exec';

/// `quality` profile 的属性和构建配置，普通 Maven 构建不启用这些插件执行。
/// Java 启动器可能损坏代理参数里的中文绝对路径，生成工程使用相对的 target 路径。
const generatedQualityBuild =
    '''<properties><argLine></argLine></properties><build><plugins>
  <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-clean-plugin</artifactId><version>3.5.0</version>
    <executions><execution><id>discard-previous-coverage</id><phase>initialize</phase><goals><goal>clean</goal></goals>
      <configuration><excludeDefaultDirectories>true</excludeDefaultDirectories><filesets><fileset>
        <directory>\${project.build.directory}</directory><includes><include>$_jacocoDataName</include></includes><followSymlinks>false</followSymlinks>
      </fileset></filesets></configuration>
    </execution></executions>
  </plugin>
  <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-dependency-plugin</artifactId><version>3.8.1</version>
    <executions><execution><id>copy-coverage-agent</id><phase>generate-test-resources</phase><goals><goal>copy</goal></goals>
      <configuration><artifactItems><artifactItem>
        <groupId>org.jacoco</groupId><artifactId>org.jacoco.agent</artifactId><version>$_jacocoVersion</version><classifier>runtime</classifier>
        <outputDirectory>\${project.build.directory}</outputDirectory><destFileName>$_jacocoAgentName</destFileName>
      </artifactItem></artifactItems></configuration>
    </execution></executions>
  </plugin>
  <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-surefire-plugin</artifactId>
    <configuration><workingDirectory>\${project.basedir}</workingDirectory><argLine>-javaagent:target/$_jacocoAgentName=destfile=target/$_jacocoDataName \${argLine}</argLine></configuration>
  </plugin>
  <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-enforcer-plugin</artifactId><version>3.5.0</version>
    <executions><execution><id>require-current-coverage</id><phase>test</phase><goals><goal>enforce</goal></goals>
      <configuration><rules><requireFilesExist><files><file>\${project.build.directory}/$_jacocoDataName</file></files></requireFilesExist></rules></configuration>
    </execution></executions>
  </plugin>
  <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-checkstyle-plugin</artifactId><version>3.5.0</version>
    <configuration><configLocation>config/checkstyle/zero-checkstyle.xml</configLocation><sourceDirectories>\${project.compileSourceRoots}</sourceDirectories><includeTestSourceDirectory>true</includeTestSourceDirectory><failOnViolation>true</failOnViolation></configuration>
    <executions><execution><id>generated-checkstyle</id><phase>verify</phase><goals><goal>check</goal></goals></execution></executions>
  </plugin>
  <plugin><groupId>org.apache.maven.plugins</groupId><artifactId>maven-pmd-plugin</artifactId><version>3.28.0</version>
    <configuration><targetJdk>21</targetJdk><rulesets><ruleset>config/pmd/zero-pmd-ruleset.xml</ruleset></rulesets><skipEmptyReport>false</skipEmptyReport><includeTests>true</includeTests></configuration>
    <executions><execution><id>generated-pmd</id><phase>verify</phase><goals><goal>pmd</goal><goal>check</goal></goals></execution></executions>
  </plugin>
  <plugin><groupId>com.github.spotbugs</groupId><artifactId>spotbugs-maven-plugin</artifactId><version>4.9.3.0</version>
    <configuration><effort>Max</effort><threshold>High</threshold><failThreshold>High</failThreshold><failOnError>true</failOnError></configuration>
    <executions><execution><id>generated-spotbugs</id><phase>verify</phase><goals><goal>check</goal></goals></execution></executions>
  </plugin>
  <plugin><groupId>org.jacoco</groupId><artifactId>jacoco-maven-plugin</artifactId><version>$_jacocoVersion</version>
    <configuration><dataFile>\${project.build.directory}/$_jacocoDataName</dataFile></configuration>
    <executions>
      <execution><id>coverage-report</id><phase>test</phase><goals><goal>report</goal></goals></execution>
      <execution><id>generated-coverage-check</id><phase>test</phase><goals><goal>check</goal></goals>
        <configuration><includes><include>group/zn/zero/prototype/**/*.class</include></includes><rules><rule><element>BUNDLE</element><limits><limit><counter>LINE</counter><value>COVEREDRATIO</value><minimum>0.60</minimum></limit><limit><counter>BRANCH</counter><value>COVEREDRATIO</value><minimum>0.50</minimum></limit></limits></rule></rules></configuration>
      </execution>
    </executions>
  </plugin>
</plugins></build>''';

/// Machine-readable quality scope for the existing profile manifests.
const generatedQualityManifest = {
  'command': 'mvn -Pquality clean verify',
  'staticAnalysis': ['Checkstyle', 'PMD', 'SpotBugs High'],
  'reportScope': 'all compiled sources',
  'coverageThresholdScope': 'group.zn.zero.prototype.* (aggregate)',
  'coverageThresholdClassFilter': 'group/zn/zero/prototype/**/*.class',
  'minimumLineRatio': 0.60,
  'minimumBranchRatio': 0.50,
};

/// Adds quality files without creating a second public contribution SPI.
void appendGeneratedQualityFiles(List<GeneratedProjectFile> files,
    GeneratedProjectFile Function(String, String) file) {
  files
    ..add(
        file('config/checkstyle/zero-checkstyle.xml', generatedCheckstyleRules))
    ..add(file('config/pmd/zero-pmd-ruleset.xml', generatedPmdRules));
}

/// 把共享 quality profile 追加到应用的 profiles，保留配方已有的其他配置。
///
/// 组合层只负责装配；规则文本仍由本文件唯一持有，避免第二个 owner 复制门禁。
/// 已存在同名 profile 或缺少根元素时直接失败，不输出半配置工程。
String withGeneratedQualityProfile(String pom) {
  final document = XmlDocument.parse(pom);
  final project = document.rootElement;
  if (project.name.local != 'project') {
    throw const ProjectGenerationException(
        'POM 缺少 project 根元素，无法注入 quality profile。');
  }
  final profiles =
      project.getElement('profiles') ?? XmlElement(XmlName('profiles'));
  if (profiles.findElements('profile').any(
      (profile) => profile.getElement('id')?.innerText.trim() == 'quality')) {
    throw const ProjectGenerationException('POM 已包含 quality profile，拒绝重复注入。');
  }
  if (profiles.parent == null) project.children.add(profiles);
  final quality = XmlDocument.parse(
      '<profile><id>quality</id>$generatedQualityBuild</profile>');
  profiles.children.add(quality.rootElement.copy());
  return document.toXmlString(pretty: true, indent: '  ') + '\n';
}
