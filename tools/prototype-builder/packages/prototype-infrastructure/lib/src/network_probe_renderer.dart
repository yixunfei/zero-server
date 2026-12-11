import 'network_probe_security_template.dart';
import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'network_probe_templates.dart';
import 'network_handler_files.dart';
import 'network_project_pom.dart';
import 'generated_project_quality.dart';
import 'snapshot_validation.dart';
import 'repository_source_snapshot.dart';
import 'runtime_design_files.dart';

/// 独立网络诊断工程；源码闭包与文件所有权可审计。
class NetworkProbeProjectRenderer implements ProjectRendererPort {
  /// 已校验并固定的依赖源码快照。
  final RepositorySourceSnapshot snapshot;
  const NetworkProbeProjectRenderer(this.snapshot);

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    validateCompositionSnapshot(snapshot);
    final network = NetworkProbePlan.resolve(blueprint);
    if (network.blockers.isNotEmpty)
      throw ProjectGenerationException(network.blockers.first);
    final hasHandler =
        network.transports.any((t) => t == 'tcp' || t == 'websocket');
    final quality = hasHandler &&
        network.transports.every((t) => t == 'tcp' || t == 'websocket');
    final refs = blueprint.requirements.nodes.map((item) => item.id).toList();
    GeneratedProjectFile file(String path, String contents,
            [String source = 'network.loopback-probe']) =>
        GeneratedProjectFile(
            path: path,
            contents: contents,
            sourceRef: source,
            requirementRefs: refs);
    final files = [
      file(
          'pom.xml',
          quality
              ? withGeneratedQualityProfile(
                  networkProjectPom(snapshot, hasHandler: hasHandler))
              : networkProjectPom(snapshot, hasHandler: hasHandler)),
      file('README.md', '$networkProbeReadme\n$runtimeDesignReadme'),
      if (network.transports.contains('kcp'))
        file('tools/init-probe-security.ps1', networkProbeSecuritySetup),
      file('src/main/java/group/zn/zero/prototype/NetworkProbeMain.java',
          networkProbeMainSource(network.transports)),
      if (hasHandler)
        ...networkHandlerFiles(network.transports, (p, c) => file(p, c),
            diagnosticSelfTest: !network.transports.contains('kcp')),
      file('reports/repository-source.json', snapshot.manifest,
          'repository.source-manifest'),
      file('reports/network-implementation.json', _implementation(network)),
      ...runtimeDesignFiles(blueprint, plan, catalog, requirementRefs: refs),
      for (final source in snapshot.files)
        file(source.path, source.contents, source.sourceRef),
    ];
    if (quality) appendGeneratedQualityFiles(files, file);
    files.add(file(
        'reports/file-ownership.json',
        _json({
          'schema': 'zero.prototype.file-ownership',
          'schemaVersion': '1.0.0',
          'files': [
            for (final item in files)
              {
                'path': item.path,
                'owner': item.owner.name,
                'sourceRef': item.sourceRef,
                'requirementRefs': item.requirementRefs,
                'conflictPolicy': 'fail',
              }
          ],
        })));
    return GeneratedProject(
        projectId: blueprint.project.id,
        profileId: networkProbeProfileId,
        files: List.unmodifiable(files));
  }

  /// 描述已选择传输的真实实现与剩余缺口；纯计算，不修改网络计划。
  String _implementation(NetworkProbePlan network) => _json({
        'profile': networkProbeProfileId,
        'transports': network.transports,
        'host': '127.0.0.1',
        'port': 0,
        'websocketPath': '/probe',
        'protocols': {'ping': 900001, 'echo': 900002},
        'protocolVersion': 1,
        'frameCodec': 'zero-binary-v1',
        'payloadCodec': 'json-gson',
        if (network.transports.contains('udp'))
          'udp': {
            'datagramBytes': 1200,
            'peerContexts': 256,
            'idleMs': 30000,
            'inFlight': 64,
            'deadlineMs': 3000,
            'delivery': 'single-send-unreliable-unordered-no-dedup',
            'invalidFrame': 'drop-datagram-keep-listener',
          },
        if (network.transports.contains('kcp'))
          'kcp': {
            'control': 'TLS TCP',
            'identity': 'external-service-digest',
            'protocols': {'acquire': 900010, 'revoke': 900011},
            'protection': 'ChaCha20-Poly1305',
            'sessions': 64,
            'ticketMs': 60000,
            'frameBytes': 32768,
            'mtu': 1200,
            'datagramBytes': 1472,
            'deadlineMs': 3000,
            'controlConnections': 64,
            'tasks': 64,
            'secretEnvironmentNames': [
              'ZERO_PROBE_KEYSTORE',
              'ZERO_PROBE_KEYSTORE_PASSWORD_FILE',
              'ZERO_PROBE_AUTH_FILE',
              'ZERO_PROBE_TRUST_CERT',
              'ZERO_PROBE_TOKEN_FILE'
            ],
          },
        'modules': snapshot.modules.map((item) => item.id).toList(),
        'verification': 'NetworkProbeMain self-test',
        if (network.transports.any((t) => t == 'tcp' || t == 'websocket'))
          'businessExample': {
            'main': 'group.zn.zero.prototype.handler.HandlerServer',
            'transports': network.transports
                .where((t) => t == 'tcp' || t == 'websocket')
                .toList(),
            'protocolId': 910001,
            'version': 1,
            'textBytes': 4096,
            'inFlight': 64,
            'closeDrainSeconds': 3,
            'websocketPath': '/business',
            'quality':
                network.transports.every((t) => t == 'tcp' || t == 'websocket'),
            'scope': 'loopback-stateless-example-no-auth-no-retry',
          },
        'gaps': [
          'business authentication',
          'reconnect',
          'other codecs',
          'GUI client'
        ],
      });

  String _json(Object value) =>
      const JsonEncoder.withIndent('  ').convert(value);
}
