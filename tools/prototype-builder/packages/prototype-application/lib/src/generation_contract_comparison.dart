import 'config_csv_schema.dart';

/// 比较按稳定 ID 定义的契约对象集合，允许 codec 调整集合顺序。
/// 纯计算，不修改输入；重复/无效 ID 返回 false，内容和内部步骤仍严格比较。
bool sameIdentifiedContractObjects(Iterable<Map<String, dynamic>> actual,
    Iterable<Map<String, dynamic>> expected) {
  final actualList = actual.toList(growable: false);
  final expectedList = expected.toList(growable: false);
  final actualById = {for (final item in actualList) item['id']: item};
  final expectedById = {for (final item in expectedList) item['id']: item};
  if (actualList.length != expectedList.length ||
      actualById.length != actualList.length ||
      expectedById.length != expectedList.length ||
      [...actualById.keys, ...expectedById.keys]
          .any((id) => id is! String || id.isEmpty)) {
    return false;
  }
  return expectedById.entries
      .every((entry) => configCsvSame(actualById[entry.key], entry.value));
}

/// 检查配置表引用与声明的 ID 集合相同，不能丢失、重复或增加引用。
/// 只用于无序引用集合，不用于操作步骤、断言或其他有序业务列表；无副作用。
bool sameContractReferences(Object? actual, Iterable<String> expected) {
  final expectedList = expected.toList(growable: false);
  if (actual is! List || actual.any((item) => item is! String)) return false;
  final actualIds = actual.toSet();
  final expectedIds = expectedList.toSet();
  return actual.length == expectedList.length &&
      actualIds.length == actual.length &&
      expectedIds.length == expectedList.length &&
      actualIds.containsAll(expectedIds);
}
