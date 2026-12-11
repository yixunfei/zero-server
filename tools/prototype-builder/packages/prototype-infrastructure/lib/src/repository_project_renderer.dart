import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'repository_room_template.dart';
import 'repository_source_snapshot.dart';

/// 将经过审查的协议/身份配方与真实仓库房间实现组合；不执行文件 IO。
class RepositoryProjectRenderer implements ProjectRendererPort {
  /// 已读取且固定的实现源码快照。
  final RepositorySourceSnapshot snapshot;

  /// 提供协议与身份胶合代码的配方。
  final ProjectRendererPort recipe;

  const RepositoryProjectRenderer(
      {required this.snapshot, required this.recipe});

  /// 同步生成源码、构建配置与来源报告；不改变蓝图或快照。
  /// 不符合已注册房间闭包或不支持的配方会抛出生成异常。
  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    if (!snapshot.modules.any((module) => module.id == 'zero-room')) {
      throw const ProjectGenerationException('房间实现缺少 zero-room 源码快照。');
    }
    final project = recipe.render(blueprint, plan, catalog);
    final ttl = const RuntimeProfileSupport().sessionTtlMillis(blueprint);
    if (![roomLifecycleProfileId, identityRoomProfileId]
        .contains(project.profileId)) {
      throw const ProjectGenerationException('该配方尚未注册仓库实现适配。');
    }
    final requirementRefs = blueprint.requirements.nodes
        .where((node) =>
            node.attributes['verticalCapabilityRef'] ==
            roomLifecycleCapabilityId)
        .map((node) => node.id)
        .toList();
    final files = <GeneratedProjectFile>[
      for (final file in project.files)
        if (file.path != 'reports/file-ownership.json')
          _adapt(file, project.profileId == identityRoomProfileId,
              requirementRefs, ttl),
      _file(
          'configuration/runtime-profile.json',
          _pretty({
            'profile': project.profileId,
            'sessionTtlMillis': ttl,
            'selections': blueprint.selections
                .map((selection) => selection.toJson())
                .toList(),
          }),
          'repository.effective-configuration',
          requirementRefs),
      for (final file in snapshot.files)
        _file(file.path, file.contents, file.sourceRef, requirementRefs),
      _file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest', requirementRefs),
      _file(
          'reports/repository-implementation.json',
          _pretty({
            'capability': roomLifecycleCapabilityId,
            'provider': 'repository.zero-room.local',
            'modules': snapshot.modules.map((module) => module.id).toList(),
            'requirementRefs': requirementRefs,
            'entryPoint': 'group.zn.zero.room.LocalRoomService',
            'adapter': 'src/main/java/group/zn/zero/prototype/Room.java',
            'execution':
                'existing serial owner -> synchronous LocalActorScheduler',
            'restart': 'unavailable',
            'persistence': 'memory-only',
            'verification': 'requires-output-acceptance',
          }),
          'repository.implementation-binding',
          requirementRefs),
    ];
    files.add(_file(
        'reports/file-ownership.json',
        _pretty({
          'schema': 'zero.prototype.file-ownership',
          'schemaVersion': '1.0.0',
          'files': [
            for (final file in files)
              {
                'path': file.path,
                'owner': file.owner.name,
                'sourceRef': file.sourceRef,
                'requirementRefs': file.requirementRefs,
                'conflictPolicy': 'fail',
              }
          ],
        }),
        'repository.file-ownership',
        requirementRefs));
    return GeneratedProject(
        projectId: project.projectId,
        profileId: project.profileId,
        files: List.unmodifiable(files));
  }

  GeneratedProjectFile _adapt(GeneratedProjectFile file, bool identity,
      List<String> requirementRefs, int ttl) {
    if (file.path == 'pom.xml') {
      final sources = snapshot.modules
          .map((module) => '<source>vendor/${module.id}/src/main/java</source>')
          .join();
      final plugin = '''<plugin>
        <groupId>org.codehaus.mojo</groupId><artifactId>build-helper-maven-plugin</artifactId><version>3.6.1</version>
        <executions><execution><id>repository-sources</id><phase>generate-sources</phase><goals><goal>add-source</goal></goals>
          <configuration><sources>$sources</sources></configuration>
        </execution></executions>
      </plugin>''';
      if (!file.contents.contains('</plugins>'))
        throw const ProjectGenerationException('配方缺少构建插件入口。');
      var pom =
          file.contents.replaceFirst('</plugins>', '$plugin\n    </plugins>');
      if (snapshot.externalDependencies.isNotEmpty) {
        final dependencies = snapshot.externalDependencies
            .map((item) =>
                '<dependency><groupId>${item.group}</groupId><artifactId>${item.artifact}</artifactId>'
                '<version>${item.version}</version></dependency>')
            .join('\n');
        // 最后一个 dependencies 属于应用，前面的 dependencyManagement 仍保留。
        final index = pom.lastIndexOf('</dependencies>');
        if (index < 0) throw const ProjectGenerationException('配方缺少应用依赖入口。');
        pom = pom.replaceRange(index, index, '$dependencies\n');
      }
      return _file(file.path, pom, 'repository.build', requirementRefs);
    }
    if (file.path.endsWith('/Room.java')) {
      var contents = repositoryRoomTemplate;
      if (identity) {
        contents = contents.replaceFirst(
            '  public void disconnected(Channel channel) {',
            '''  /** 撤销玩家的推送连接；仅由 owner 调用。 */
  public void revokePlayer(String playerId) { if (playerId != null) channels.remove(playerId); }
  /** 过滤失效身份后发布；仅由 owner 调用。 */
  public void publish(ObjectNode response, SessionService sessions) {
    channels.entrySet().removeIf(entry -> !sessions.isPlayerActive(entry.getKey()));
    publish(response);
  }
  public void disconnected(Channel channel) {''');
      }
      return _file(file.path, contents, 'repository.room-protocol-adapter',
          requirementRefs);
    }
    if (file.path == 'README.md') {
      final readme =
          file.contents.replaceAll('默认 TTL 为 15 分钟', '默认 TTL 为 $ttl 毫秒');
      return _file(
          file.path,
          '$readme\n## 仓库实现来源\n\n'
          '房间状态由随工程交付的 `zero-room` 实现，依赖 `zero-actor` 与 `zero-core`。'
          '源码保留在 `vendor/<module>/src/main/java`，由本工程统一编译，不需要安装父仓库制品。'
          '原始 POM 位于 `provenance/repository`，仅用于溯源；本工程不继承其中的构建插件。\n\n'
          '`reports/repository-source.json` 记录当前工作树的文件摘要；源码修改会受到重生成冲突保护。'
          '业务规则入口为 `Room.java`，状态机实现入口为 vendor 中的 `LocalRoomService.java`。\n',
          file.sourceRef,
          requirementRefs);
    }
    return file;
  }

  GeneratedProjectFile _file(String path, String contents, String source,
          List<String> requirements) =>
      GeneratedProjectFile(
          path: path,
          contents: contents,
          sourceRef: source,
          requirementRefs: List.unmodifiable(requirements));

  String _pretty(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
