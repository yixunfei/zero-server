import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:xml/xml.dart';

/// 与当前驱动引入的 SLF4J 1.7 API 对齐，避免借修绑定升级日志 API。
const diagnosticLoggingVersion = '1.7.36';

/// 由生成组合根显式选用的运行依赖；不伪装成仓库模块依赖。
const diagnosticLoggingDependencies = [
  {
    'group': 'org.slf4j',
    'artifact': 'slf4j-api',
    'version': diagnosticLoggingVersion,
    'scope': 'runtime',
  },
  {
    'group': 'org.slf4j',
    'artifact': 'slf4j-simple',
    'version': diagnosticLoggingVersion,
    'scope': 'runtime',
  },
];

/// 第三方诊断写 stderr；业务日志仍由既有 zero-log 与稳定错误标记负责。
const diagnosticLoggingManifest = {
  'provider': 'org.slf4j:slf4j-simple',
  'version': diagnosticLoggingVersion,
  'configuration': 'src/main/resources/simplelogger.properties',
  'destination': 'stderr',
  'scope': 'third-party-diagnostics',
};

/// 只修改应用根 dependencies；已有日志声明冲突时拒绝，避免多个绑定。
String withDiagnosticLogging(String pom) {
  final document = XmlDocument.parse(pom);
  final dependencies = document.rootElement.getElement('dependencies');
  if (dependencies == null) {
    throw const ProjectGenerationException('组合 POM 缺少应用 dependencies。');
  }
  for (final dependency in dependencies.findElements('dependency')) {
    final group = dependency.getElement('groupId')?.innerText;
    final artifact = dependency.getElement('artifactId')?.innerText;
    if (group == 'org.slf4j' ||
        (group == 'ch.qos.logback' && artifact == 'logback-classic') ||
        (group == 'org.apache.logging.log4j' &&
            {'log4j-slf4j-impl', 'log4j-slf4j2-impl'}.contains(artifact))) {
      throw const ProjectGenerationException('组合 POM 已声明日志 API 或绑定，拒绝重复贡献。');
    }
  }
  for (final item in diagnosticLoggingDependencies) {
    dependencies.children.add(XmlElement(XmlName('dependency'), [], [
      XmlElement(XmlName('groupId'), [], [XmlText(item['group']!)]),
      XmlElement(XmlName('artifactId'), [], [XmlText(item['artifact']!)]),
      XmlElement(XmlName('version'), [], [XmlText(item['version']!)]),
      XmlElement(XmlName('scope'), [], [XmlText(item['scope']!)]),
    ]));
  }
  return document.toXmlString(pretty: true, indent: '  ') + '\n';
}

/// 记录生成层附加依赖，保留原仓库来源及既有应用版本。
String withDiagnosticDependencyLock(String contents) {
  final lock = jsonDecode(contents) as Map<String, dynamic>;
  lock['runtimeDependencies'] = diagnosticLoggingDependencies;
  return const JsonEncoder.withIndent('  ').convert(lock);
}

/// 可由 JVM 系统属性覆盖；不写凭据，不添加日志桥接环。
const diagnosticLoggingProperties =
    '''# Third-party diagnostics; business logging stays with zero-log.
org.slf4j.simpleLogger.defaultLogLevel=info
org.slf4j.simpleLogger.logFile=System.err
org.slf4j.simpleLogger.cacheOutputStream=false
org.slf4j.simpleLogger.showDateTime=true
org.slf4j.simpleLogger.dateTimeFormat=yyyy-MM-dd'T'HH:mm:ss.SSSXXX
org.slf4j.simpleLogger.showThreadName=true
org.slf4j.simpleLogger.showLogName=true
''';
