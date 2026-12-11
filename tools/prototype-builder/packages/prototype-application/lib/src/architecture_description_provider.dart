import 'dart:convert';

import 'operations_schema.dart';

typedef ArchitectureDescriptionSuggestion = ({int line, String statement});

/// An optional text-only port. A provider cannot access the blueprint or apply edits.
abstract interface class ArchitectureDescriptionProvider {
  ArchitectureDescriptionRequest submit(String description);
}

final class ArchitectureDescriptionRequest {
  final Future<String> response;
  final void Function() cancel;

  const ArchitectureDescriptionRequest(this.response, this.cancel);
}

const architectureDescriptionProviderSchema = 'architecture-description-v1';
const architectureDescriptionProviderMaximumBytes = 64 * 1024;
const architectureDescriptionProviderMaximumSuggestions = 256;

List<ArchitectureDescriptionSuggestion> readArchitectureDescriptionSuggestions(
  String text,
) {
  if (text.length > architectureDescriptionProviderMaximumBytes ||
      utf8.encode(text).length > architectureDescriptionProviderMaximumBytes) {
    throw const FormatException('辅助响应超过 64 KiB。');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const FormatException('辅助响应需要有效 JSON。');
  }
  if (LocalOperationsSchema.hasDuplicateKeys(text) ||
      decoded is! Map ||
      decoded.length != 2 ||
      decoded['schema'] != architectureDescriptionProviderSchema ||
      decoded['suggestions'] is! List) {
    throw const FormatException('辅助响应的版本或字段不合法。');
  }
  final entries = decoded['suggestions'] as List;
  if (entries.length > architectureDescriptionProviderMaximumSuggestions) {
    throw const FormatException('辅助响应最多 256 条建议。');
  }
  final suggestions = <ArchitectureDescriptionSuggestion>[];
  for (final item in entries) {
    if (item is! Map || item.length != 2) {
      throw const FormatException('辅助建议需要原文行号和一条结构声明。');
    }
    final line = item['line'];
    final statement = item['statement'];
    if (line is! int ||
        line < 1 ||
        statement is! String ||
        statement.trim().isEmpty ||
        statement.length > 512 ||
        statement.runes.any((code) => code < 32 || code == 127)) {
      throw const FormatException('辅助建议的行号或声明格式不合法。');
    }
    suggestions.add((line: line, statement: statement.trim()));
  }
  return List.unmodifiable(suggestions);
}
