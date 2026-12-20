import 'package:prototype_application/prototype_application.dart';
import 'package:xml/xml.dart';

import 'repository_source_snapshot.dart';

/// 只把已审查依赖接入应用的直接依赖区，不能落进 BOM、构建插件或某个 profile。
/// 各配方提供自身的应用依赖，例如 JUnit。快照提供源码编译依赖及其排除规则。
String withRepositoryDependencies(String pom, RepositorySourceSnapshot snapshot,
    {String? vendorPlugin}) {
  final document = XmlDocument.parse(pom);
  final root = document.rootElement;
  final sections = root.findElements('dependencies').toList();
  if (root.name.local != 'project' || sections.length != 1) {
    throw const ProjectGenerationException('配方需要唯一的应用依赖入口。');
  }
  if (vendorPlugin != null) {
    final plugins = root.getElement('build')?.getElement('plugins');
    if (plugins == null) {
      throw const ProjectGenerationException('配方缺少应用构建插件入口。');
    }
    plugins.children.add(XmlDocument.parse(vendorPlugin).rootElement.copy());
  }
  final section = sections.single;
  final coordinates = <String>{
    for (final entry in section.findElements('dependency'))
      "${entry.getElement('groupId')?.innerText.trim()}:${entry.getElement('artifactId')?.innerText.trim()}",
  };
  final builder = XmlBuilder();
  for (final dependency in snapshot.externalDependencies) {
    final key = '${dependency.group}:${dependency.artifact}';
    if (!coordinates.add(key)) {
      throw ProjectGenerationException('应用或来源重复声明依赖：$key。');
    }
    builder.element('dependency', nest: () {
      builder.element('groupId', nest: dependency.group);
      builder.element('artifactId', nest: dependency.artifact);
      builder.element('version', nest: dependency.version);
      if (dependency.optional) builder.element('optional', nest: 'true');
      if (dependency.exclusions.isEmpty) return;
      builder.element('exclusions', nest: () {
        for (final coordinate in dependency.exclusions) {
          final parts = coordinate.split(':');
          if (parts.length != 2 || parts.any((part) => part.trim().isEmpty)) {
            throw ProjectGenerationException('传递依赖排除坐标无效：$coordinate');
          }
          builder.element('exclusion', nest: () {
            builder.element('groupId', nest: parts.first);
            builder.element('artifactId', nest: parts.last);
          });
        }
      });
    });
  }
  section.children.insertAll(
      0,
      builder
          .buildFragment()
          .childElements
          .map((node) => node.copy())
          .toList());
  return document.toXmlString(pretty: true, indent: '  ') + '\n';
}
