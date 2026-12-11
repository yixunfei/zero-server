import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';

import 'blueprint_file_reader.dart';

final class ArchitectureReferenceSource {
  final ExcalidrawReference reference;
  final String sha256Digest;

  const ArchitectureReferenceSource._(this.reference, this.sha256Digest);

  static Future<ArchitectureReferenceSource> read(String path) async => ArchitectureReferenceSource.parse(
        await const BlueprintFileReader().read(path, preserveUtf8Bom: true),
      );

  factory ArchitectureReferenceSource.parse(String text) {
    final reference = ExcalidrawReference.parse(
      text.startsWith('\uFEFF') ? text.substring(1) : text,
    );
    return ArchitectureReferenceSource._(
      reference,
      sha256.convert(utf8.encode(text)).toString(),
    );
  }
}
