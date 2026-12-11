part of 'architecture_starter.dart';

/// 数据域与放置共用所有权规则，避免角色合并后混淆只读状态和可写状态。
extension _DataComposition on _StarterBuilder {
  /// 显式业务方案覆盖形态默认数据域；放置和数据对象使用同一份去重结果。
  Iterable<_DataTemplate> get _dataTemplates => {
        for (final data in [..._spec.data, ..._capability.dataDomains])
          if (!data.identityOnly || request.includeIdentity) data.id: data,
      }.values;

  /// 数据域自身的声明优先，形态自带数据域才使用所属角色的默认模式。
  String _dataOwnerMode(_DataTemplate data) {
    final capability = _capability.capabilities
        .where((item) => item.dataId == data.id)
        .lastOrNull;
    if (capability != null) return capability.stateOwnerMode;
    return _roleTemplates
            .where((role) => role.id == data.ownerRef)
            .firstOrNull
            ?.stateOwnerMode ??
        'active';
  }

  /// 只读快照与无状态数据不分配写权限，读模型也不充当事实来源的写 owner。
  bool _isReadOnlyData(_DataTemplate data) => switch (_dataOwnerMode(data)) {
        '共享不可变快照' || 'readOnly' || 'readModel' || 'stateless' => true,
        _ => false,
      };

  void _buildData() {
    for (final data in _dataTemplates) {
      final store = _persistent ? data.store : '内存';
      final cache = _persistent ? data.cache : '无缓存';
      final write = _persistent ? data.write : 'cache-aside';
      final recovery = _persistent ? data.recovery : '无';
      final deploymentRef = _roleDeploymentRefs[data.ownerRef];
      final deploymentRefs = List<String>.from(
        _rolePlacementRefs[data.ownerRef] ??
            (deploymentRef == null ? const <String>[] : [deploymentRef]),
      );
      _data(
        data.id,
        data.name,
        ownerRef: data.ownerRef,
        store: store,
        cache: cache,
        write: write,
        recovery: recovery,
        regionScope: data.regionScope,
        deploymentRef: deploymentRef,
        deploymentRefs: deploymentRefs,
        componentRef: _componentRefForStore(store),
        writeOwner: _isReadOnlyData(data) ? null : data.ownerRef,
        writeMode: _dataOwnerMode(data),
      );
      _dataSelections.add(
        _DataSelection(
          id: data.id,
          store: store,
          cache: cache,
          write: write,
          recovery: recovery,
        ),
      );
    }
  }
}
