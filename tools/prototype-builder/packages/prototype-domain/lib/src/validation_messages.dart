part of 'validation.dart';

/// 消息声明、端点对与双向引用检查。
extension _MessageValidation on BlueprintValidator {
  /// 校验消息契约。
  /// 消息契约拥有业务语义、交付、顺序、幂等、deadline、重试 owner、死信和
  /// schema；链路只提供传输。缺少生产者、消费者或链路绑定时，消息无法被
  /// 生成或验收，必须显式报错而不是留空。
  void _validateMessageContracts(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final roleIds = architecture.roles.map((role) => role.id).toSet();
    final integrationIds =
        architecture.integrations.map((integration) => integration.id).toSet();
    final endpointIds = {...roleIds, ...integrationIds};
    final linkIds = architecture.links.map((link) => link.id).toSet();
    final linksById = {
      for (final link in architecture.links) link.id: link,
    };
    final objectIds =
        architecture.allObjects.map((object) => object.id).toSet();
    final placementsById = {
      for (final placement in architecture.placements)
        if (placement.kind == 'rolePlacement') placement.id: placement,
    };
    for (final contract in architecture.messageContracts) {
      if (contract.kind != 'messageContract') continue;
      List<String> stringList(String key) => [
            for (final value
                in (contract.attributes[key] as List<dynamic>?) ?? const [])
              value.toString(),
          ];
      final ownerRef = contract.attributes['ownerRef']?.toString();
      final producers = stringList('producers');
      final consumers = stringList('consumers');
      final linkRefs = stringList('linkRefs');
      final retryOwner = contract.attributes['retryOwner']?.toString();
      final retryOwnerMode = contract.attributes['retryOwnerMode']?.toString();
      final semantic = contract.attributes['semantic']?.toString();
      final delivery = contract.attributes['delivery']?.toString();
      final schemaRef = contract.attributes['schemaRef']?.toString();
      final problems = <String>[
        if (ownerRef == null || !roleIds.contains(ownerRef))
          'ownerRef=$ownerRef',
        if (producers.isEmpty) 'producers 为空',
        if (consumers.isEmpty) 'consumers 为空',
        if (linkRefs.isEmpty) 'linkRefs 为空',
      ];
      for (final ref in [...producers, ...consumers, ...linkRefs]) {
        if (!objectIds.contains(ref)) problems.add('引用不存在：$ref');
      }
      if (producers.any((ref) => !endpointIds.contains(ref)) ||
          consumers.any((ref) => !endpointIds.contains(ref))) {
        problems.add('生产者/消费者必须是角色或外部集成对象');
      }
      if (linkRefs.any((ref) => !linkIds.contains(ref))) {
        problems.add('链路绑定必须指向 link 对象');
      }
      _validateMessageRoutes(
        contract,
        producers,
        consumers,
        linkRefs,
        linksById,
        placementsById,
        out,
      );
      if (problems.isNotEmpty) {
        out.add(
          Diagnostic(
            code: 'MESSAGE-02',
            severity: DiagnosticSeverity.error,
            path: 'architecture.messageContracts.${contract.id}',
            relatedIds: [contract.id, if (ownerRef != null) ownerRef],
            explanation: '消息契约缺少可用的 owner、生产者、消费者或链路绑定：'
                '${problems.join('，')}。',
            suggestions: const [
              '为消息声明唯一语义 owner、至少一个生产者和消费者。',
              '把消息绑定到承载它的链路；链路只负责传输。',
            ],
            blocking: true,
          ),
        );
      }
      if (!isValidRetryOwner(retryOwner, [...producers, ...consumers])) {
        out.add(
          Diagnostic(
            code: 'MESSAGE-03',
            severity: DiagnosticSeverity.error,
            path: 'architecture.messageContracts.${contract.id}.retryOwner',
            relatedIds: [contract.id, if (retryOwner != null) retryOwner],
            explanation: '每条消息族必须有唯一重试 owner，且只能来自生产者、'
                '消费者或显式的 producer/consumer/none。',
            suggestions: const [
              '指定一个重试 owner；超时后进入未知结果，不自动重复非幂等命令。',
            ],
            blocking: true,
          ),
        );
      }
      if (retryOwnerMode == null) {
        out.add(
          Diagnostic(
            code: 'MESSAGE-10',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.messageContracts.${contract.id}.retryOwnerMode',
            relatedIds: [contract.id],
            explanation: '消息声明了重试 owner，但没有声明重试模式；'
                '无法区分角色重试、生产者重试、消费者重试和无人重试。',
            suggestions: const ['补 producer/consumer/role/none 模式。'],
            blocking: false,
          ),
        );
      } else if (!retryOwnerModeMatches(
        mode: retryOwnerMode,
        owner: retryOwner,
        producers: producers,
        consumers: consumers,
      )) {
        out.add(
          Diagnostic(
            code: 'MESSAGE-03',
            severity: DiagnosticSeverity.error,
            path: 'architecture.messageContracts.${contract.id}.retryOwnerMode',
            relatedIds: [
              contract.id,
              retryOwnerMode,
              if (retryOwner != null) retryOwner,
            ],
            explanation: '重试模式 $retryOwnerMode 与 owner $retryOwner 不一致；'
                '“唯一重试 owner”和“无人重试”不能同时成立。',
            suggestions: const [
              'none 配 none；producer/consumer 配对应端点；role 配真实端点角色。',
            ],
            blocking: true,
          ),
        );
      }
      if (semantic == null || !messageSemantics.contains(semantic)) {
        out.add(
          Diagnostic(
            code: 'MESSAGE-04',
            severity: DiagnosticSeverity.error,
            path: 'architecture.messageContracts.${contract.id}.semantic',
            relatedIds: [contract.id],
            explanation: '消息语义缺失或不在允许集合内：$semantic。',
            suggestions: ['使用 command/event/query/broadcast/snapshot 等语义。'],
            blocking: true,
          ),
        );
      }
      if (delivery == null || !messageDeliveries.contains(delivery)) {
        out.add(
          Diagnostic(
            code: 'MESSAGE-05',
            severity: DiagnosticSeverity.error,
            path: 'architecture.messageContracts.${contract.id}.delivery',
            relatedIds: [contract.id],
            explanation: '消息交付保证缺失或不在允许集合内：$delivery。',
            suggestions: const ['声明 at-least-once/at-most-once/exactly-once。'],
            blocking: true,
          ),
        );
      }
      if (schemaRef == null || schemaRef.isEmpty) {
        out.add(
          Diagnostic(
            code: 'MESSAGE-06',
            severity: DiagnosticSeverity.error,
            path: 'architecture.messageContracts.${contract.id}.schemaRef',
            relatedIds: [contract.id],
            explanation: '消息契约缺少 schema 引用，无法生成编解码或契约测试。',
            suggestions: const ['绑定协议/schema 对象或声明 schema 版本。'],
            blocking: true,
          ),
        );
      }
      final orderingKey = contract.attributes['orderingKey']?.toString();
      final idempotencyKey = contract.attributes['idempotencyKey']?.toString();
      final rawDeadline = contract.attributes['deadlineMs'];
      final deadlineMs = rawDeadline is num ? rawDeadline.toInt() : null;
      final needsDeadline = semantic == 'command' ||
          semantic == 'query' ||
          semantic == 'request-response';
      if (needsDeadline && (deadlineMs == null || deadlineMs <= 0)) {
        out.add(
          Diagnostic(
            code: 'MESSAGE-11',
            severity: DiagnosticSeverity.gap,
            path: 'architecture.messageContracts.${contract.id}.deadlineMs',
            relatedIds: [contract.id],
            explanation: '${semantic ?? '该语义'} 消息没有正数 deadline；'
                '超时后无法进入确定的未知结果状态。',
            suggestions: const ['声明大于 0 的 deadlineMs，或改用不需要响应的 event。'],
            blocking: false,
          ),
        );
      }
      if (semantic == 'command') {
        if (orderingKey == null || orderingKey.trim().isEmpty) {
          out.add(
            Diagnostic(
              code: 'MESSAGE-11',
              severity: DiagnosticSeverity.gap,
              path: 'architecture.messageContracts.${contract.id}.orderingKey',
              relatedIds: [contract.id],
              explanation: '命令没有声明 orderingKey；“按用户/房间有序”缺少可核对键。',
              suggestions: const ['声明 userId、roomId、worldId 等顺序键。'],
              blocking: false,
            ),
          );
        }
        if (idempotencyKey == null || idempotencyKey.trim().isEmpty) {
          out.add(
            Diagnostic(
              code: 'MESSAGE-11',
              severity: DiagnosticSeverity.gap,
              path:
                  'architecture.messageContracts.${contract.id}.idempotencyKey',
              relatedIds: [contract.id],
              explanation: '命令没有声明幂等键；重试或未知结果无法去重。',
              suggestions: const ['声明 commandId 等稳定幂等键。'],
              blocking: false,
            ),
          );
        }
        if (contract.attributes['unknownResult'] != true) {
          out.add(
            Diagnostic(
              code: 'MESSAGE-11',
              severity: DiagnosticSeverity.gap,
              path:
                  'architecture.messageContracts.${contract.id}.unknownResult',
              relatedIds: [contract.id],
              explanation: '命令没有声明 unknownResult；超时后无法区分“未执行”和“结果未知”。',
              suggestions: const ['为命令设置 unknownResult=true。'],
              blocking: false,
            ),
          );
        }
      }
      if (delivery == 'at-least-once' || delivery == 'exactly-once') {
        if (idempotencyKey == null || idempotencyKey.trim().isEmpty) {
          out.add(
            Diagnostic(
              code: 'MESSAGE-12',
              severity: DiagnosticSeverity.gap,
              path:
                  'architecture.messageContracts.${contract.id}.idempotencyKey',
              relatedIds: [contract.id],
              explanation: '$delivery 消息没有幂等键；重复投递可能重复产生副作用。',
              suggestions: const ['声明消费端幂等键，或降为 at-most-once 并接受丢失。'],
              blocking: false,
            ),
          );
        }
      }
    }
  }

  /// 校验链路声明的 `messageRefs` 与消息契约的 `linkRefs` 一致。
  ///
  /// 关系的权威方向是消息契约（`linkRefs`）；链路上的 `messageRefs` 只是
  /// 反向引用。链路一旦声明了 `messageRefs`，就必须与消息侧一致，否则同一
  /// 关系出现两个互相矛盾的来源。未声明 `messageRefs` 的链路按兼容处理。
  void _validateLinkMessageRefs(
    ArchitectureBlueprint architecture,
    List<Diagnostic> out,
  ) {
    final messages = {
      for (final contract in architecture.messageContracts)
        if (contract.kind == 'messageContract') contract.id: contract,
    };
    if (messages.isEmpty) return;
    List<String> stringList(Object? raw) => raw is List
        ? raw.whereType<String>().toList(growable: false)
        : const <String>[];
    for (final link in architecture.links) {
      if (link.kind != 'link') continue;
      final declared = stringList(link.attributes['messageRefs']);
      if (declared.isEmpty) continue;
      for (final messageRef in declared) {
        final message = messages[messageRef];
        final linked = message == null
            ? false
            : stringList(message.attributes['linkRefs']).contains(link.id);
        if (linked) continue;
        out.add(
          Diagnostic(
            code: 'MESSAGE-08',
            severity: DiagnosticSeverity.error,
            path: 'architecture.links.${link.id}.messageRefs',
            relatedIds: [link.id, messageRef],
            explanation: message == null
                ? '链路声明承载不存在的消息契约：$messageRef。'
                : '链路声明承载 $messageRef，但该消息的 linkRefs 没有指向 ${link.id}。',
            suggestions: const [
              '以消息契约的 linkRefs 为准，修正链路 messageRefs 或消息绑定。',
              '同一条消息绑定只保留一个权威来源。',
            ],
            blocking: true,
          ),
        );
      }
    }
  }

  void _validateMessageRoutes(
    BlueprintObject contract,
    List<String> producers,
    List<String> consumers,
    List<String> linkRefs,
    Map<String, BlueprintObject> linksById,
    Map<String, BlueprintObject> placementsById,
    List<Diagnostic> out,
  ) {
    final routes = <({
      String from,
      String to,
      String linkRef,
      String? fromPlacementRef,
      String? toPlacementRef,
    })>[];
    final rawRoutes = contract.attributes['linkRoutes'];
    final hasDeclaredRoutes = rawRoutes is List && rawRoutes.isNotEmpty;
    final routeProblems = <String>[];
    if (rawRoutes is List) {
      for (final raw in rawRoutes) {
        if (raw is! Map) {
          routeProblems.add('linkRoutes 含非对象条目');
          continue;
        }
        final route = Map<String, dynamic>.from(raw);
        final from = route['from']?.toString();
        final to = route['to']?.toString();
        final linkRef = route['linkRef']?.toString();
        final fromPlacementRef = route['fromPlacementRef']?.toString();
        final toPlacementRef = route['toPlacementRef']?.toString();
        if (from == null || to == null || linkRef == null) {
          routeProblems.add('linkRoutes 条目缺少 from/to/linkRef');
          continue;
        }
        routes.add((
          from: from,
          to: to,
          linkRef: linkRef,
          fromPlacementRef: fromPlacementRef,
          toPlacementRef: toPlacementRef,
        ));
      }
    }
    for (final route in routes) {
      if (!producers.contains(route.from) || !consumers.contains(route.to)) {
        routeProblems.add(
          '路由 ${route.from} → ${route.to} 不是声明的生产者/消费者端点',
        );
      }
      if (!linkRefs.contains(route.linkRef)) {
        routeProblems.add('路由链路 ${route.linkRef} 不在 linkRefs 中');
      }
      final link = linksById[route.linkRef];
      if (link != null) {
        final source = link.attributes['sourceRef']?.toString();
        final target = link.attributes['targetRef']?.toString();
        // 旧/手写链路可能没有端点字段；是否缺端点由 SERVER 规则报告，
        // 这里不把“未知方向”误判成“方向相反”。
        if (source != null &&
            target != null &&
            source.isNotEmpty &&
            target.isNotEmpty &&
            (source != route.from || target != route.to)) {
          routeProblems.add(
            '链路 ${route.linkRef} 方向是 $source → $target，'
            '与路由 ${route.from} → ${route.to} 不一致',
          );
        }
        for (final side in [
          (
            endpoint: route.from,
            placementRef: route.fromPlacementRef,
            linkPlacementRef: 'sourcePlacementRef',
            linkDeploymentRef: 'sourceDeploymentRef',
            label: '来源',
          ),
          (
            endpoint: route.to,
            placementRef: route.toPlacementRef,
            linkPlacementRef: 'targetPlacementRef',
            linkDeploymentRef: 'targetDeploymentRef',
            label: '目标',
          ),
        ]) {
          final declaredLinkPlacement =
              link.attributes[side.linkPlacementRef]?.toString();
          if (side.placementRef == null) {
            if (declaredLinkPlacement != null &&
                declaredLinkPlacement.isNotEmpty) {
              routeProblems.add(
                '路由 ${route.from} → ${route.to} 未声明链路'
                '${side.label}放置 $declaredLinkPlacement',
              );
            }
            continue;
          }
          final placement = placementsById[side.placementRef];
          if (placement == null) {
            routeProblems.add(
              '路由${side.label}放置 ${side.placementRef} 不存在',
            );
            continue;
          }
          final placementRole = placement.attributes['roleRef']?.toString();
          if (placementRole != side.endpoint) {
            routeProblems.add(
              '路由${side.label}放置 ${side.placementRef} 属于'
              '$placementRole，不属于 ${side.endpoint}',
            );
          }
          if (declaredLinkPlacement != null &&
              declaredLinkPlacement != side.placementRef) {
            routeProblems.add(
              '路由${side.label}放置 ${side.placementRef} 与链路放置'
              '$declaredLinkPlacement 不一致',
            );
          }
          final placementDeployment =
              placement.attributes['deploymentRef']?.toString();
          final linkDeployment =
              link.attributes[side.linkDeploymentRef]?.toString();
          if (placementDeployment == null ||
              placementDeployment.isEmpty ||
              linkDeployment == null ||
              linkDeployment.isEmpty) {
            routeProblems.add(
              '无法核对路由${side.label}放置 ${side.placementRef} 与链路部署',
            );
          } else if (placementDeployment != linkDeployment) {
            routeProblems.add(
              '路由${side.label}放置 ${side.placementRef} 位于部署'
              '$placementDeployment，但链路端点声明为部署$linkDeployment',
            );
          }
        }
      }
    }
    if (routes.isNotEmpty) {
      for (final producer in producers) {
        for (final consumer in consumers) {
          if (!routes.any(
            (route) => route.from == producer && route.to == consumer,
          )) {
            routeProblems.add('缺少端点对路由：$producer → $consumer');
          }
        }
      }
    } else {
      // 未声明 linkRoutes 的旧/手写契约仍可校验：每条链路必须连接一个
      // 声明的生产者与消费者，不能把无关链路当成承载路径。
      for (final linkRef in linkRefs) {
        final link = linksById[linkRef];
        if (link == null) continue;
        final source = link.attributes['sourceRef']?.toString();
        final target = link.attributes['targetRef']?.toString();
        if (source == null ||
            target == null ||
            source.isEmpty ||
            target.isEmpty) {
          continue;
        }
        if (!producers.contains(source) || !consumers.contains(target)) {
          routeProblems.add(
            '链路 $linkRef 连接 $source → $target，'
            '不是消息的生产者/消费者端点',
          );
        }
      }
    }
    if (routeProblems.isNotEmpty) {
      // 显式 linkRoutes 是生成器的强契约，方向/端点错误必须阻断；
      // 旧/手写契约没有路由字段，只保留缺口，不阻断手工创建。
      final explicit = hasDeclaredRoutes;
      out.add(
        Diagnostic(
          code: 'MESSAGE-09',
          severity:
              explicit ? DiagnosticSeverity.error : DiagnosticSeverity.gap,
          path: 'architecture.messageContracts.${contract.id}.linkRoutes',
          relatedIds: [
            contract.id,
            ...linkRefs,
            ...routes.map((route) => route.linkRef),
          ],
          explanation: '消息端点与承载链路没有形成可验证的端点对：'
              '${routeProblems.join('，')}。',
          suggestions: const [
            '为每个生产者→消费者端点对绑定一条同向链路。',
            '不要用方向相反或与端点无关的链路冒充传输路径。',
          ],
          blocking: explicit,
        ),
      );
    }
  }
}
