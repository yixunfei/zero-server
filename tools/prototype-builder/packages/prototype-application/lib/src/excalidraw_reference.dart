import 'dart:convert';

import 'package:prototype_domain/prototype_domain.dart';

import 'operations_schema.dart';

typedef ReferenceBounds = ({double x, double y, double width, double height});

final class ReferenceElement {
  final String id;
  final String type;
  final ReferenceBounds bounds;
  final String? label;
  final String? containerId;

  const ReferenceElement._(
    this.id,
    this.type,
    this.bounds,
    this.label,
    this.containerId,
  );

  bool get canMap =>
      const {'rectangle', 'ellipse', 'diamond', 'text'}.contains(type);

  Map<String, Object> toJson() => {
        'id': id,
        'type': type,
        'bounds': {
          'x': bounds.x,
          'y': bounds.y,
          'width': bounds.width,
          'height': bounds.height,
        },
        'canMap': canMap,
        if (label case final text?) 'label': text,
        if (containerId case final container?) 'containerId': container,
      };
}

final class ReferenceArrow {
  final String id;
  final String? startId;
  final String? endId;

  final bool hasTwoArrowheads;

  const ReferenceArrow._(this.id, this.startId, this.endId, this.hasTwoArrowheads);

  Map<String, Object> toJson() => {
        'id': id,
        if (startId case final source?) 'startId': source,
        if (endId case final target?) 'endId': target,
      };
}

/// 仅解析局部图形信息。几何关系、文本和文件字段不产生架构或运行行为。
final class ExcalidrawReference {
  static const maximumBytes = 512 * 1024;
  static const maximumElements = 512;

  final Map<String, ReferenceElement> elements;
  final Map<String, ReferenceArrow> arrows;

  const ExcalidrawReference._(this.elements, this.arrows);

  static bool validElementId(Object? value) =>
      ReferenceMappingProvenance.isElementId(value);

  factory ExcalidrawReference.parse(String source) {
    if (source.length > maximumBytes ||
        utf8.encode(source).length > maximumBytes) {
      throw const FormatException('参考图超过 512 KiB。');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException {
      throw const FormatException('参考图必须是有效的 Excalidraw JSON。');
    }
    if (LocalOperationsSchema.hasDuplicateKeys(source)) {
      throw const FormatException('参考图含重复 JSON 字段。');
    }
    if (decoded is! Map ||
        decoded['type'] != 'excalidraw' ||
        decoded['version'] != 2) {
      throw const FormatException('请选择 Excalidraw v2 导出文件。');
    }
    final raw = decoded['elements'];
    if (raw is! List || raw.length > maximumElements) {
      throw const FormatException('参考图最多读取 512 个元素。');
    }
    final seen = <String>{};
    final elements = <String, ReferenceElement>{};
    final arrows = <String, ReferenceArrow>{};
    for (final entry in raw) {
      if (entry is! Map ||
          !validElementId(entry['id']) ||
          entry['type'] is! String ||
          (entry.containsKey('isDeleted') && entry['isDeleted'] is! bool)) {
        throw const FormatException('参考元素需要有效的稳定标识、类型和删除标记。');
      }
      final id = entry['id'] as String;
      if (!seen.add(id)) {
        throw const FormatException('参考图元素标识重复。');
      }
      if (entry['isDeleted'] == true) continue;
      final type = entry['type'] as String;
      final label = type == 'text' ? entry['text'] : null;
      if (label != null && (label is! String || label.length > 4096)) {
        throw const FormatException('参考图的文本标签超过解析边界。');
      }
      final container = entry['containerId'];
      if (container != null && !validElementId(container)) {
        throw const FormatException('参考文字的容器标识无效。');
      }
      elements[id] = ReferenceElement._(
        id,
        type,
        (
          x: _coordinate(entry['x']),
          y: _coordinate(entry['y']),
          width: _coordinate(entry['width']),
          height: _coordinate(entry['height']),
        ),
        label as String?,
        container as String?,
      );
      if (type == 'arrow') {
        arrows[id] = ReferenceArrow._(
          id,
          _binding(entry['startBinding']),
          _binding(entry['endBinding']),
          entry['startArrowhead'] is String && entry['endArrowhead'] is String,
        );
      }
    }
    return ExcalidrawReference._(
      Map.unmodifiable(elements),
      Map.unmodifiable(arrows),
    );
  }

  bool hasExactEndpoints(ReferenceArrow arrow) =>
      arrow.startId != null &&
      arrow.endId != null &&
      arrow.startId != arrow.endId &&
      elements[arrow.startId]?.canMap == true &&
      elements[arrow.endId]?.canMap == true;

  Map<String, Object> toJson() => {
        'activeElements': elements.length,
        'elementTypes': {
          for (final type
              in elements.values.map((element) => element.type).toSet())
            type:
                elements.values.where((element) => element.type == type).length,
        },
        'boundArrows': arrows.values.where(hasExactEndpoints).length,
        'unmappedArrows': [
          for (final arrow in arrows.values.where(
            (arrow) => !hasExactEndpoints(arrow),
          ))
            arrow.id,
        ],
        'elements': elements.values.map((element) => element.toJson()).toList(),
        'arrows': arrows.values.map((arrow) => arrow.toJson()).toList(),
      };

  static double _coordinate(Object? value) {
    if (value is! num || !value.isFinite || value.abs() > 1000000) {
      throw const FormatException('参考元素坐标超出安全解析范围。');
    }
    return value.toDouble();
  }

  static String? _binding(Object? value) {
    if (value == null) return null;
    if (value is! Map || !validElementId(value['elementId'])) {
      throw const FormatException('参考箭头端点绑定无效。');
    }
    return value['elementId'] as String;
  }
}
