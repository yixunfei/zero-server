import 'dart:io';

import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

void main() {
  const maximum = BlueprintFileReader.maximumBytes;
  const writer = BlueprintFileWriter();
  const reader = BlueprintFileReader();
  late Directory root;
  late File output;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('zero-blueprint-output-');
    output = File('${root.path}/待保存 设计.json');
  });
  tearDown(() => root.delete(recursive: true));

  test('writes and reopens exactly 4 MiB of multibyte text', () async {
    final contents = '界' * (maximum ~/ 3) + 'x' * (maximum % 3);
    await writer.write(output.path, contents);
    expect(await output.length(), maximum);
    expect(await reader.read(output.path), contents);
  });

  test('oversize or exclusive conflicts leave selected targets untouched',
      () async {
    final contents = '界' * (maximum ~/ 3 + 1);
    await expectLater(writer.write(output.path, contents),
        throwsA(isA<BlueprintFileSizeException>()));
    expect(await output.exists(), isFalse);

    await output.writeAsString('existing');
    await expectLater(writer.write(output.path, '{}'),
        throwsA(isA<FileSystemException>()));
    await expectLater(writer.write(output.path, contents, createNew: false),
        throwsA(isA<BlueprintFileSizeException>()));
    expect(await output.readAsString(), 'existing');
  });
}
