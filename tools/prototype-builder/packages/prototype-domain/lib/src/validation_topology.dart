part of 'validation.dart';

/// 部署、监听、模块归属和跨进程链路必须按同一份拓扑校验。
extension _TopologyValidation on BlueprintValidator {
  /// 校验服务器对外暴露、监听端口、访问限制与职能划分。
  ///
  /// 服务器配置回答“谁能连、用什么协议、监听哪个端口、还加了什么限制”，
  /// 以及“这台服务器承担什么职能”。对外可达却没有监听端口、端口重复、
  /// 没有访问限制都属于配置自相矛盾，必须阻断。远端玩法或旧未声明玩法边界的
  /// 设计缺少游戏逻辑时保留缺口提醒；明确本地玩法或无玩法接口不需要这一职能。
  void _validateServerTopology(
    BlueprintDocument blueprint,
    List<Diagnostic> out,
  ) {
    final architecture = blueprint.architecture;
    for (final deployment in architecture.deployments) {
      _validateDeploymentExposure(deployment, out);
      _validateDeploymentListeners(deployment, out);
      _validateDeploymentRole(deployment, out);
    }
    if (architecture.deployments.isNotEmpty &&
        gameLogicDeployments(architecture).isEmpty &&
        _needsServerGameplayReminder(blueprint)) {
      out.add(
        Diagnostic(
          code: 'SERVER-07',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.deployments',
          relatedIds: const [],
          explanation: '没有任何服务器声明“游戏逻辑”职能；拓扑可能只有接入、'
              '目录或空监听，业务命令没有落点。',
          suggestions: const [
            '把承载业务命令的服务器职能设为游戏逻辑（可以有多台，按世界或区服分片）。',
          ],
          blocking: false,
        ),
      );
    }
  }

  /// 类型化远端职责已放入进程就是业务落点，无需重复旧拓扑职能；规则仍由开发者实现。
  bool _needsServerGameplayReminder(BlueprintDocument blueprint) {
    try {
      final boundary = RuntimeBoundary.read(blueprint.extensions);
      if (boundary == null) return true;
      if (boundary.gameplay != GameplayLocation.server) return false;
      for (final role in blueprint.architecture.roles) {
        final service = ServiceDesign.read(role);
        if (service == null || !service.remote) continue;
        final assigned = blueprint.architecture.deployments.any((process) {
          final roles = process.attributes['roleRefs'];
          return process.refs.contains(service.id) ||
              (roles is List && roles.contains(service.id));
        });
        if (assigned) return false;
      }
      return true;
    } on FormatException {
      // 未识别输入不能猜成本地或无玩法，也不能掩盖旧拓扑提醒。
      return true;
    }
  }

  void _validateDeploymentExposure(
    BlueprintObject deployment,
    List<Diagnostic> out,
  ) {
    final exposure = deployment.attributes['exposure']?.toString();
    if (exposure == null) return;
    final listeners = serverListeners(deployment);
    final publicListeners = [
      for (final listener in listeners)
        if (listener.exposure == ServerExposure.external) listener,
    ];
    if (!ServerExposure.isValid(exposure)) {
      out.add(
        Diagnostic(
          code: 'SERVER-01',
          severity: DiagnosticSeverity.error,
          path: 'architecture.deployments.${deployment.id}.exposure',
          relatedIds: [deployment.id],
          explanation: '服务器暴露方式不在允许集合内：$exposure。',
          suggestions: const ['使用外部可达、仅内部或仅本机。'],
          blocking: true,
        ),
      );
      return;
    }
    final hasUsableListener = publicListeners.any(
      (listener) => listener.port > 0 && listener.protocol.trim().isNotEmpty,
    );
    if (exposure == ServerExposure.external && !hasUsableListener) {
      out.add(
        Diagnostic(
          code: 'SERVER-01',
          severity: DiagnosticSeverity.error,
          path: 'architecture.deployments.${deployment.id}',
          relatedIds: [deployment.id],
          explanation: '服务器声明对外可达，但没有声明外部监听的协议和端口；'
              '客户端无法知道该连哪里。',
          suggestions: const [
            '补上外部监听的协议和端口。',
            '或把暴露方式改为仅内部/仅本机。',
          ],
          blocking: true,
        ),
      );
    }
    if (exposure != ServerExposure.external && publicListeners.isNotEmpty) {
      out.add(
        Diagnostic(
          code: 'SERVER-01',
          severity: DiagnosticSeverity.error,
          path: 'architecture.deployments.${deployment.id}.listeners',
          relatedIds: [deployment.id],
          explanation: '服务器声明为 $exposure，却存在外部可达的监听；'
              '暴露方式与监听配置矛盾。',
          suggestions: const ['统一暴露方式与监听，不要把冲突留给部署阶段猜。'],
          blocking: true,
        ),
      );
    }
  }

  void _validateDeploymentListeners(
    BlueprintObject deployment,
    List<Diagnostic> out,
  ) {
    final listeners = serverListeners(deployment);
    for (final listener in listeners) {
      if (listener.port < 1 || listener.port > 65535) {
        out.add(
          Diagnostic(
            code: 'SERVER-15',
            severity: DiagnosticSeverity.error,
            path: 'architecture.deployments.${deployment.id}.listeners',
            relatedIds: [deployment.id],
            explanation: '${serverListenerLabel(listener)} 的端口超出有效范围 '
                '1–65535。',
            suggestions: const ['为监听指定 1 到 65535 之间的端口。'],
            blocking: true,
          ),
        );
      }
      if (listener.exposure != ServerExposure.external) continue;
      if (ServerRestriction.isRestrictive(listener.restriction)) continue;
      out.add(
        Diagnostic(
          code: 'SERVER-02',
          severity: DiagnosticSeverity.error,
          path: 'architecture.deployments.${deployment.id}.listeners',
          relatedIds: [deployment.id],
          explanation: '外部监听 ${listener.port}/${listener.protocol} 没有访问限制；'
              '任何能路由到该地址的调用方都能建立连接。',
          suggestions: const [
            '声明 TLS+鉴权、IP 白名单、mTLS 或服务 Token。',
            '如果只允许本机访问，把暴露方式改为仅本机。',
          ],
          blocking: true,
        ),
      );
    }
    // 端口是服务器独占资源：同一端口出现两条监听即冲突，与监听类别无关。
    // 只比较“类别不同”的监听会漏掉两条同类监听抢同一端口的情况，而后者
    // 同样是启动时至少一条绑定失败。
    final ports = <int, ServerListener>{};
    for (final listener in listeners) {
      if (listener.port <= 0) continue;
      final previous = ports[listener.port];
      if (previous == null) {
        ports[listener.port] = listener;
        continue;
      }
      out.add(
        Diagnostic(
          code: 'SERVER-03',
          severity: DiagnosticSeverity.error,
          path: 'architecture.deployments.${deployment.id}.listeners',
          relatedIds: [deployment.id],
          explanation: '同一服务器上 ${serverListenerLabel(previous)} 与 '
              '${serverListenerLabel(listener)} 使用同一端口 ${listener.port}，'
              '启动时至少有一条监听绑定失败。',
          suggestions: const ['为不同监听分配不同端口。'],
          blocking: true,
        ),
      );
    }
    final protocols = <String, int>{};
    for (final listener in serverInternalListeners(deployment)) {
      final protocol = listener.protocol.trim();
      if (protocol.isEmpty) continue;
      final previous = protocols[protocol];
      if (previous != null) {
        out.add(
          Diagnostic(
            code: 'SERVER-11',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.deployments.${deployment.id}.listeners',
            relatedIds: [deployment.id],
            explanation: '同一服务器有多个内部监听使用「$protocol」'
                '（$previous 与 ${listener.port}）；链路只声明协议时无法确定'
                '该连哪个端口，每条这样的链路会报 SERVER-13。',
            suggestions: const [
              '合并为一条监听，或给不同来源的链路分别指定端口。',
            ],
            blocking: false,
          ),
        );
      } else {
        protocols[protocol] = listener.port;
      }
    }
  }

  void _validateDeploymentRole(
    BlueprintObject deployment,
    List<Diagnostic> out,
  ) {
    final exposure = deployment.attributes['exposure']?.toString();
    if (exposure == null) return;
    final logicRole = deployment.attributes['logicRole']?.toString();
    if (logicRole == null || logicRole.isEmpty) {
      out.add(
        Diagnostic(
          code: 'SERVER-09',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.deployments.${deployment.id}',
          relatedIds: [deployment.id],
          explanation: '服务器没有声明职能，无法判断它是否游戏逻辑服务器。',
          suggestions: const ['在服务器配置中选择职能（游戏逻辑、战斗与房间、匹配、中心等）。'],
          blocking: false,
        ),
      );
    }
    if (exposure == ServerExposure.external &&
        deployment.attributes['emptyDeployment'] == true) {
      out.add(
        Diagnostic(
          code: 'SERVER-10',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.deployments.${deployment.id}',
          relatedIds: [deployment.id],
          explanation: '服务器对外可达，但没有任何职责角色；它目前只是一个空监听。',
          suggestions: const ['为它分配需要对外提供的业务功能，或把暴露方式改为仅内部。'],
          blocking: false,
        ),
      );
    }
  }

  /// 校验模块显式引用的服务器。
  ///
  /// 数据域、定时任务、配置集和消息契约都必须说明自己对应哪台服务器；
  /// 引用悬空时，模块的部署位置、资源和生命周期都无从判断。
  void _validateModuleDeployments(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final deploymentIds =
        architecture.deployments.map((item) => item.id).toSet();
    void check(BlueprintObject module, String ref, String label) {
      if (ref.isEmpty || deploymentIds.contains(ref)) return;
      out.add(
        Diagnostic(
          code: 'SERVER-04',
          severity: DiagnosticSeverity.error,
          path: 'architecture.${module.kind}.${module.id}.$label',
          relatedIds: [module.id, ref],
          explanation: '模块引用了不存在的服务器：$ref。',
          suggestions: const ['把引用改到已定义的服务器，或先创建该服务器。'],
          blocking: true,
        ),
      );
    }

    List<String> refs(BlueprintObject module, String key) => [
          for (final value in (module.attributes[key] as List?) ?? const [])
            value.toString(),
        ];

    for (final data in architecture.dataDomains) {
      final ref = data.attributes['deploymentRef']?.toString();
      if (ref != null && ref.isNotEmpty) {
        check(data, ref, 'deploymentRef');
      }
      for (final ref in refs(data, 'deploymentRefs')) {
        check(data, ref, 'deploymentRefs');
      }
    }
    for (final task in architecture.tasks) {
      final ref = task.attributes['deploymentRef']?.toString();
      if (ref != null && ref.isNotEmpty) {
        check(task, ref, 'deploymentRef');
      }
      for (final ref in refs(task, 'targetDeploymentRefs')) {
        check(task, ref, 'targetDeploymentRefs');
      }
    }
    for (final configSet in architecture.configSets) {
      final ref = configSet.attributes['deploymentRef']?.toString();
      if (ref != null && ref.isNotEmpty) {
        check(configSet, ref, 'deploymentRef');
      }
      for (final ref in refs(configSet, 'deploymentRefs')) {
        check(configSet, ref, 'deploymentRefs');
      }
    }
    for (final message in architecture.messageContracts) {
      for (final key in ['producerDeploymentRefs', 'consumerDeploymentRefs']) {
        for (final ref in refs(message, key)) {
          check(message, ref, key);
        }
      }
      _validateMessageDeploymentRefs(message, architecture, out);
    }
    for (final link in architecture.links) {
      for (final key in ['sourceDeploymentRef', 'targetDeploymentRef']) {
        final ref = link.attributes[key]?.toString();
        if (ref != null && ref.isNotEmpty) {
          check(link, ref, key);
        }
      }
    }
  }

  /// 校验消息契约声明的部署是否真的承载对应生产者/消费者角色。
  ///
  /// `producerDeploymentRefs`/`consumerDeploymentRefs` 是消息跨服务器投影的
  /// 明确输入，但不能因此绕过角色放置关系。只检查“服务器存在”会允许把
  /// 消息端点指到另一台合法服务器，连接矩阵随后会展示一条不存在的调用。
  void _validateMessageDeploymentRefs(
    BlueprintObject message,
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final roleDeployments = _roleDeploymentRefs(architecture);
    final roleKey = <String, String>{
      'producerDeploymentRefs': 'producers',
      'consumerDeploymentRefs': 'consumers',
    };
    for (final entry in roleKey.entries) {
      final declared = _stringList(message.attributes[entry.key]);
      if (declared.isEmpty) continue;
      final expected = <String>{
        for (final roleRef in _stringList(message.attributes[entry.value]))
          ...?roleDeployments[roleRef],
      };
      if (expected.isEmpty) continue;
      final misplaced = [
        for (final deployment in declared)
          if (!expected.contains(deployment)) deployment,
      ];
      if (misplaced.isEmpty) continue;
      out.add(
        Diagnostic(
          code: 'SERVER-14',
          severity: DiagnosticSeverity.error,
          path: 'architecture.messageContracts.${message.id}.${entry.key}',
          relatedIds: [message.id, ...misplaced],
          explanation: '${entry.key} 指向了未承载消息端点角色的服务器：'
              '${misplaced.join('、')}。实际角色放置为 ${expected.join('、')}。',
          suggestions: const [
            '按生产者/消费者角色的实际放置修正部署引用；需要跨部署路由时新增对应放置。',
          ],
          blocking: true,
        ),
      );
    }
  }

  Map<String, Set<String>> _roleDeploymentRefs(
    ArchitectureBlueprint architecture,
  ) {
    final deployments = {
      for (final deployment in architecture.deployments) deployment.id,
    };
    final result = <String, Set<String>>{};
    final placedRoles = <String>{};
    for (final placement in architecture.placements) {
      final roleRef = placement.attributes['roleRef']?.toString();
      if (roleRef != null && roleRef.isNotEmpty) placedRoles.add(roleRef);
    }
    for (final role in architecture.roles) {
      if (placedRoles.contains(role.id)) continue;
      final legacy = role.attributes['deploymentRef']?.toString();
      if (legacy != null && deployments.contains(legacy)) {
        result.putIfAbsent(role.id, () => <String>{}).add(legacy);
      }
    }
    for (final placement in architecture.placements) {
      final roleRef = placement.attributes['roleRef']?.toString();
      final deploymentRef = placement.attributes['deploymentRef']?.toString();
      if (roleRef == null ||
          deploymentRef == null ||
          !deployments.contains(deploymentRef)) {
        continue;
      }
      result.putIfAbsent(roleRef, () => <String>{}).add(deploymentRef);
    }
    return result;
  }

  List<String> _stringList(Object? raw) => raw is List
      ? [for (final value in raw) value.toString()]
      : const <String>[];

  /// 校验热更目标与链路传输。
  ///
  /// 热更必须写明目标服务器：全部服务器或选中的服务器；目标为空、悬空
  /// 或与服务器的热更开关矛盾都属于无法执行。链路的传输必须与两端是否
  /// 同一部署一致，不能把进程内调用写成跨进程 RPC。
  void _validateServerLinks(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final deployments = {
      for (final deployment in architecture.deployments)
        deployment.id: deployment,
    };
    _validateHotUpdateTargets(architecture, deployments, out);
    for (final link in architecture.links) {
      _validateLinkEndpointAssignments(link, architecture, out);
      _validateLinkTopology(link, deployments, out);
    }
  }

  /// 显式链路部署必须是其角色端点的真实放置之一。
  ///
  /// 如果一个角色有多个放置，链路可以明确选择其中任意一台；投影不能把
  /// 一个存在但无关的服务器误画成该角色的调用端。
  void _validateLinkEndpointAssignments(
    BlueprintObject link,
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    if (link.attributes['kind']?.toString() != 'server') return;
    final roleDeployments = _roleDeploymentRefs(architecture);
    for (final side in const [
      ('sourceRef', 'sourceDeploymentRef', '来源'),
      ('targetRef', 'targetDeploymentRef', '目标'),
    ]) {
      final endpoint = link.attributes[side.$1]?.toString();
      final declared = link.attributes[side.$2]?.toString();
      if (endpoint == null || declared == null) continue;
      final expected = roleDeployments[endpoint];
      if (expected == null || expected.isEmpty || expected.contains(declared)) {
        continue;
      }
      out.add(
        Diagnostic(
          code: 'SERVER-16',
          severity: DiagnosticSeverity.error,
          path: 'architecture.links.${link.id}.${side.$2}',
          relatedIds: [link.id, endpoint, declared, ...expected],
          explanation: '链路${side.$3}端角色 $endpoint 实际放置在 '
              '${expected.join('、')}，却把调用端标为 $declared。',
          suggestions: const [
            '将链路部署引用改为角色的实际放置，或为角色新增对应放置。',
          ],
          blocking: true,
        ),
      );
    }
  }

  void _validateHotUpdateTargets(
    ArchitectureBlueprint architecture,
    Map<String, BlueprintObject> deployments,
    List<Diagnostic> out,
  ) {
    final hotTasks = architecture.tasks.where(
      (task) =>
          task.id == 'task.hot-update' ||
          task.attributes['targetScope'] != null,
    );
    for (final task in hotTasks) {
      final scope = task.attributes['targetScope']?.toString();
      final targets = [
        for (final value
            in (task.attributes['targetDeploymentRefs'] as List?) ?? const [])
          value.toString(),
      ];
      if (scope == null ||
          (scope != 'all' && scope != 'selected') ||
          targets.isEmpty) {
        out.add(
          Diagnostic(
            code: 'SERVER-06',
            severity: DiagnosticSeverity.error,
            path: 'architecture.tasks.${task.id}',
            relatedIds: [task.id, ...targets],
            explanation: '热更任务没有可执行的目标：targetScope=$scope，'
                '目标服务器 ${targets.length} 个。',
            suggestions: const [
              '声明热更范围是全部服务器还是选中服务器，并列出真实部署。',
            ],
            blocking: true,
          ),
        );
        continue;
      }
      final missing = [
        for (final ref in targets)
          if (!deployments.containsKey(ref)) ref,
      ];
      final notEnabled = [
        for (final ref in targets)
          if (deployments[ref]?.attributes['hotUpdate'] == false) ref,
      ];
      // “全部”必须覆盖所有服务器；只覆盖一部分时范围应写成 selected，
      // 否则热更执行器无法区分“用户选择跳过”与“漏写目标”。
      final uncovered = scope == 'all'
          ? [
              for (final ref in deployments.keys)
                if (!targets.contains(ref)) ref,
            ]
          : const <String>[];
      if (missing.isEmpty && notEnabled.isEmpty && uncovered.isEmpty) continue;
      final problems = <String>[
        if (missing.isNotEmpty) '不存在的服务器：${missing.join('、')}',
        if (notEnabled.isNotEmpty) '未开启热更：${notEnabled.join('、')}',
        if (uncovered.isNotEmpty) '未覆盖可热更服务器：${uncovered.join('、')}',
      ];
      out.add(
        Diagnostic(
          code: 'SERVER-06',
          severity: DiagnosticSeverity.error,
          path: 'architecture.tasks.${task.id}.targetDeploymentRefs',
          relatedIds: [task.id, ...missing, ...notEnabled, ...uncovered],
          explanation: '热更目标与服务器配置不一致：${problems.join('；')}。',
          suggestions: const [
            '热更目标只能包含真实且开启热更的服务器；全部范围必须覆盖所有开启热更的服务器。',
          ],
          blocking: true,
        ),
      );
    }
  }

  void _validateLinkTopology(
    BlueprintObject link,
    Map<String, BlueprintObject> deployments,
    List<Diagnostic> out,
  ) {
    final kind = link.attributes['kind']?.toString();
    if (kind == 'data' || kind == 'integration') return;
    final transport = link.attributes['transport']?.toString();
    if (transport == null || transport.isEmpty) {
      out.add(
        Diagnostic(
          code: 'SERVER-08',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.links.${link.id}.transport',
          relatedIds: [link.id],
          explanation: '链路没有声明传输方式；无法判断它是进程内调用、'
              'gRPC、HTTP 还是自定义 RPC。',
          suggestions: const ['为链路补上传输方式，并与两端服务器的定位一致。'],
          blocking: false,
        ),
      );
      return;
    }
    final source = link.attributes['sourceDeploymentRef']?.toString();
    final target = link.attributes['targetDeploymentRef']?.toString();
    _validateLinkDeploymentPair(
      link,
      deployments,
      kind: kind,
      transport: transport,
      source: source,
      target: target,
      out: out,
    );
    _validateLinkSecurity(
      link,
      kind: kind,
      source: source,
      target: target,
      out: out,
    );
  }

  void _validateLinkDeploymentPair(
    BlueprintObject link,
    Map<String, BlueprintObject> deployments, {
    required String? kind,
    required String transport,
    required String? source,
    required String? target,
    required List<Diagnostic> out,
  }) {
    if (source != null &&
        source.isNotEmpty &&
        target != null &&
        target.isNotEmpty) {
      final sameDeployment = source == target;
      final sameProcess = transport == '同进程调用';
      if (sameDeployment != sameProcess && kind == 'server') {
        out.add(
          Diagnostic(
            code: 'SERVER-05',
            severity: DiagnosticSeverity.error,
            path: 'architecture.links.${link.id}.transport',
            relatedIds: [link.id, source, target],
            explanation: sameDeployment
                ? '链路两端在同一服务器，却声明了跨进程传输「$transport」。'
                : '链路两端在不同服务器，却声明为同进程调用；实际调用会失败或静默回落。',
            suggestions: const ['同一部署用同进程调用，跨部署声明真实传输协议。'],
            blocking: true,
          ),
        );
      }
    }
    if (kind != 'server' || target == null || source == target) return;
    final targetDeployment = deployments[target];
    final internal = targetDeployment == null
        ? const <ServerListener>[]
        : [
            for (final listener in serverListeners(targetDeployment))
              if (listener.kind == 'internal') listener,
          ];
    if (internal.isEmpty) {
      out.add(
        Diagnostic(
          code: 'SERVER-08',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.links.${link.id}.transport',
          relatedIds: [link.id, target],
          explanation: '目标服务器 $target 没有内部监听，跨服务器链路无处落地。',
          suggestions: const ['为目标服务器添加内部监听（协议与端口）。'],
          blocking: false,
        ),
      );
      return;
    }
    final matching = [
      for (final listener in internal)
        if (listener.protocol == transport) listener,
    ];
    if (matching.isEmpty) {
      final declared = internal.map((item) => item.protocol).toSet().join('、');
      out.add(
        Diagnostic(
          code: 'SERVER-08',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.links.${link.id}.transport',
          relatedIds: [link.id, target],
          explanation: '链路传输「$transport」不是目标服务器 $target 声明的内部监听'
              '协议（$declared）；同一服务器对不同来源使用不同协议时，'
              '必须为目标服务器补上对应监听。',
          suggestions: const [
            '在目标服务器上添加对应协议的内部监听与端口。',
            '或把链路改为目标服务器已声明的协议。',
          ],
          blocking: false,
        ),
      );
      return;
    }
    final targetPort = (link.attributes['targetPort'] as num?)?.toInt();
    if (matching.length > 1) {
      final pinned = targetPort != null &&
          matching.any((listener) => listener.port == targetPort);
      if (!pinned) {
        final ports = [for (final listener in matching) listener.port]..sort();
        out.add(
          Diagnostic(
            code: 'SERVER-13',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.links.${link.id}.targetPort',
            relatedIds: [link.id, target],
            explanation: '目标服务器 $target 用「$transport」开了多个内部监听'
                '（${ports.join('、')}）；该链路'
                '${targetPort == null ? '没有声明端口' : '声明的端口 $targetPort 不在其中'}，'
                '无法确定它连到哪一个监听。',
            suggestions: const [
              '在链路协议里选定其中一个端口。',
              '或把目标服务器上同协议的监听合并为一条。',
            ],
            blocking: false,
          ),
        );
      }
      return;
    }
    if (targetPort != null &&
        targetPort > 0 &&
        targetPort != matching.single.port) {
      out.add(
        Diagnostic(
          code: 'SERVER-12',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.links.${link.id}.targetPort',
          relatedIds: [link.id, target],
          explanation: '链路声明端口 $targetPort，但目标服务器 $target 的'
              '「$transport」内部监听在 ${matching.single.port}；'
              '该链路不会连到声明的位置。',
          suggestions: const [
            '把链路端口改为监听端口。',
            '或在目标服务器上补一条该端口的内部监听。',
          ],
          blocking: false,
        ),
      );
    }
  }

  void _validateLinkSecurity(
    BlueprintObject link, {
    required String? kind,
    required String? source,
    required String? target,
    required List<Diagnostic> out,
  }) {
    final security = link.attributes['security']?.toString();
    if (kind == 'server' &&
        source != null &&
        target != null &&
        source != target &&
        (security == null || security.isEmpty)) {
      out.add(
        Diagnostic(
          code: 'SERVER-08',
          severity: DiagnosticSeverity.gap,
          path: 'architecture.links.${link.id}.security',
          relatedIds: [link.id],
          explanation: '跨服务器链路没有声明服务间验证方式。',
          suggestions: const ['声明 mTLS、服务 Token 或网络隔离。'],
          blocking: false,
        ),
      );
    }
    final exposure = link.attributes['exposure']?.toString();
    if (kind == 'client' &&
        exposure == ServerExposure.external &&
        (security == null || security.isEmpty)) {
      out.add(
        Diagnostic(
          code: 'SERVER-02',
          severity: DiagnosticSeverity.error,
          path: 'architecture.links.${link.id}.security',
          relatedIds: [link.id],
          explanation: '外部客户端链路没有访问限制。',
          suggestions: const ['为对外监听声明 TLS+鉴权、IP 白名单或 mTLS。'],
          blocking: true,
        ),
      );
    }
  }
}
