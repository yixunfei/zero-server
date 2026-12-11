import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';

import 'relationship_endpoint_fields.dart';

/// 编辑直连接口，调用方和接收方各自拥有材料边界。
class ArchitectureInterfaceFields extends StatefulWidget {
  const ArchitectureInterfaceFields({
    super.key,
    required this.blueprint,
    required this.initialEnds,
    required this.initialType,
    this.link,
    this.convertedCall,
    required this.onEdited,
    required this.onValidation,
    required this.onSaved,
  });

  final BlueprintDocument blueprint;
  final RelationshipEnds initialEnds;
  final ArchitectureInterface initialType;
  final BlueprintObject? link;
  final ServiceCallLink? convertedCall;
  final VoidCallback onEdited;
  final ValueChanged<String?> onValidation;
  final ValueChanged<BlueprintDocument> onSaved;

  @override
  ArchitectureInterfaceFieldsState createState() =>
      ArchitectureInterfaceFieldsState();
}

class ArchitectureInterfaceFieldsState
    extends State<ArchitectureInterfaceFields> {
  late RelationshipEnds ends = widget.initialEnds;
  late var _options = RelationshipOptions(widget.blueprint.architecture);
  late ArchitectureInterface _type = widget.initialType;
  late String _name = widget.link?.name ?? '直连接口';
  late String _httpProtocol = _initial(
    ArchitectureInterface.http,
    'protocol',
    'HTTPS',
  );
  late String _grpcProtocol = _initial(
    ArchitectureInterface.grpc,
    'protocol',
    'TLS',
  );
  late String _httpMethod = _initial(
    ArchitectureInterface.http,
    'method',
    _converting ? 'POST' : 'GET',
  );
  late String _grpcMethod = _initial(ArchitectureInterface.grpc, 'method', '');
  late String _rpcMode = _initial(
    ArchitectureInterface.grpc,
    'rpcMode',
    ServiceDirectRoute.grpcUnaryMode,
  );
  late String _path = _value('path');
  late String _service = _value('service');
  late String _outbound = _value('outboundMaterial');
  late String _inbound = _value('inboundMaterial');
  late String _setting = _value('setting');
  late bool _assembleHttp =
      widget.initialType == ArchitectureInterface.http &&
      widget.link != null &&
      ServiceDirectRoute.isEnabled(widget.link!);
  late bool _assembleGrpc =
      widget.initialType == ArchitectureInterface.grpc &&
      widget.link != null &&
      ServiceDirectRoute.isEnabled(widget.link!);
  bool get _converting => widget.convertedCall != null;
  late String _operation =
      widget.convertedCall?.operations.single ?? _value('operation');
  late bool _returnDirectly =
      widget.link?.attributes[ServiceCallLink.returnDirectlyField] == true;
  late String _listenAddress = _value('listenAddress');
  late String _destination = _value('destination');
  bool get _assemble =>
      _converting ||
      (_type == ArchitectureInterface.http ? _assembleHttp : _assembleGrpc);
  bool get _encrypted => _type == ArchitectureInterface.http
      ? _httpProtocol == 'HTTPS'
      : _grpcProtocol == 'TLS';
  late String _port = '${widget.link?.attributes['port'] ?? ''}';
  late String _timeout = '${widget.link?.attributes['timeoutMillis'] ?? ''}';
  int _listenerRevision = 0;
  bool _synchronizeListener = false;
  String? _providePort;
  static const _operations = ServiceOperationLinkEditing();
  bool get _offersContract =>
      widget.link == null &&
      _assemble &&
      _type == ArchitectureInterface.http &&
      _httpProtocol == 'HTTPS' &&
      _httpMethod == 'POST';

  String _value(String key) => switch (widget.link?.attributes[key]) {
    final String value => value,
    _ => '',
  };

  String _initial(ArchitectureInterface kind, String field, String fallback) =>
      widget.link != null &&
          widget.initialType == kind &&
          widget.link!.attributes.containsKey(field)
      ? _value(field)
      : fallback;

  @override
  void didUpdateWidget(covariant ArchitectureInterfaceFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blueprint.architecture != widget.blueprint.architecture) {
      _options = RelationshipOptions(widget.blueprint.architecture);
    }
  }

  void _edited() {
    widget.onValidation(null);
    widget.onEdited();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Text('从调用方直连接收方。可先记录接口规划，再选择已支持的运行方式。'),
      _field('名称', _name, (value) => _name = value),
      const SizedBox(height: 12),
      RelationshipEndpointFields(
        options: _options,
        ends: ends,
        onChanged: (value) {
          setState(() {
            if (ends.target != value.target) _synchronizeListener = false;
            ends = value;
          });
          _edited();
        },
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<ArchitectureInterface>(
        key: const ValueKey('board-interface-type'),
        decoration: const InputDecoration(labelText: '直连类型'),
        initialValue: _type,
        items: [
          for (final value in ArchitectureInterface.values)
            DropdownMenuItem(value: value, child: Text(value.label)),
        ],
        onChanged: (value) {
          if (value == null) return;
          setState(() {
            _type = value;
            _synchronizeListener = false;
          });
          _edited();
        },
      ),
      if (_type == ArchitectureInterface.http)
        _choice('请求协议', _type.protocols, _httpProtocol, (v) {
          if (_httpProtocol != v) _synchronizeListener = false;
          _httpProtocol = v;
        })
      else
        _choice('传输保护', _type.protocols, _grpcProtocol, (v) {
          if (_grpcProtocol != v) _synchronizeListener = false;
          _grpcProtocol = v;
        }),
      _runtimeToggle(),
      if (_type == ArchitectureInterface.http) ...[
        _requestChoice(
          '请求方法',
          ArchitectureInterface.httpMethods,
          ServiceDirectRoute.httpMethods,
          _httpMethod,
          (v) => _httpMethod = v,
          requirement: ServiceDirectRoute.httpMethodRequirement,
        ),
        _field(
          '接口路径',
          _path,
          (v) => _path = v,
          hint: _assemble ? '/v1/resources' : '/v1/resources/{id}',
          validator: (value) => _assemble ? _runtimePathIssue(value) : null,
        ),
      ] else ...[
        _field(
          'gRPC 服务全名',
          _service,
          (v) => _service = v,
          hint: 'game.v1.RoomService',
        ),
        _field('gRPC 方法', _grpcMethod, (v) => _grpcMethod = v, hint: 'Inspect'),
        _requestChoice(
          'RPC 流模式',
          ArchitectureInterface.grpcModes.keys,
          const [ServiceDirectRoute.grpcUnaryMode],
          _rpcMode,
          (v) => _rpcMode = v,
          requirement: ServiceDirectRoute.grpcModeRequirement,
          labels: ArchitectureInterface.grpcModes,
        ),
      ],
      if (_offersContract || _providePort != null) _contractChoice(),
      if (_assemble) _runtimeFields(),
      _listenerFields(),
      _field(
        '请求期限（毫秒）',
        _timeout,
        (v) {
          final sourceChanged = _timeout.trim().isEmpty != v.trim().isEmpty;
          _timeout = v;
          if (_providePort != null && sourceChanged) setState(() {});
        },
        hint: _assemble
            ? '默认 ${ServiceDirectRoute.defaultTimeoutMillis} · 1–300000'
            : '可选 · 1–300000',
        numeric: true,
        helper: _providePort == null
            ? null
            : _timeout.trim().isEmpty
            ? '来源：直连默认值 ${ServiceDirectRoute.defaultTimeoutMillis} 毫秒'
            : '来源：本关系填写的期限',
      ),
      _field(
        '出站调用材料别名',
        _outbound,
        (value) => _outbound = value,
        hint: _assemble ? '可选，例如 client-api' : '可选，例如 client.api',
      ),
      _field(
        '入站鉴权材料别名',
        _inbound,
        (value) => _inbound = value,
        hint: _assemble ? '可选，例如 listener-api' : '可选，例如 listener.api',
      ),
      if (_providePort == null || _setting.trim().isNotEmpty)
        _field('调用用途或备注', _setting, (value) => _setting = value),
    ],
  );

  ServiceDirectRoute? _existingListener(List<BlueprintObject> related) {
    ServiceDirectRoute? shared;
    for (final link in related) {
      try {
        final route = ServiceDirectRoute.read(link);
        if (shared != null &&
            shared.listenerSettings != route.listenerSettings) {
          return null;
        }
        shared = route;
      } on FormatException {
        // 无效关系由审查定位，不能作为新关系的配置来源。
      }
    }
    return shared;
  }

  Widget _listenerFields() {
    final target = ends.target;
    final related = !_assemble || target == null
        ? const <BlueprintObject>[]
        : const ArchitectureDependencyEditing()
              .sharedListenerLinks(
                widget.blueprint,
                excluding: widget.link?.id,
                target: target,
                type: _type,
                protocol: _type == ArchitectureInterface.http
                    ? _httpProtocol
                    : _grpcProtocol,
              )
              .toList(growable: false);
    final shared = _existingListener(related);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (shared != null)
          OutlinedButton.icon(
            key: const ValueKey('board-use-direct-listener'),
            icon: const Icon(Icons.copy_all_outlined),
            label: Text('沿用接收方监听设置（${shared.port}）'),
            onPressed: () {
              setState(() {
                _port = '${shared.port}';
                _listenAddress = shared.listenAddress;
                _destination = shared.destination;
                _listenerRevision++;
              });
              _edited();
            },
          ),
        KeyedSubtree(
          key: ValueKey(_listenerRevision),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_encrypted) ...[
                _field(
                  '接收端监听地址',
                  _listenAddress,
                  (v) => _listenAddress = v,
                  hint: 'IP 或 localhost · 默认 127.0.0.1',
                  helper: 'IPv6 直接填地址，例如 fd00::12。端口单独填写。',
                ),
                _field(
                  '调用目标',
                  _destination,
                  (v) => _destination = v,
                  hint: '证书覆盖的主机名或 IP · 默认 127.0.0.1',
                ),
              ],
              _field(
                '接收端端口',
                _port,
                (v) => _port = v,
                hint: _assemble ? '必填 · 1–65535' : '可选 · 1–65535',
                helper: _assemble && _encrypted ? '不同的具体监听地址可使用同一端口。' : null,
                numeric: true,
              ),
            ],
          ),
        ),
        if (_providePort == null && related.isNotEmpty)
          CheckboxListTile(
            key: const ValueKey('board-sync-direct-listener'),
            contentPadding: EdgeInsets.zero,
            title: Text('同步给接收方同协议的 ${related.length} 条关系'),
            subtitle: Text(
              _encrypted ? '保存时一起应用监听地址、调用目标和端口。' : '保存时一起应用接收端口。',
            ),
            value: _synchronizeListener,
            onChanged: (value) {
              setState(() => _synchronizeListener = value ?? false);
              _edited();
            },
          ),
      ],
    );
  }

  Widget _runtimeToggle() {
    final http = _type == ArchitectureInterface.http;
    return SwitchListTile(
      key: ValueKey('board-interface-${http ? 'http' : 'grpc'}-runtime'),
      contentPadding: EdgeInsets.zero,
      title: Text(
        http ? '启用 $_httpProtocol 只读运行' : '启用 gRPC $_grpcProtocol 一元只读运行',
      ),
      subtitle: Text(
        _assemble
            ? '两端须分属不同进程。${_encrypted ? '可连接其他节点。接收端证书须覆盖调用目标。' : '固定监听本机回环。'}'
            : '当前为接口规划。开启后可配置并生成运行直连。',
      ),
      value: _assemble,
      onChanged: _converting
          ? null
          : (value) {
              setState(() {
                _synchronizeListener = false;
                if (http) {
                  _assembleHttp = value;
                } else {
                  _assembleGrpc = value;
                }
              });
              _edited();
            },
    );
  }

  Widget _runtimeFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (_providePort == null)
        _field(
          '接收方只读业务操作',
          _operation,
          (v) => _operation = v,
          hint: '例如 inspect',
          helper:
              _type == ArchitectureInterface.http &&
                  _httpProtocol == 'HTTPS' &&
                  widget.link == null
              ? '选择 POST 可绑定接收方已有的只读操作端口。'
              : '使用类型化契约时，在画布上连接该操作的消费端口和提供端口。',
        ),
      SwitchListTile(
        key: const ValueKey('board-interface-return-directly'),
        contentPadding: EdgeInsets.zero,
        title: const Text(ServiceCallLink.returnDirectlyLabel),
        subtitle: const Text(ServiceCallLink.returnDirectlyDescription),
        value: _returnDirectly,
        onChanged: (value) {
          setState(() => _returnDirectly = value);
          _edited();
        },
      ),
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(
          _type == ArchitectureInterface.http
              ? 'GET 只传操作，POST 可传 JSON。签名密钥文件由部署配置提供。'
              : '使用 Protobuf BytesValue 承载 JSON，签名密钥文件由部署配置提供。',
        ),
      ),
      if (_encrypted)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('接收端提供 PKCS12 证书库和口令文件，调用端提供目标的 PEM 信任证书。'),
        ),
    ],
  );

  Widget _contractChoice() {
    final choices = _offersContract
        ? _operations.choices(
            widget.blueprint,
            source: ends.source,
            target: ends.target,
            transport: ServiceCallTransport.https,
          )
        : const <ServiceOperationChoice>[];
    final selected = choices
        .where((item) => item.port.id == _providePort)
        .firstOrNull;
    if (choices.isEmpty && _providePort == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: const ValueKey('board-https-operation-port'),
          initialValue: _providePort ?? '',
          isExpanded: true,
          decoration: const InputDecoration(labelText: '接收方操作契约'),
          items: [
            const DropdownMenuItem(value: '', child: Text('填写旧式操作标识')),
            if (_providePort != null && selected == null)
              DropdownMenuItem(
                value: _providePort,
                enabled: false,
                child: const Text('原选择失效，请重新选择'),
              ),
            for (final item in choices)
              DropdownMenuItem(
                value: item.port.id,
                child: Text(
                  '${item.contract.operation} · v${item.contract.version} · ${item.port.id}',
                ),
              ),
          ],
          onChanged: (value) {
            setState(() {
              _providePort = value == '' ? null : value;
              if (_providePort != null) _synchronizeListener = false;
            });
            _edited();
          },
        ),
        if (selected != null)
          Text(
            '契约 ${selected.contract.id} · ${selected.contract.semantics.label}\n'
            '请求字段：${_fields(selected.contract.request)}；响应字段：${_fields(selected.contract.response)}。'
            '路由与期限保存到此关系。证书和鉴权材料来自两端的部署配置。',
          ),
      ],
    );
  }

  String _fields(List<OperationField> fields) => fields.isEmpty
      ? '无'
      : fields.map((field) => '${field.name} (${field.type.name})').join('、');

  static String? _runtimePathIssue(String? value) {
    final path = value?.trim() ?? '';
    return path.isEmpty ? null : ServiceDirectRoute.httpPathIssue(path);
  }

  Widget _field(
    String label,
    String initial,
    ValueChanged<String> update, {
    String? hint,
    String? helper,
    bool numeric = false,
    FormFieldValidator<String>? validator,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextFormField(
      key: ValueKey(label),
      initialValue: initial,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      validator: validator,
      autovalidateMode: validator == null
          ? AutovalidateMode.disabled
          : AutovalidateMode.always,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 2,
        errorMaxLines: 3,
      ),
      onChanged: (value) {
        update(value);
        _edited();
      },
    ),
  );

  Widget _requestChoice(
    String label,
    Iterable<String> planned,
    List<String> runnable,
    String value,
    ValueChanged<String> update, {
    required String requirement,
    Map<String, String> labels = const {},
  }) {
    final incompatible = _assemble && !runnable.contains(value);
    return _choice(
      label,
      _assemble ? runnable : planned,
      value,
      update,
      labels: labels,
      retained: incompatible && value.isNotEmpty ? value : null,
      error: incompatible ? requirement : null,
    );
  }

  Widget _choice(
    String label,
    Iterable<String> values,
    String initial,
    ValueChanged<String> update, {
    Map<String, String> labels = const {},
    String? retained,
    String? error,
  }) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: DropdownButtonFormField<String>(
      key: ValueKey(label),
      decoration: InputDecoration(
        labelText: label,
        errorText: error,
        errorMaxLines: 3,
      ),
      initialValue: values.contains(initial) ? initial : retained,
      isExpanded: true,
      items: [
        if (retained != null)
          DropdownMenuItem(
            value: retained,
            enabled: false,
            child: Text('${labels[retained] ?? retained} · 原选择'),
          ),
        for (final value in values)
          DropdownMenuItem(value: value, child: Text(labels[value] ?? value)),
      ],
      onChanged: (value) {
        if (value == null) return;
        setState(() => update(value));
        _edited();
      },
    ),
  );

  void save() {
    final (source: source, target: target) = ends;
    if (!_options.servers.containsKey(source) ||
        !_options.servers.containsKey(target)) {
      widget.onValidation('请选择有效的服务器作为调用方和接收方。');
      return;
    }
    final timeoutText = _timeout.trim();
    final timeout = int.tryParse(timeoutText, radix: 10);
    final portText = _port.trim();
    final port = int.tryParse(portText, radix: 10);
    if (portText.isNotEmpty && port == null) {
      widget.onValidation('接收端端口应为 1–65535。');
      return;
    }
    if (timeoutText.isNotEmpty && timeout == null) {
      widget.onValidation('请求期限应为 1–300000 毫秒。');
      return;
    }
    final http = _type == ArchitectureInterface.http;
    try {
      if (_providePort case final selected?) {
        if (!_offersContract) {
          throw const FormatException('所选契约需要启用 HTTPS POST 直连。');
        }
        if (port == null) {
          throw const FormatException('请填写接收端端口（1–65535）。');
        }
        if (_setting.trim().isNotEmpty) {
          throw const FormatException('类型化关系按端口记录操作，请清除旧式关系的规划备注。');
        }
        final route = PortHttpPostRoute.https(
          _path.trim(),
          port,
          listenAddress: _listenAddress.trim().isEmpty
              ? ServiceDirectRoute.loopback
              : _listenAddress.trim(),
          destination: _destination.trim().isEmpty
              ? ServiceDirectRoute.loopback
              : _destination.trim(),
          outboundMaterial: _outbound.trim().isEmpty ? null : _outbound.trim(),
          inboundMaterial: _inbound.trim().isEmpty ? null : _inbound.trim(),
        );
        widget.onSaved(
          _operations.connect(
            widget.blueprint,
            source: source!,
            target: target!,
            transport: ServiceCallTransport.https,
            providePortIds: {selected},
            name: _name,
            httpsBinding: PortRequestBinding(
              timeout ?? ServiceDirectRoute.defaultTimeoutMillis,
              http: route,
              returnsDirectly: _returnDirectly,
            ),
          ),
        );
        return;
      }
      widget.onSaved(
        const ArchitectureDependencyEditing().saveInterface(
          widget.blueprint,
          id: widget.link?.id,
          type: _type,
          source: source!,
          target: target!,
          name: _name,
          protocol: http ? _httpProtocol : _grpcProtocol,
          method: http ? _httpMethod : _grpcMethod,
          path: _path,
          service: _service,
          rpcMode: _rpcMode,
          port: port,
          timeoutMillis: timeout,
          assemble: _assemble,
          operation: _operation,
          returnDirectly: _returnDirectly,
          outboundMaterial: _outbound,
          inboundMaterial: _inbound,
          setting: _setting,
          listenAddress: _listenAddress,
          destination: _destination,
          synchronizeListener: _assemble && _synchronizeListener,
          convertServiceCall: _converting,
        ),
      );
    } on ProjectGenerationException catch (failure) {
      widget.onValidation(failure.message);
    } on FormatException catch (failure) {
      widget.onValidation(failure.message);
    }
  }
}
