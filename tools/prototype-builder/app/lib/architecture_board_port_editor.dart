import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart'
    show CsvConfigModule, MongoRepositoryModule, PostgresqlRepositoryModule, RedisCacheModule;
import 'package:prototype_domain/prototype_domain.dart';

import 'workbench_input.dart';
import 'connection_options.dart';
import 'preset_input.dart';

Future<void> editBoardPortTarget(
  BuildContext context, {
  required ArchitecturePort source,
  required ServiceRuntimeLocation initialLocation,
  required void Function(
    String name,
    ServiceRuntimeLocation location,
    PortInteraction interaction,
  )
  onSave,
}) {
  var name = '';
  var location = initialLocation;
  var interaction = PortInteraction.requestResponse;
  return editBoardFields(
    context,
    '创建端口关系的目标草稿',
    (update) => [
      Text('起点 · ${source.name} · ${source.id}'),
      _requiredField('target-name', '目标职责名称', name, (value) => name = value),
      DropdownButtonFormField<ServiceRuntimeLocation>(
        key: const ValueKey('board-port-target-location'),
        initialValue: location,
        decoration: const InputDecoration(labelText: '执行位置'),
        items: [
          for (final value in ServiceRuntimeLocation.values)
            DropdownMenuItem(value: value, child: Text(value.label)),
        ],
        onChanged: (value) => update(() => location = value!),
      ),
      DropdownButtonFormField<PortInteraction>(
        key: const ValueKey('board-port-target-interaction'),
        initialValue: interaction,
        decoration: const InputDecoration(labelText: '交互'),
        items: [
          for (final value in PortInteraction.values)
            DropdownMenuItem(value: value, child: Text(value.label)),
        ],
        onChanged: (value) => update(() => interaction = value!),
      ),
      const SizedBox(height: 12),
      const Text('保存后可继续配置目标、协议和运行绑定。'),
    ],
    () => onSave(name, location, interaction),
  );
}

Future<void> editBoardPort(
  BuildContext context, {
  required String ownerRef,
  Iterable<BlueprintObject> listeners = const [],
  Iterable<BlueprintObject> protocols = const [],
  ArchitecturePort? port,
  required ValueChanged<PortEdit> onSave,
}) {
  var id = port?.id ?? '';
  var name = port?.name ?? '';
  var contract = port?.contractRef ?? '';
  var binding = port?.transportBindingRef ?? '';
  var direction = port?.direction ?? PortDirection.consume;
  final ids = <String>{};
  final repeated = <String>{for (final p in protocols) if (!ids.add(p.id)) p.id};
  final contracts = <InputOption>[
    for (final p in protocols)
      if (p.id.isNotEmpty && !repeated.contains(p.id) &&
          (OperationContract.isDeclared(p) || MessagePayloadContract.isDeclared(p)))
        (label: '${MessagePayloadContract.isDeclared(p) ? "消息" : "操作"} · ${p.name}', value: p.id),
  ];
  return editBoardFields(
    context,
    port == null ? '添加设计端口' : '配置设计端口',
    (update) => [
      if (port == null) _requiredField('id', '端口 ID', id, (value) => id = value),
      _requiredField('name', '端口名称', name, (value) => name = value),
      DropdownButtonFormField<PortDirection>(
        key: const ValueKey('board-port-direction'),
        initialValue: direction,
        decoration: const InputDecoration(labelText: '方向'),
        items: [
          for (final item in PortDirection.values)
            DropdownMenuItem(
              value: item,
              child: Text(portDirectionLabel(item)),
            ),
        ],
        onChanged: (value) => update(() => direction = value!),
      ),
      PresetInput(
        id: 'board-port-contract',
        initial: contract,
        decoration: InputDecoration(
          labelText: '契约 ID（可选）',
          helperText: contracts.isEmpty ? '还没有可选契约，可稍后关联。' : '可按名称选择当前设计的契约，也可直接填写 ID。',
          helperMaxLines: 2,
        ),
        options: [...contracts, (label: '不关联契约', value: '')],
        onChanged: (value) => contract = value,
      ),
      if (listeners.isNotEmpty)
        DropdownButtonFormField<String>(
          key: const ValueKey('board-port-binding'),
          initialValue: binding,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '监听端点（可选）'),
          items: [
            const DropdownMenuItem(value: '', child: Text('未选择监听')),
            for (final endpoint in listeners)
              DropdownMenuItem(
                value: endpoint.id,
                child: Text('${endpoint.name} · ${endpoint.id}'),
              ),
            if (binding.isNotEmpty &&
                !listeners.any((endpoint) => endpoint.id == binding))
              DropdownMenuItem(value: binding, child: Text('待核对 · $binding')),
          ],
          onChanged: (value) => update(() => binding = value!),
        )
      else
        _field('binding', '监听端点 ID（可选）', binding, (value) => binding = value),
    ],
    () {
      final next = ArchitecturePort(
        id: id.trim(),
        name: name.trim(),
        ownerRef: ownerRef,
        direction: direction,
        contractRef: contract.trim().isEmpty ? null : contract.trim(),
        transportBindingRef: binding.trim().isEmpty ? null : binding.trim(),
      );
      onSave(
        port == null
            ? AddArchitecturePort(next)
            : ConfigureArchitecturePort(next),
      );
    },
  );
}

Future<void> editBoardPortLink(
  BuildContext context, {
  required Iterable<ArchitecturePort> ports,
  required Iterable<BlueprintObject> externalComponents,
  ArchitecturePortLink? link,
  String? source,
  String? target,
  required ValueChanged<PortEdit> onSave,
}) {
  var id = link?.object.id ?? '';
  var name = link?.object.name ?? '';
  var from = source ?? link?.sourcePortRef;
  var to = target ?? link?.targetPortRef;
  var via = link?.viaRef ?? '';
  var interaction = link?.interaction ?? PortInteraction.requestResponse;
  final consumers = ports
      .where((port) => port.direction == PortDirection.consume)
      .toList();
  final providers = ports
      .where((port) => port.direction == PortDirection.provide)
      .toList();
  ArchitecturePort? selectedConsumer() =>
      consumers.where((port) => port.id == from).firstOrNull;
  bool compatible(ArchitecturePort port) {
    final contract = selectedConsumer()?.contractRef;
    return contract == null ||
        port.contractRef == null ||
        port.contractRef == contract;
  }

  return editBoardFields(
    context,
    link == null ? '添加端口关系' : '配置端口关系',
    (update) => [
      if (link == null) _requiredField('link-id', '关系 ID', id, (value) => id = value),
      _requiredField('link-name', '关系名称', name, (value) => name = value),
      _portChoice(context, 'source', '消费端口（发起方）', consumers, from, (value) {
        update(() {
          from = value;
          if (!providers.where(compatible).any((port) => port.id == to)) {
            to = null;
          }
        });
      }),
      _portChoice(
        context,
        'target',
        '提供端口',
        providers.where(compatible),
        to,
        (value) => update(() => to = value),
      ),
      DropdownButtonFormField<PortInteraction>(
        key: const ValueKey('board-port-interaction'),
        initialValue: interaction,
        decoration: const InputDecoration(labelText: '交互'),
        items: [
          for (final item in PortInteraction.values)
            DropdownMenuItem(value: item, child: Text(item.label)),
        ],
        onChanged: (value) => update(() => interaction = value!),
      ),
      if (externalComponents.isNotEmpty || via.isNotEmpty)
        DropdownButtonFormField<String>(
          key: const ValueKey('board-port-link-via'),
          initialValue: via,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '外部中介（可选）'),
          items: [
            const DropdownMenuItem(value: '', child: Text('直连')),
            for (final item in externalComponents)
              DropdownMenuItem(
                value: item.id,
                child: Text(
                  '${item.name} · ${item.id}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            if (via.isNotEmpty &&
                !externalComponents.any((item) => item.id == via))
              DropdownMenuItem(value: via, child: Text('待核对 · $via')),
          ],
          onChanged: (value) => update(() => via = value!),
        ),
      const SizedBox(height: 12),
      const Text('关系会保存为设计草稿。运行需要绑定协议和实现。'),
    ],
    () {
      if (from == null || to == null) {
        throw const FormatException('请选择消费端口和提供端口。');
      }
      onSave(
        SaveArchitecturePortLink(
          id.trim(),
          name: name.trim(),
          sourcePortRef: from!,
          targetPortRef: to!,
          interaction: interaction,
          viaRef: via.isEmpty ? null : via,
          replace: link != null,
        ),
      );
    },
  );
}

String portDirectionLabel(PortDirection direction) =>
    direction == PortDirection.consume ? '消费端口' : '提供端口';

Future<void> editBoardReplicaGroup(
  BuildContext context, {
  required String process,
  StatelessReplicaGroup? previous,
  required ValueChanged<StatelessReplicaGroup> onSave,
}) {
  var id = previous?.id ?? '';
  var name = previous?.name ?? '';
  var members = previous?.members.join('\n') ?? '';
  var weights = previous?.memberWeights.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n') ?? '';
  var routing = previous?.routing ?? StatelessReplicaRouting.staticDirectory;
  return editBoardFields(
    context,
    '无状态副本组',
    (update) => [
      if (previous == null)
        _field('replica-id', '组 ID', id, (value) => id = value),
      _field('replica-name', '组名称', name, (value) => name = value),
      DropdownButtonFormField<StatelessReplicaRouting>(
        key: const ValueKey('board-replica-routing'),
        initialValue: routing,
        decoration: const InputDecoration(labelText: '成员来源'),
        items: [
          for (final value in StatelessReplicaRouting.values)
            DropdownMenuItem(value: value, child: Text(value.label)),
        ],
        onChanged: (value) => update(() => routing = value!),
      ),
      TextFormField(
        key: const ValueKey('board-replica-members'),
        initialValue: members,
        minLines: 2,
        maxLines: 5,
        decoration: const InputDecoration(labelText: '成员 ID，每行一个'),
        onChanged: (value) => members = value,
      ),
      TextFormField(
        key: const ValueKey('board-replica-weights'),
        initialValue: weights,
        minLines: 2,
        maxLines: 5,
        decoration: const InputDecoration(labelText: '成员权重，成员 ID=0 至 100，每行一项'),
        onChanged: (value) => weights = value,
      ),
      const Text('权重留空时按成员顺序轮询，权重为 0 的成员不参与调度。接收职责需独占进程。'),
    ],
    () => onSave(StatelessReplicaGroup(
      id.trim(),
      name.trim(),
      process,
      members.split('\n').map((value) => value.trim()).where((value) => value.isNotEmpty),
      routing: routing,
      memberWeights: _replicaWeights(weights),
    )),
  );
}

Map<String, int> _replicaWeights(String input) {
  final result = <String, int>{};
  for (final line in input.split('\n').map((line) => line.trim())) {
    if (line.isEmpty) continue;
    final fields = line.split('=').map((value) => value.trim()).toList();
    final weight = fields.length == 2 ? int.tryParse(fields[1]) : null;
    if (weight == null || result.containsKey(fields.first)) {
      throw const FormatException('成员权重每行填写一次，格式为成员 ID=整数。');
    }
    result[fields.first] = weight;
  }
  return result;
}

Future<void> editBoardPortRequest(
  BuildContext context,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave, {
  Iterable<BlueprintObject> nacosNodes = const [],
  Iterable<BlueprintObject> leaseNodes = const [],
  Iterable<BlueprintObject> stateDomains = const [],
}) {
  var enabled = link.requestBinding != null;
  var deadline = (link.requestBinding?.deadlineMillis ?? 1500).toString();
  final route = link.requestBinding?.direct;
  final hasIntermediary = link.viaRef != null;
  var transport =
      link.requestBinding?.transport ??
      (hasIntermediary
          ? ServiceCallTransport.kafka
          : ServiceCallTransport.inProcess);
  var execution =
      link.requestBinding?.execution ?? PortRequestExecution.asynchronous;
  var routing = link.requestBinding?.routing ?? PortRequestRouting.fixed;
  var discovery = link.requestBinding?.discoveryRef ?? '';
  var stateDomain = link.requestBinding?.stateOwner?.domainRef ?? '';
  var discoverKafka = link.requestBinding?.discoverTarget ?? false;
  var retryKafka = link.requestBinding?.retryReadOnly ?? false;
  var returnDirectly = link.requestBinding?.returnsDirectly ?? false;
  var stateOperation =
      link.requestBinding?.stateOwner?.operation ?? PortStateOperation.commit;
  final stateChoices = {for (final domain in stateDomains) domain.id: domain.name};
  if (stateDomain.isNotEmpty) {
    stateChoices.putIfAbsent(stateDomain, () => '失效状态域');
  }
  final previousRetry = link.requestBinding?.readRetry;
  var retryEnabled = previousRetry != null;
  final retryFields = {
    'maxAttempts': '2',
    'attemptTimeoutMillis': '500',
    'initialBackoffMillis': '50',
    'maxBackoffMillis': '250',
    'jitterPercent': '20',
    if (previousRetry != null)
      for (final value in previousRetry.toJson().entries)
        value.key: value.value.toString(),
  };
  final existingGovernance = link.requestBinding?.governance;
  final governanceFields = {
    'maxInFlight': existingGovernance?.maxInFlight?.toString() ?? '',
    'perSecond': existingGovernance?.rate?.perSecond.toString() ?? '',
    'burst': existingGovernance?.rate?.burst.toString() ?? '',
    'failureThreshold':
        existingGovernance?.circuit?.failureThreshold.toString() ?? '',
    'openMillis': existingGovernance?.circuit?.openMillis.toString() ?? '',
  };
  final directories = {
    PortRequestRouting.nacosDirectory: {for (final node in nacosNodes) node.id: node.name},
    PortRequestRouting.leaseDirectory: {for (final node in leaseNodes) node.id: node.name},
  };
  if (discovery.isNotEmpty) {
    directories[routing]?.putIfAbsent(discovery, () => '失效节点');
  }
  var path = link.requestBinding?.http?.path ?? '';
  var channel = link.requestBinding?.frame?.channel ?? '';
  var service = link.requestBinding?.grpc?.service ?? '';
  var method = link.requestBinding?.grpc?.method ?? '';
  var port = route?.port.toString() ?? '';
  var outbound = route?.outboundMaterial ?? '';
  var inbound = route?.inboundMaterial ?? '';
  var listen = route?.transport.encrypted == true ? route!.listenAddress : '';
  var destination = route?.transport.encrypted == true
      ? route!.destination
      : '';
  return editBoardFields(
    context,
    '请求绑定',
    (update) => [
      SwitchListTile(
        key: const ValueKey('board-request-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用请求绑定'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled) ...[
        DropdownButtonFormField<ServiceCallTransport>(
          key: const ValueKey('board-request-transport'),
          initialValue: transport,
          decoration: const InputDecoration(labelText: '传输'),
          items: [
            if (!hasIntermediary) ...const [
              DropdownMenuItem(
                value: ServiceCallTransport.inProcess,
                child: Text('同进程'),
              ),
              DropdownMenuItem(
                value: ServiceCallTransport.http,
                child: Text('回环 HTTP POST'),
              ),
              DropdownMenuItem(
                value: ServiceCallTransport.https,
                child: Text('HTTPS POST'),
              ),
              DropdownMenuItem(
                value: ServiceCallTransport.grpc,
                child: Text('gRPC h2c'),
              ),
              DropdownMenuItem(
                value: ServiceCallTransport.grpcTls,
                child: Text('gRPC TLS'),
              ),
              DropdownMenuItem(
                value: ServiceCallTransport.tcp,
                child: Text('回环 TCP'),
              ),
              DropdownMenuItem(
                value: ServiceCallTransport.websocket,
                child: Text('回环 WebSocket'),
              ),
            ],
            const DropdownMenuItem(
              value: ServiceCallTransport.kafka,
              child: Text('Kafka RPC'),
            ),
          ],
          onChanged: (value) => update(() => transport = value!),
        ),
        DropdownButtonFormField<PortRequestExecution>(
          key: const ValueKey('board-request-execution'),
          initialValue: execution,
          decoration: const InputDecoration(labelText: '执行方式'),
          items: [
            for (final mode in PortRequestExecution.values)
              DropdownMenuItem(value: mode, child: Text(mode.label)),
          ],
          onChanged: (value) => update(() => execution = value!),
        ),
        if (execution == PortRequestExecution.synchronous)
          const Text('同步等待当前可装配到两个纯本地职责的同进程调用。'),
        if (stateDomain.isNotEmpty ||
            (stateChoices.isNotEmpty &&
                (transport == ServiceCallTransport.inProcess ||
                    transport == ServiceCallTransport.kafka) &&
                execution == PortRequestExecution.asynchronous))
          DropdownButtonFormField<String>(
            key: const ValueKey('board-request-state-domain'),
            initialValue: stateDomain,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '目标权威状态域'),
            items: [
              const DropdownMenuItem(value: '', child: Text('普通调用')),
              for (final domain in stateChoices.entries)
                DropdownMenuItem(value: domain.key, child: Text('${domain.value} · ${domain.key}')),
            ],
            onChanged: (value) => update(() => stateDomain = value!),
          ),
        if (stateDomain.isNotEmpty)
          DropdownButtonFormField<PortStateOperation>(
            key: const ValueKey('board-request-state-operation'),
            initialValue: stateOperation,
            decoration: const InputDecoration(labelText: '权威状态操作'),
            items: [
              for (final value in PortStateOperation.values)
                DropdownMenuItem(value: value, child: Text(value.label)),
            ],
            onChanged: (value) => update(() => stateOperation = value!),
          ),
        if (transport == ServiceCallTransport.tcp &&
            execution == PortRequestExecution.asynchronous) ...[
          DropdownButtonFormField<PortRequestRouting>(
            key: const ValueKey('board-request-routing'),
            initialValue: routing,
            decoration: const InputDecoration(labelText: '调用目标来源'),
            items: [
              const DropdownMenuItem(value: PortRequestRouting.fixed, child: Text('固定直连')),
              const DropdownMenuItem(value: PortRequestRouting.staticDirectory, child: Text('从静态目录查找目标')),
              if (directories[PortRequestRouting.nacosDirectory]!.isNotEmpty ||
                  routing == PortRequestRouting.nacosDirectory)
                const DropdownMenuItem(value: PortRequestRouting.nacosDirectory, child: Text('从 Nacos 目录查找目标')),
              if (directories[PortRequestRouting.leaseDirectory]!.isNotEmpty ||
                  routing == PortRequestRouting.leaseDirectory)
                const DropdownMenuItem(value: PortRequestRouting.leaseDirectory, child: Text('从自定义租约目录查找目标')),
            ],
            onChanged: (value) => update(() {
              routing = value!;
              if (directories[routing]?.containsKey(discovery) != true) discovery = '';
            }),
          ),
          if (directories[routing] case final nodes?)
            DropdownButtonFormField<String>(
              key: ValueKey(('board-request-discovery-node', routing)),
              initialValue: discovery,
              isExpanded: true,
              decoration: pendingInput(context,
                const InputDecoration(labelText: '目录节点'),
                pending: discovery.isEmpty, choice: true,
              ),
              items: [
                const DropdownMenuItem(value: '', child: Text('请选择节点')),
                for (final node in nodes.entries)
                  DropdownMenuItem(value: node.key, child: Text('${node.value} · ${node.key}')),
              ],
              onChanged: (value) => update(() => discovery = value!),
            ),
        ],
        _field(
          'request-deadline',
          '关系期限（毫秒）',
          deadline,
          (value) => deadline = value,
        ),
        if ((transport == ServiceCallTransport.tcp &&
                execution == PortRequestExecution.asynchronous) ||
            governanceFields.values.any((value) => value.isNotEmpty)) ...[
          const Text('发起进程的关系治理（异步 TCP，可选）'),
          for (final (key, label) in const [
            ('maxInFlight', '关系实际在途上限'),
            ('perSecond', '限流每秒速率'),
            ('burst', '限流突发容量'),
            ('failureThreshold', '熔断传输故障阈值'),
            ('openMillis', '熔断开放时间（毫秒）'),
          ])
            _field(
              'request-governance-$key',
              label,
              governanceFields[key]!,
              (value) => governanceFields[key] = value.trim(),
            ),
        ],
        if (retryEnabled ||
            (transport == ServiceCallTransport.tcp &&
                execution == PortRequestExecution.asynchronous &&
                (routing == PortRequestRouting.fixed ||
                    routing == PortRequestRouting.staticDirectory)))
          SwitchListTile(
            key: const ValueKey('board-request-read-retry'),
            contentPadding: EdgeInsets.zero,
            title: const Text('启用发起方只读重试'),
            value: retryEnabled,
            onChanged: (value) => update(() => retryEnabled = value),
          ),
        if (retryEnabled)
          for (final (key, label) in const [
            ('maxAttempts', '总尝试数，含首次'),
            ('attemptTimeoutMillis', '单次尝试期限（毫秒）'),
            ('initialBackoffMillis', '初始退避（毫秒）'),
            ('maxBackoffMillis', '最大退避（毫秒）'),
            ('jitterPercent', '退避向下抖动（%）'),
          ])
            _field(
              'request-read-retry-$key',
              label,
              retryFields[key]!,
              (value) => retryFields[key] = value.trim(),
            ),
        if (transport.direct) ...[
          if (transport.httpFamily)
            _field('request-path', '固定路径', path, (value) => path = value)
          else if (transport.frameFamily)
            _field(
              'request-channel',
              '固定帧通道',
              channel,
              (value) => channel = value,
            )
          else ...[
            _field(
              'request-service',
              'gRPC 服务全名',
              service,
              (value) => service = value,
            ),
            _field(
              'request-method',
              'gRPC 一元方法',
              method,
              (value) => method = value,
            ),
          ],
          _field('request-port', '接收端端口', port, (value) => port = value),
          if (transport.encrypted) ...[
            _field(
              'request-listen',
              '接收端监听地址',
              listen,
              (value) => listen = value,
            ),
            _field(
              'request-destination',
              '证书覆盖的调用目标',
              destination,
              (value) => destination = value,
            ),
          ],
          _field(
            'request-outbound',
            '发送方材料别名（可选）',
            outbound,
            (value) => outbound = value,
          ),
          _field(
            'request-inbound',
            '接收方材料别名（可选）',
            inbound,
            (value) => inbound = value,
          ),
          Text(
            transport.encrypted
                ? 'TLS 直连需要不同进程。部署提供接收端身份、调用方信任证书及签名材料。'
                : '明文直连需要同机不同进程。材料内容由部署提供。',
          ),
        ],
        if (transport == ServiceCallTransport.kafka) ...[
          const Text('Kafka RPC 需要两个独立进程。在「配置端口关系」中选择 Kafka 中介节点。'),
          SwitchListTile(
            key: const ValueKey('board-request-kafka-discovery'),
            contentPadding: EdgeInsets.zero,
            title: const Text('通过 Nacos 发现 Kafka 请求目标'),
            value: discoverKafka,
            onChanged: (value) => update(() => discoverKafka = value),
          ),
          SwitchListTile(
            key: const ValueKey('board-request-kafka-read-retry'),
            contentPadding: EdgeInsets.zero,
            title: const Text('启用有界只读重试'),
            subtitle: const Text(ServiceCallLink.readRetryDescription),
            value: retryKafka,
            onChanged: (value) => update(() => retryKafka = value),
          ),
        ],
        if (transport.httpFamily)
          SwitchListTile(
            key: const ValueKey('board-request-http-terminal'),
            contentPadding: EdgeInsets.zero,
            title: const Text(ServiceCallLink.returnDirectlyLabel),
            subtitle: const Text(ServiceCallLink.returnDirectlyDescription),
            value: returnDirectly,
            onChanged: (value) => update(() => returnDirectly = value),
          ),
      ],
      const Text('两端需要引用同一操作契约，期限与原请求取较早值。'),
    ],
    () {
      final milliseconds = int.tryParse(deadline.trim());
      if (enabled && milliseconds == null) {
        throw const FormatException('请输入整数毫秒期限。');
      }
      Map<String, Object>? route;
      if (enabled && transport.direct) {
        final portNumber = int.tryParse(port.trim());
        if (portNumber == null) {
          throw const FormatException('请输入整数接收端端口。');
        }
        route = {
          if (transport.httpFamily) 'path': path.trim(),
          if (transport.frameFamily) 'channel': channel.trim(),
          if (transport.grpcFamily) ...{
            'service': service.trim(),
            'method': method.trim(),
          },
          'port': portNumber,
          if (transport.encrypted) ...{
            'listenAddress': listen.trim(),
            'destination': destination.trim(),
          },
          if (outbound.trim().isNotEmpty) 'outboundMaterial': outbound.trim(),
          if (inbound.trim().isNotEmpty) 'inboundMaterial': inbound.trim(),
        };
      }
      final selectedRouting = transport == ServiceCallTransport.tcp &&
          execution == PortRequestExecution.asynchronous
          ? routing : PortRequestRouting.fixed;
      final governance = _requestGovernance(governanceFields);
      onSave(
        ConfigurePortRequest(
          link.object.id,
          enabled
              ? PortRequestBinding.fromJson({
                  'transport': transport.name,
                  'execution': execution.wireName,
                  'deadlineMillis': milliseconds!,
                  if (transport == ServiceCallTransport.kafka && discoverKafka)
                    'discoverTarget': true,
                  if (transport == ServiceCallTransport.kafka && retryKafka)
                    'retryReadOnly': true,
                  if (transport.httpFamily && returnDirectly)
                    ServiceCallLink.returnDirectlyField: true,
                  if (selectedRouting != PortRequestRouting.fixed)
                    'routing': selectedRouting.name,
                  if (directories.containsKey(selectedRouting))
                    'discoveryRef': discovery,
                  'governance': ?governance,
                  if (retryEnabled)
                    'readRetry': retryFields.map(
                      (key, value) => MapEntry(key, int.tryParse(value)),
                    ),
                  if (stateDomain.isNotEmpty)
                    'stateOwner': {
                      'domainRef': stateDomain,
                      'operation': stateOperation.name,
                    },
                  'route': ?route,
                })
              : null,
        ),
      );
    },
  );
}

Map<String, Object?>? _requestGovernance(Map<String, String> values) {
  Map<String, int?> section(List<String> keys) => {
        for (final key in keys)
          if (values[key]!.isNotEmpty) key: int.tryParse(values[key]!),
      };
  final rate = section(['perSecond', 'burst']);
  final circuit = section(['failureThreshold', 'openMillis']);
  final selected = <String, Object?>{
    ...section(['maxInFlight']),
    if (rate.isNotEmpty) 'rate': rate,
    if (circuit.isNotEmpty) 'circuit': circuit,
  };
  return selected.isEmpty ? null : selected;
}

Future<void> editBoardPortIngress(
  BuildContext context,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  const binding = PortIngressBinding.listener;
  var enabled = link.ingressBinding == binding;
  var http = link.ingressHttp != null;
  var method = link.ingressHttp?.method ?? 'GET';
  var path = link.ingressHttp?.path ?? '';
  return editBoardFields(
    context,
    '客户端入口绑定',
    (update) => [
      SwitchListTile(
        key: const ValueKey('board-ingress-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用监听入口'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled)
        SwitchListTile(
          key: const ValueKey('board-ingress-http'),
          contentPadding: EdgeInsets.zero,
          title: const Text('指定 HTTP 方法和路径'),
          value: http,
          onChanged: (value) => update(() => http = value),
        ),
      if (enabled && http) ...[
        DropdownButtonFormField<String>(
          key: const ValueKey('board-http-method'),
          initialValue: method,
          decoration: const InputDecoration(labelText: 'HTTP 方法'),
          items: [for (final value in ['GET', 'POST'])
              DropdownMenuItem(value: value, child: Text(value))],
          onChanged: (value) => method = value ?? method,
        ),
        _field('http-ingress-path', '固定路径', path, (value) => path = value),
      ],
      const Text('在提供端口选择监听。两端引用同一只读操作契约，并沿用职责认证和期限。'),
    ],
    () => onSave(ConfigurePortIngress(link.object.id, enabled ? binding : null,
        http: enabled && http ? PortHttpIngressRoute(method, path.trim()) : null)),
  );
}

Future<void> editBoardPortObservation(
  BuildContext context,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  var enabled = link.observationBinding != null;
  var port = (link.observationBinding?.port ?? 0).toString();
  return editBoardFields(
    context,
    '指标观察绑定',
    (update) => [
      SwitchListTile(
        key: const ValueKey('board-observation-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用 Prometheus 读取'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled)
        _field('observation-port', '回环端口（0 为系统分配）', port,
          (value) => port = value),
      const Text('观察端使用工程外凭据读取所属指标模块的 /metrics。'),
    ],
    () {
      final number = int.tryParse(port);
      if (enabled && number == null) {
        throw const FormatException('观察监听端口需要 0–65535。');
      }
      onSave(ConfigurePortObservation(
        link.object.id, enabled ? PortObservationBinding(number!) : null,
      ));
    },
  );
}

Future<void> editBoardPortLogExport(
  BuildContext context,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  final previous = link.logExportBinding;
  var enabled = previous != null;
  var topic = previous?.topic ?? '';
  var capacity = (previous?.queueCapacity ?? 128).toString();
  var delivery = (previous?.deliveryTimeoutMillis ?? 2000).toString();
  var close = (previous?.closeTimeoutMillis ?? 5000).toString();
  return editBoardFields(
    context,
    'Kafka 日志出口',
    (update) => [
      SwitchListTile(
        key: const ValueKey('board-log-export-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用日志发送'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled) ...[
        _field('log-export-topic', 'Kafka 主题', topic, (value) => topic = value),
        _field('log-export-capacity', '发送队列容量（条）', capacity,
          (value) => capacity = value),
        _field('log-export-delivery', '发送期限（毫秒）', delivery,
          (value) => delivery = value),
        _field('log-export-close', '关闭期限（毫秒）', close,
          (value) => close = value),
      ],
      const Text('主题及发送权限由部署提供。日志先经过所属模块的安全管线。'),
    ],
    () => onSave(ConfigurePortLogExport(
      link.object.id,
      enabled ? PortLogExportBinding(
        topic: topic.trim(),
        queueCapacity: int.tryParse(capacity) ?? 0,
        deliveryTimeoutMillis: int.tryParse(delivery) ?? 0,
        closeTimeoutMillis: int.tryParse(close) ?? 0,
      ) : null,
    )),
  );
}

Future<void> editBoardPortLogCollection(
  BuildContext context,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  final previous = link.logCollectionBinding;
  var enabled = previous != null;
  var topic = previous?.topic ?? '';
  var group = previous?.group ?? '';
  var batch = (previous?.batchSize ?? 16).toString();
  return editBoardFields(
    context,
    'Kafka 日志采集',
    (update) => [
      SwitchListTile(
        key: const ValueKey('board-log-collection-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用日志采集'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled) ...[
        _field('log-collection-topic', 'Kafka 主题', topic, (value) => topic = value),
        _field('log-collection-group', '消费组', group, (value) => group = value),
        _field('log-collection-batch', '每批上限（条）', batch, (value) => batch = value),
      ],
    ],
    () => onSave(ConfigurePortLogCollection(
      link.object.id,
      enabled ? PortLogCollectionBinding(
        topic: topic.trim(), group: group.trim(), batchSize: int.tryParse(batch) ?? 0,
      ) : null,
    )),
  );
}

Future<void> editBoardPortLogStorage(
  BuildContext context,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  final previous = link.logStorageBinding;
  var enabled = previous != null;
  var endpoint = previous?.endpoint ?? '';
  var database = previous?.database ?? '';
  var table = previous?.table ?? '';
  var timeout = (previous?.writeTimeoutMillis ?? 3000).toString();
  return editBoardFields(
    context,
    'ClickHouse 日志存储',
    (update) => [
      SwitchListTile(
        key: const ValueKey('board-log-storage-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用日志存储'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled) ...[
        _field('log-storage-endpoint', '服务地址（含端口）', endpoint, (value) => endpoint = value),
        _field('log-storage-database', '数据库', database, (value) => database = value),
        _field('log-storage-table', '日志表', table, (value) => table = value),
        _field('log-storage-timeout', '写入期限（毫秒）', timeout, (value) => timeout = value),
        const Text('部署时提供预建表和凭据文件。确认写入后提交 Kafka 偏移。'),
      ],
    ],
    () => onSave(ConfigurePortLogStorage(
      link.object.id,
      enabled ? PortLogStorageBinding(
        endpoint: endpoint.trim(), database: database.trim(), table: table.trim(),
        writeTimeoutMillis: int.tryParse(timeout) ?? 0,
      ) : null,
    )),
  );
}

Future<void> editBoardPortLogArchive(
  BuildContext context,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  final previous = link.logArchiveBinding;
  var enabled = previous != null;
  var nameNode = previous?.nameNode ?? '';
  var dataNodes = previous?.dataNodes.join(', ') ?? '';
  var directory = previous?.directory ?? '';
  var timeout = (previous?.writeTimeoutMillis ?? 5000).toString();
  return editBoardFields(
    context,
    'Hadoop 日志归档',
    (update) => [
      SwitchListTile(
        key: const ValueKey('board-log-archive-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用日志归档'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled) ...[
        _field('log-archive-name-node', 'NameNode HTTPS 地址（含端口）', nameNode, (value) => nameNode = value),
        _field('log-archive-data-nodes', 'DataNode 主机及端口（逗号分隔）', dataNodes, (value) => dataNodes = value),
        _field('log-archive-directory', '预建归档目录', directory, (value) => directory = value),
        _field('log-archive-timeout', '确认期限（毫秒）', timeout, (value) => timeout = value),
        const Text('运行时由部署提供 HDFS 委托令牌与信任证书。'),
      ],
    ],
    () => onSave(ConfigurePortLogArchive(
      link.object.id,
      enabled ? PortLogArchiveBinding(
        nameNode: nameNode.trim(), dataNodes: dataNodes.split(',').map((value) => value.trim()),
        directory: directory.trim(), writeTimeoutMillis: int.tryParse(timeout) ?? 0,
      ) : null,
    )),
  );
}

Future<void> editBoardPortLogQuery(
  BuildContext context,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  final previous = link.logQueryBinding;
  var enabled = previous != null;
  var subjects = previous?.subjects.join(', ') ?? '';
  var page = (previous?.maxPageSize ?? 16).toString();
  var deadline = (previous?.deadlineMillis ?? 1500).toString();
  var inFlight = (previous?.maxInFlight ?? 2).toString();
  return editBoardFields(
    context,
    '已采集日志读取',
    (update) => [
      SwitchListTile(
        key: const ValueKey('board-log-query-enabled'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用日志读取'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled) ...[
        _field('log-query-subjects', '授权主体（逗号分隔）', subjects, (value) => subjects = value),
        _field('log-query-page', '最大页长（条）', page, (value) => page = value),
        _field('log-query-deadline', '查询期限（毫秒）', deadline, (value) => deadline = value),
        _field('log-query-in-flight', '同时执行上限', inFlight, (value) => inFlight = value),
        const Text('提供端口选择所属职责的 TLS TCP 监听。部署提供独立只读材料。'),
      ],
    ],
    () => onSave(ConfigurePortLogQuery(link.object.id, enabled ? PortLogQueryBinding(
      subjects: subjects.split(',').map((value) => value.trim()),
      maxPageSize: int.tryParse(page) ?? 0, deadlineMillis: int.tryParse(deadline) ?? 0,
      maxInFlight: int.tryParse(inFlight) ?? 0,
    ) : null)),
  );
}

Future<void> editBoardPortResource(
  BuildContext context,
  BlueprintDocument blueprint,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  final source = blueprint.architecture.ports
      .where((port) => port.id == link.sourcePortRef)
      .firstOrNull;
  final module = blueprint.architecture.moduleInstances
      .where((module) => module.id == source?.ownerRef).firstOrNull;
  final binding = link.resourceBinding ?? switch (module) {
    final module? when module.isClickHouseView => PortResourceBinding.clickHouseView,
    final module? when module.definitionRef == CsvConfigModule.definitionRef &&
        module.providerRef == CsvConfigModule.reloadProviderRef => PortResourceBinding.nacosCsvSnapshot,
    final module? when module.isNacosDiscovery => PortResourceBinding.nacosPublication,
    final module? when RedisCacheModule.matches(module.definitionRef, module.providerRef) =>
      PortResourceBinding.redisCacheBackend,
    final module? when PostgresqlRepositoryModule.matches(module.definitionRef, module.providerRef) =>
      PortResourceBinding.postgresqlRepositoryBackend,
    final module? when MongoRepositoryModule.matches(module.definitionRef, module.providerRef) =>
      PortResourceBinding.mongoRepositoryBackend,
    _ => PortResourceBinding.localCache,
  };
  if (binding == PortResourceBinding.clickHouseView) {
    return _editClickHouseView(context, link, onSave);
  }
  if (binding == PortResourceBinding.nacosCsvSnapshot) {
    return _editNacosCsvSnapshot(context, link, onSave);
  }
  final (key, guidance) = switch (binding) {
    PortResourceBinding.localCache => ('local-cache', '从职责消费端口连接到该职责的本地缓存实例。两端使用内置缓存接口。'),
    PortResourceBinding.nacosPublication => ('nacos-publication', '从发现模块连接到外部 Nacos 节点。部署材料的地址和命名空间须与所选节点一致。'),
    PortResourceBinding.redisCacheBackend => ('redis-cache', '从 Redis 缓存模块的消费端口连接到外部 Redis 节点的提供端口。'),
    PortResourceBinding.postgresqlRepositoryBackend => ('postgresql-repository', '从 Repository 模块的消费端口连接到外部 PostgreSQL 节点的提供端口。'),
    PortResourceBinding.mongoRepositoryBackend => ('mongo-repository', '从 Repository 模块的消费端口连接到外部 MongoDB 节点的提供端口。'),
    PortResourceBinding.clickHouseView => throw StateError('ClickHouse view has dedicated fields'),
    PortResourceBinding.nacosCsvSnapshot => throw StateError('Nacos CSV source has dedicated fields'),
  };
  var enabled = link.resourceBinding == binding;
  var table = link.postgresqlTable ?? '';
  return editBoardFields(
    context,
    '资源访问绑定',
    (update) => [
      SwitchListTile(
        key: ValueKey('board-resource-$key:${link.object.id}'),
        contentPadding: EdgeInsets.zero,
        title: Text(binding.label),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      Text(guidance),
      if (enabled && binding == PortResourceBinding.postgresqlRepositoryBackend)
        _field('postgresql-resource-table:${link.object.id}',
          '表名（留空采用节点配置）', table, (value) => table = value),
    ],
    () {
      final selected = table.trim();
      onSave(ConfigurePortResource(
        link.object.id,
        enabled ? binding : null,
        postgresqlTable: enabled && selected.isNotEmpty ? selected : null,
      ));
    },
  );
}

Future<void> _editClickHouseView(
  BuildContext context, ArchitecturePortLink link, ValueChanged<PortEdit> onSave,
) {
  final current = link.clickHouseView;
  var enabled = current != null;
  var keyType = current?.keyType ?? 'String';
  final fields = {
    'endpoint': current?.endpoint ?? '',
    'database': current?.database ?? '',
    'name': current?.name ?? '',
    'columns': current?.columns.join(', ') ?? '',
    'keyColumn': current?.keyColumn ?? '',
    'rowLimit': (current?.rowLimit ?? 32).toString(),
    'timeoutMillis': (current?.timeoutMillis ?? 1500).toString(),
    'maxInFlight': (current?.maxInFlight ?? 2).toString(),
  };
  const labels = {
    'endpoint': 'ClickHouse 地址（含端口）',
    'database': '数据库',
    'name': '已部署的视图名称',
    'columns': '投影列（逗号分隔）',
    'keyColumn': '等值匹配列',
    'rowLimit': '最大返回行数',
    'timeoutMillis': '查询期限（毫秒）',
    'maxInFlight': '在途查询上限',
  };
  final id = link.object.id;
  return editBoardFields(context, 'ClickHouse 只读视图', (update) => [
    SwitchListTile(
      key: ValueKey('board-resource-clickhouse-view:$id'),
      contentPadding: EdgeInsets.zero,
      title: const Text('启用只读视图查询'),
      value: enabled,
      onChanged: (value) => update(() => enabled = value),
    ),
    if (enabled) ...[
      for (final field in labels.entries)
        _field('clickhouse-view-${field.key}:$id', field.value, fields[field.key]!,
            (value) => fields[field.key] = value),
      DropdownButtonFormField<String>(
        key: ValueKey('clickhouse-view-keyType:$id'),
        initialValue: keyType,
        decoration: const InputDecoration(labelText: '匹配列类型'),
        items: const [
          DropdownMenuItem(value: 'String', child: Text('String')),
          DropdownMenuItem(value: 'UInt64', child: Text('UInt64')),
        ],
        onChanged: (value) => update(() => keyType = value!),
      ),
    ],
  ], () {
    String field(String name) => fields[name]!.trim();
    int number(String name) => int.tryParse(field(name)) ?? 0;
    onSave(ConfigurePortResource(id, enabled ? PortResourceBinding.clickHouseView : null,
      clickHouseView: enabled ? ClickHouseViewSelection(
        endpoint: field('endpoint'), database: field('database'), name: field('name'),
        columns: field('columns').split(',').map((value) => value.trim()),
        keyColumn: field('keyColumn'), keyType: keyType, rowLimit: number('rowLimit'),
        timeoutMillis: number('timeoutMillis'), maxInFlight: number('maxInFlight'),
      ) : null,
    ));
  });
}

Future<void> _editNacosCsvSnapshot(
  BuildContext context, ArchitecturePortLink link, ValueChanged<PortEdit> onSave,
) {
  final current = link.nacosCsvSnapshot;
  var enabled = current != null;
  final fields = {
    'endpoint': current?.endpoint ?? '',
    'namespaceId': current?.namespaceId ?? '',
    'groupName': current?.groupName ?? '',
    'dataId': current?.dataId ?? '',
    'timeoutMillis': (current?.timeoutMillis ?? 1500).toString(),
  };
  const labels = {
    'endpoint': 'Nacos 地址（含端口）',
    'namespaceId': '命名空间',
    'groupName': '配置组',
    'dataId': '配置项 dataId',
    'timeoutMillis': '读取期限（毫秒）',
  };
  final id = link.object.id;
  return editBoardFields(context, 'Nacos CSV 配置来源', (update) => [
    SwitchListTile(
      key: ValueKey('board-resource-nacos-csv:$id'),
      contentPadding: EdgeInsets.zero,
      title: const Text('从 Nacos 读取完整 CSV 快照'),
      value: enabled,
      onChanged: (value) => update(() => enabled = value),
    ),
    if (enabled)
      for (final field in labels.entries)
        _field('nacos-csv-${field.key}:$id', field.value, fields[field.key]!,
            (value) => fields[field.key] = value),
  ], () {
    String field(String name) => fields[name]!.trim();
    onSave(ConfigurePortResource(id, enabled ? PortResourceBinding.nacosCsvSnapshot : null,
      nacosCsvSnapshot: enabled ? NacosCsvSnapshotSelection(
        endpoint: field('endpoint'), namespaceId: field('namespaceId'), groupName: field('groupName'),
        dataId: field('dataId'), timeoutMillis: int.tryParse(field('timeoutMillis')) ?? 0,
      ) : null,
    ));
  });
}

Future<void> editBoardPortMessage(
  BuildContext context,
  BlueprintDocument blueprint,
  ArchitecturePortLink link,
  ValueChanged<PortEdit> onSave,
) {
  var enabled = link.messageBinding != null;
  final subscription = link.interaction == PortInteraction.publishSubscribe;
  final brokers = blueprint.architecture.components
      .where(ServiceKafkaBroker.isBroker)
      .toList();
  var kafka = link.messageBinding?.viaKafka ?? (link.viaRef != null);
  var via = brokers.any((broker) => broker.id == link.viaRef) ? link.viaRef : null;
  var deadline = (link.messageBinding?.deadlineMillis ?? 2000).toString();
  return editBoardFields(
    context,
    subscription ? '配置发布订阅' : '配置单向消息',
    (update) => [
      SwitchListTile(
        key: ValueKey('board-message-enabled:${link.object.id}'),
        contentPadding: EdgeInsets.zero,
        title: const Text('启用异步消息'),
        value: enabled,
        onChanged: (value) => update(() => enabled = value),
      ),
      if (enabled)
        DropdownButtonFormField<bool>(
          key: ValueKey('board-message-transport:${link.object.id}'),
          initialValue: kafka,
          decoration: const InputDecoration(labelText: '消息传输'),
          items: const [
            DropdownMenuItem(value: false, child: Text('同进程 · 至多一次')),
            DropdownMenuItem(value: true, child: Text('Kafka · 可重新交付')),
          ],
          onChanged: (value) => update(() => kafka = value == true),
        ),
      if (enabled && kafka)
        DropdownButtonFormField<String>(
          key: ValueKey('board-message-broker:${link.object.id}'),
          initialValue: via,
          isExpanded: true,
          decoration: pendingInput(context,
            InputDecoration(
              labelText: 'Kafka 节点',
              helperText: brokers.isEmpty ? '请先在画板添加 Kafka 节点。' : null,
            ),
            pending: via == null, choice: true,
          ),
          items: [
            for (final broker in brokers)
              DropdownMenuItem(value: broker.id, child: Text('${broker.name} · ${broker.id}')),
          ],
          onChanged: (value) => update(() => via = value),
        ),
      if (enabled)
        _field(
          'message-deadline',
          '总期限（毫秒）',
          deadline,
          (value) => deadline = value,
        ),
      Text(
        kafka && subscription
            ? '同一发布端口共用主题、Kafka 节点和期限。发送者取得一次生产确认，订阅者使用独立消费组。'
            : subscription
                ? '一次发布会逐条返回订阅关系的受理结果。订阅者各自占用目标职责的执行预算。'
                : kafka
                ? '发送完成表示 Kafka 确认写入。接收端在消费结果终止后提交偏移；未提交时可能重新交付。'
                : '发送成功表示目标执行器已受理。接收方完成或失败由运行端记录。',
      ),
    ],
    () {
      final millis = int.tryParse(deadline.trim()) ?? 0;
      if (enabled && kafka && via == null) {
        throw const FormatException('请先在画布中添加并选择 Kafka 节点。');
      }
      onSave(ConfigurePortMessage(
        link.object.id,
        !enabled ? null : kafka ? PortMessageBinding.kafka(millis) : PortMessageBinding(millis),
        viaRef: enabled && kafka ? via : null,
      ));
    },
  );
}

Widget _requiredField(
  String key,
  String label,
  String initial,
  ValueChanged<String> changed,
) => requiredTextInput(
  key: ValueKey('board-port-$key'),
  label: label,
  initial: initial,
  onChanged: changed,
);

Widget _field(
  String key,
  String label,
  String initial,
  ValueChanged<String> changed,
) {
  final options = switch (key) {
    'request-deadline' || 'message-deadline' => deadlineOptions,
    'request-port' => fixedPorts,
    'observation-port' => listenerPorts,
    'request-listen' => listenAddresses,
    _ => null,
  };
  final id = 'board-port-$key';
  if (options != null) {
    return PresetInput(
      id: id,
      initial: initial,
      options: options,
      decoration: InputDecoration(labelText: label),
      onChanged: changed,
    );
  }
  return TextFormField(
    key: ValueKey(id),
    initialValue: initial,
    decoration: InputDecoration(labelText: label),
    onChanged: changed,
  );
}

Widget _portChoice(
  BuildContext context,
  String key,
  String label,
  Iterable<ArchitecturePort> choices,
  String? current,
  ValueChanged<String?> changed,
) {
  final selected = choices.any((port) => port.id == current) ? current : null;
  return KeyedSubtree(
    key: ValueKey((key, selected)),
    child: DropdownButtonFormField<String>(
      key: ValueKey('board-port-link-$key'),
      initialValue: selected,
      isExpanded: true,
      decoration: pendingInput(
        context,
        InputDecoration(
          labelText: label,
          helperText: choices.isNotEmpty ? null : key == 'source'
              ? '请先为发起方添加消费端口。'
              : '请添加提供端口，或核对双方的契约是否匹配。',
          helperMaxLines: 2,
        ),
        pending: selected == null,
        choice: true,
      ),
      items: [
        for (final port in choices)
          DropdownMenuItem(
            value: port.id,
            child: Text(
              '${port.name} · ${port.id}',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: changed,
    ),
  );
}

Future<void> editBoardFields(
  BuildContext context,
  String title,
  List<Widget> Function(StateSetter) fields,
  VoidCallback save,
) {
  String? error;
  return showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 480,
          child: WorkbenchDialogBody(
            error: error,
            child: Form(
              onChanged: () {
                if (error != null) update(() => error = null);
              },
              child: Column(
                spacing: 12,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: fields(update),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            key: const ValueKey('board-port-save'),
            onPressed: () {
              try {
                save();
                Navigator.pop(context);
              } on FormatException catch (failure) {
                update(() => error = failure.message);
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}
