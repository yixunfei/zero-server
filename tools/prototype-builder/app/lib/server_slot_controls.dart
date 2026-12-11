import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'workbench_appearance.dart';

/// 服务器配置中的对外服务、访问限制、职能与热更参与。
///
/// 这里只编辑单台服务器的配置；链路协议和端口由生成器按服务器配置派生，
/// 不在每个链路上重复填写，避免同一事实出现两个来源。
class ServerSlotControls extends StatelessWidget {
  final ServerSlot slot;
  final ValueChanged<ServerSlot> onChanged;

  /// 单体形态下不生成跨进程内部监听；用于判断“自动监听”是否存在。
  final bool monolith;

  const ServerSlotControls({
    super.key,
    required this.slot,
    required this.onChanged,
    this.monolith = false,
  });

  @override
  Widget build(BuildContext context) {
    final exposure = _exposure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '对外服务与职能',
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: context.workbenchColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _logicRoleField(),
            _exposureField(exposure),
            _protocolField(),
            _portField(),
            _restrictionField(exposure),
            _hotUpdateField(),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          switch (exposure) {
            ServerExposure.external => '对外可达：必须有协议、端口和访问限制；客户端链路按这里的配置派生。',
            ServerExposure.loopback => '仅本机：绑定 127.0.0.1，供本机进程或运维隧道访问，不对公网开放。',
            _ => '仅内部：只接受内网服务间调用；外部客户端应通过接入网关进入。',
          },
          style: TextStyle(
            fontSize: 9.5,
            color: context.workbenchColors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        _listenersSection(context),
      ],
    );
  }

  /// 内部监听：链路只声明协议，端口由目标服务器上对应协议的监听决定。
  Widget _listenersSection(BuildContext context) {
    final declared = slot.internalListeners;
    final derived = !monolith && slot.transport != '同进程调用'
        ? slot.transport
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '内部监听',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: context.workbenchColors.onSurfaceVariant,
              ),
            ),
            const SizedBox(width: 6),
            TextButton.icon(
              key: ValueKey('server-slot-listener-add-${slot.key}'),
              onPressed: () => _addListener(context),
              icon: const Icon(Icons.add, size: 14),
              label: const Text('添加协议', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
        if (declared.isEmpty && derived == null)
          Text(
            '没有内部监听；跨服务器链路会报告“无处落地”。',
            style: TextStyle(fontSize: 9.5, color: context.workbenchWarning),
          ),
        if (declared.isEmpty && derived != null)
          Text(
            '自动监听：$derived（端口按节点顺序生成）；需要同时接受其他协议时再添加。',
            style: TextStyle(
              fontSize: 9.5,
              color: context.workbenchColors.onSurfaceVariant,
            ),
          ),
        if (declared.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              if (derived != null)
                Chip(
                  key: ValueKey('server-slot-listener-auto-${slot.key}'),
                  label: Text('$derived（自动）'),
                  labelStyle: const TextStyle(fontSize: 10),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              for (final listener in declared)
                InputChip(
                  key: ValueKey(
                    'server-slot-listener-${slot.key}-'
                    '${listener.protocol}-${listener.port}',
                  ),
                  label: Text('${listener.protocol}:${listener.port}'),
                  labelStyle: const TextStyle(fontSize: 10),
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  deleteIcon: const Icon(Icons.close, size: 14),
                  onDeleted: () => onChanged(
                    slot.copyWith(
                      internalListeners: [
                        for (final item in declared)
                          if (item.protocol != listener.protocol ||
                              item.port != listener.port)
                            item,
                      ],
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _addListener(BuildContext context) async {
    final listener = await showDialog<ServerListener>(
      context: context,
      builder: (_) => _InternalListenerDialog(slot: slot, monolith: monolith),
    );
    if (listener == null) return;
    onChanged(
      slot.copyWith(internalListeners: [...slot.internalListeners, listener]),
    );
  }

  String get _exposure =>
      slot.exposure.isEmpty ? ServerExposure.internal : slot.exposure;

  String get _logicRole => slot.logicRole.isEmpty
      ? ServerLogicRole.defaultForPosition(slot.position.name)
      : slot.logicRole;

  String get _restriction => slot.restriction.isEmpty
      ? defaultServerRestriction(exposure: _exposure, security: slot.security)
      : slot.restriction;

  Widget _logicRoleField() {
    final logicRole = _logicRole;
    final options = <String>[
      ...ServerLogicRole.values,
      if (!ServerLogicRole.values.contains(logicRole)) logicRole,
    ];
    return SizedBox(
      width: 180,
      child: DropdownButtonFormField<String>(
        key: ValueKey('server-slot-logic-${slot.key}-$logicRole'),
        initialValue: logicRole,
        isDense: true,
        isExpanded: true,
        decoration: const InputDecoration(labelText: '服务器职能', isDense: true),
        items: [
          for (final role in options)
            DropdownMenuItem(value: role, child: Text(role)),
        ],
        onChanged: (value) {
          if (value == null) return;
          onChanged(slot.copyWith(logicRole: value));
        },
      ),
    );
  }

  Widget _exposureField(String exposure) => SizedBox(
    width: 150,
    child: DropdownButtonFormField<String>(
      key: ValueKey('server-slot-exposure-${slot.key}-$exposure'),
      initialValue: exposure,
      isDense: true,
      isExpanded: true,
      decoration: const InputDecoration(labelText: '对外服务', isDense: true),
      items: [
        for (final value in ServerExposure.values)
          DropdownMenuItem(value: value, child: Text(value)),
      ],
      onChanged: (value) {
        if (value == null) return;
        final previousDefault = defaultServerRestriction(
          exposure: exposure,
          security: slot.security,
        );
        final restriction =
            slot.restriction.isEmpty || slot.restriction == previousDefault
            ? defaultServerRestriction(exposure: value, security: slot.security)
            : slot.restriction;
        onChanged(slot.copyWith(exposure: value, restriction: restriction));
      },
    ),
  );

  Widget _protocolField() {
    const known = ['WebSocket', 'TCP', 'KCP', 'HTTP/1.1', 'gRPC'];
    final options = <String>[
      '',
      ...known,
      if (slot.externalProtocol.isNotEmpty &&
          !known.contains(slot.externalProtocol))
        slot.externalProtocol,
    ];
    return SizedBox(
      width: 170,
      child: DropdownButtonFormField<String>(
        key: ValueKey(
          'server-slot-external-protocol-${slot.key}-${slot.externalProtocol}',
        ),
        initialValue: slot.externalProtocol,
        isDense: true,
        isExpanded: true,
        decoration: const InputDecoration(labelText: '对外协议', isDense: true),
        items: [
          for (final protocol in options)
            DropdownMenuItem(
              value: protocol,
              child: Text(protocol.isEmpty ? '跟随接入协议' : protocol),
            ),
        ],
        onChanged: (value) {
          if (value == null) return;
          onChanged(slot.copyWith(externalProtocol: value));
        },
      ),
    );
  }

  Widget _portField() => SizedBox(
    width: 120,
    child: TextFormField(
      key: ValueKey('server-slot-port-${slot.key}'),
      initialValue: slot.externalPort > 0 ? '${slot.externalPort}' : '',
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onChanged: (value) =>
          onChanged(slot.copyWith(externalPort: int.tryParse(value) ?? 0)),
      decoration: const InputDecoration(
        labelText: '对外端口',
        hintText: '自动',
        isDense: true,
      ),
    ),
  );

  Widget _restrictionField(String exposure) {
    final restriction = _restriction;
    final options = <String>[
      ...ServerRestriction.values,
      if (!ServerRestriction.values.contains(restriction)) restriction,
    ];
    return SizedBox(
      width: 170,
      child: DropdownButtonFormField<String>(
        key: ValueKey('server-slot-restriction-${slot.key}-$restriction'),
        initialValue: restriction,
        isDense: true,
        isExpanded: true,
        decoration: const InputDecoration(labelText: '访问限制', isDense: true),
        items: [
          for (final item in options)
            DropdownMenuItem(value: item, child: Text(item)),
        ],
        onChanged: (value) {
          if (value == null) return;
          onChanged(slot.copyWith(restriction: value));
        },
      ),
    );
  }

  Widget _hotUpdateField() => SizedBox(
    width: 170,
    child: Row(
      children: [
        Checkbox(
          key: ValueKey('server-slot-hot-update-${slot.key}'),
          value: slot.hotUpdate,
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: (value) {
            if (value == null) return;
            onChanged(slot.copyWith(hotUpdate: value));
          },
        ),
        const Expanded(child: Text('参与热更', style: TextStyle(fontSize: 12))),
      ],
    ),
  );
}

/// 添加一条显式内部监听：协议 + 端口，与自动监听并存。
class _InternalListenerDialog extends StatefulWidget {
  final ServerSlot slot;
  final bool monolith;

  const _InternalListenerDialog({required this.slot, required this.monolith});

  @override
  State<_InternalListenerDialog> createState() =>
      _InternalListenerDialogState();
}

class _InternalListenerDialogState extends State<_InternalListenerDialog> {
  late final TextEditingController _port;
  String _protocol = 'HTTP/REST';
  String? _error;

  @override
  void initState() {
    super.initState();
    _port = TextEditingController();
  }

  @override
  void dispose() {
    _port.dispose();
    super.dispose();
  }

  /// 生成器会自动写入的内部监听协议；与它重名时链路无法按协议确定端口。
  String? get _derivedProtocol =>
      !widget.monolith && widget.slot.transport != '同进程调用'
      ? widget.slot.transport
      : null;

  @override
  Widget build(BuildContext context) {
    final protocols = [
      for (final value in serverInternalTransports)
        if (value != '同进程调用') value,
      if (!serverInternalTransports.contains(_protocol)) _protocol,
    ];
    final duplicate = _derivedProtocol == _protocol;
    return AlertDialog(
      title: const Text('添加内部监听'),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              key: const ValueKey('server-listener-protocol'),
              initialValue: _protocol,
              isDense: true,
              decoration: const InputDecoration(labelText: '协议', isDense: true),
              items: [
                for (final protocol in protocols)
                  DropdownMenuItem(value: protocol, child: Text(protocol)),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _protocol = value;
                  _error = null;
                });
              },
            ),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('server-listener-port'),
              controller: _port,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: '端口',
                hintText: '例如 8080',
                isDense: true,
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 6),
            if (duplicate)
              Text(
                '${widget.slot.transport} 已有自动监听；再加一条同协议监听后，'
                '链路只按协议无法确定端口（会报 SERVER-11）。',
                style: TextStyle(fontSize: 10, color: context.workbenchWarning),
              )
            else
              Text(
                '链路按协议选择端口；同一服务器可以同时接受多种协议。',
                style: TextStyle(
                  fontSize: 10,
                  color: context.workbenchColors.onSurfaceVariant,
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _error!,
                  style: TextStyle(color: context.workbenchWarning),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _save, child: const Text('添加')),
      ],
    );
  }

  void _save() {
    final port = int.tryParse(_port.text.trim());
    if (port == null || port < 1 || port > 65535) {
      setState(() => _error = '端口必须是 1 到 65535 之间的整数。');
      return;
    }
    if (widget.slot.externalPort > 0 && port == widget.slot.externalPort) {
      setState(() => _error = '端口与对外服务端口相同；同一服务器不能复用。');
      return;
    }
    for (final listener in widget.slot.internalListeners) {
      if (listener.port == port) {
        setState(() => _error = '该端口已有内部监听（${listener.protocol}）。');
        return;
      }
      if (listener.protocol == _protocol) {
        setState(() => _error = '该协议已有一条内部监听；请改端口或合并。');
        return;
      }
    }
    Navigator.pop(
      context,
      ServerListener(
        kind: 'internal',
        protocol: _protocol,
        port: port,
        exposure: ServerExposure.internal,
        restriction: widget.slot.security,
      ),
    );
  }
}
