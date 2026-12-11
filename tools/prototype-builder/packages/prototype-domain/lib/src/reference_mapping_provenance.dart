import 'module_instance.dart';

/// Explicit reference-only relation between two external design objects.
final class ReferenceExternalArrow {
  final String sourceRef;
  final String targetRef;
  final bool bidirectional;

  const ReferenceExternalArrow(this.sourceRef, this.targetRef, this.bidirectional);

  List<String> get endpointRefs => [sourceRef, targetRef];

  Map<String, Object> toJson() => {
    'sourceRef': sourceRef,
    'targetRef': targetRef,
    'bidirectional': bidirectional,
  };
}

/// 原始图形标识和被明确接受的语义标识的审计映射。
final class ReferenceMappingProvenance {
  static const extensionKey = 'architectureReference';
  static const maximumMappings = 512;
  static final _sha = RegExp(r'^[a-f0-9]{64}$');
  static final _referenceId = RegExp(r'^[A-Za-z0-9_-]{1,96}$');

  final String sourceSha256;
  final Map<String, String> objects;
  final Map<String, String> arrows;
  final Map<String, List<String>> routes;
  final Map<String, String> roleContainers;
  final List<String> legendElements;
  final Map<String, ReferenceExternalArrow> externalArrows;

  const ReferenceMappingProvenance._(
    this.sourceSha256,
    this.objects,
    this.arrows,
    this.routes,
    this.roleContainers,
    this.legendElements,
    this.externalArrows,
  );

  Set<String> get mappedArrows => {
    ...arrows.keys,
    ...externalArrows.keys,
    for (final route in routes.values) ...route,
  };

  static bool isElementId(Object? value) =>
      value is String && _referenceId.hasMatch(value);

  factory ReferenceMappingProvenance.fromJson(Object? input) {
    const required = {'sourceSha256', 'objects', 'arrows'};
    if (input is! Map ||
        !required.every(input.containsKey) ||
        !input.keys.every({...required, 'routes', 'roleContainers', 'legendElements', 'externalArrows'}.contains) ||
        input['sourceSha256'] is! String ||
        !_sha.hasMatch(input['sourceSha256'] as String)) {
      throw const FormatException('参考图映射需要源摘要、元素和箭头映射。');
    }
    final objects = _readMap(input['objects']);
    final arrows = _readMap(input['arrows']);
    final routes = input.containsKey('routes')
        ? _readRoutes(input['routes'])
        : const <String, List<String>>{};
    final roleContainers = input.containsKey('roleContainers')
        ? _readRoleContainers(input['roleContainers'], objects)
        : const <String, String>{};
    final legendElements = input.containsKey('legendElements')
        ? readLegendElements(input['legendElements'])
        : const <String>[];
    final externalArrows = input.containsKey('externalArrows')
        ? _readExternalArrows(input['externalArrows'], objects.values.toSet())
        : const <String, ReferenceExternalArrow>{};
    final remainingIds = [
      ...arrows.keys,
      for (final route in routes.values) ...route,
      ...legendElements,
      ...externalArrows.keys,
    ];
    if ((objects.isEmpty && (legendElements.isEmpty || arrows.isNotEmpty || routes.isNotEmpty)) ||
        objects.length + roleContainers.length + remainingIds.length > maximumMappings ||
        remainingIds.toSet().length != remainingIds.length ||
        remainingIds.any(objects.containsKey) ||
        remainingIds.any(roleContainers.containsKey) ||
        arrows.values.any(routes.containsKey)) {
      throw const FormatException('参考图映射范围无效或重复。');
    }
    return ReferenceMappingProvenance._(
      input['sourceSha256'] as String,
      objects,
      arrows,
      routes,
      roleContainers,
      legendElements,
      externalArrows,
    );
  }

  static List<String> readLegendElements(Object? value) =>
      readSourceIds(value, '图例元素需要不重复的原图标识。');

  static List<String> readSourceIds(Object? value, String error) {
    if (value is! List || value.length > maximumMappings ||
        !value.every(isElementId) || value.toSet().length != value.length) {
      throw FormatException(error);
    }
    return List.unmodifiable(value.cast<String>().toList()..sort());
  }

  static Map<String, ReferenceExternalArrow> _readExternalArrows(Object? value, Set<String> targets) {
    if (value is! Map || value.length > maximumMappings) {
      throw const FormatException('外部关系需要原始箭头及两端设计标识。');
    }
    final arcs = <String, ReferenceExternalArrow>{};
    for (final entry in value.entries) {
      if (entry.value case {
        'sourceRef': final String source,
        'targetRef': final String target,
        'bidirectional': final bool both,
      } when isElementId(entry.key) && (entry.value as Map).length == 3 &&
          targets.contains(source) && targets.contains(target) && source != target) {
        arcs[entry.key as String] = ReferenceExternalArrow(source, target, both);
        continue;
      }
      throw const FormatException('外部关系的两个端点必须映射到不同的设计对象，并记录原图方向。');
    }
    return Map.unmodifiable(arcs);
  }

  static Map<String, String> _readRoleContainers(
      Object? value, Map<String, String> objects) {
    if (value is! Map || value.length > maximumMappings ||
        value.entries.any((entry) => !isElementId(entry.key) ||
            entry.key == entry.value || !isElementId(entry.value) ||
            !objects.containsKey(entry.value))) {
      throw const FormatException('职责外框需要引用另一个已映射的原始元素。');
    }
    return Map.unmodifiable(Map<String, String>.from(value));
  }

  static Map<String, List<String>> _readRoutes(Object? value) {
    if (value is! Map || value.length > maximumMappings ~/ 2) {
      throw const FormatException('中介路径数量超过映射边界。');
    }
    final routes = <String, List<String>>{};
    for (final entry in value.entries) {
      final id = entry.key;
      final path = entry.value;
      if (id is! String || !ModuleInstanceSpec.isValidId(id) ||
          path is! List || path.length != 2 || !path.every(isElementId)) {
        throw const FormatException('中介路径需要一个有效关系标识和两条原图箭头。');
      }
      routes[id] = List.unmodifiable(path.cast<String>());
    }
    return Map.unmodifiable(routes);
  }

  static Map<String, String> _readMap(Object? value) {
    if (value is! Map ||
        value.length > maximumMappings ||
        value.entries.any(
          (entry) =>
              !isElementId(entry.key) ||
              entry.value is! String ||
              !ModuleInstanceSpec.isValidId(entry.value as String),
        )) {
      throw const FormatException('映射需要有效的原图和语义标识。');
    }
    final typed = Map<String, String>.from(value);
    if (typed.values.toSet().length != typed.length) {
      throw const FormatException('一个语义标识不能由多个原图元素替代。');
    }
    return Map.unmodifiable(typed);
  }

  Map<String, Object> toJson() => {
    'sourceSha256': sourceSha256,
    'objects': objects,
    'arrows': arrows,
    if (routes.isNotEmpty) 'routes': routes,
    if (roleContainers.isNotEmpty) 'roleContainers': roleContainers,
    if (legendElements.isNotEmpty) 'legendElements': legendElements,
    if (externalArrows.isNotEmpty)
      'externalArrows': {for (final entry in externalArrows.entries) entry.key: entry.value.toJson()},
  };
}
