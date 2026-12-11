import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:prototype_infrastructure/prototype_infrastructure.dart';
import 'package:test/test.dart';

class _ObservedFile implements File {
  final _ObservedInput input;
  _ObservedFile(this.input);

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) async => input;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ObservedInput implements RandomAccessFile {
  final List<int> bytes;
  final int chunkSize;
  final FileSystemException? readFailure;
  final FileSystemException? closeFailure;
  var totalRead = 0;
  var closeCalls = 0;

  _ObservedInput(this.bytes,
      {this.chunkSize = 32768, this.readFailure, this.closeFailure});

  @override
  Future<int> readInto(List<int> buffer, [int start = 0, int? end]) async {
    if (readFailure != null && totalRead > 0) throw readFailure!;
    final count = min(min((end ?? buffer.length) - start, chunkSize),
        bytes.length - totalRead);
    buffer.setRange(start, start + count, bytes, totalRead);
    totalRead += count;
    return count;
  }

  @override
  Future<RandomAccessFile> close() async {
    closeCalls++;
    if (closeFailure != null) throw closeFailure!;
    return this;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<String> _readObserved(_ObservedInput input) => IOOverrides.runZoned(
    () => const BlueprintFileReader().read('controlled-input'),
    createFile: (_) => _ObservedFile(input));

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('zero-blueprint-reader-');
  });
  tearDown(() => root.delete(recursive: true));

  test('real files accept empty, UTF-8 and exact byte boundary, then release',
      () async {
    final input = File('${root.path}/input.json');
    final reader = const BlueprintFileReader();
    await input.writeAsBytes([]);
    expect(await reader.read(input.path), '');
    const text = '{"说明":"中文😀\\\""}';
    await input.writeAsBytes(utf8.encode(text));
    expect(await reader.read(input.path), text);
    final bytes = Uint8List(BlueprintFileReader.maximumBytes)
      ..fillRange(0, BlueprintFileReader.maximumBytes, 32);
    final tail = utf8.encode('中😀');
    bytes.setRange(bytes.length - tail.length, bytes.length, tail);
    await input.writeAsBytes(bytes);
    final decoded = await reader.read(input.path);
    expect(utf8.encode(decoded).length, BlueprintFileReader.maximumBytes);
    expect(decoded.endsWith('中😀'), isTrue);
    final moved = await input.rename('${root.path}/released.json');
    await moved.delete();
    expect(await moved.exists(), isFalse);
  });

  test('one byte over the limit fails safely and releases the real file',
      () async {
    final input = File('${root.path}/oversize.json');
    await input.writeAsBytes(Uint8List(BlueprintFileReader.maximumBytes + 1));
    await expectLater(
        const BlueprintFileReader().read(input.path),
        throwsA(isA<BlueprintFileReadException>().having(
            (failure) => failure.message, 'safe message', contains('4 MiB'))));
    final moved = await input.rename('${root.path}/rejected.json');
    await moved.writeAsString('{}');
    expect(await const BlueprintFileReader().read(moved.path), '{}');
    await moved.delete();
  });

  test('malformed UTF-8 never exposes decoder source or replaces bad bytes',
      () async {
    final input = File('${root.path}/invalid.json');
    for (final invalid in [
      [0x80],
      [0xc0, 0xaf],
      [0xf0, 0x9f],
      [0xed, 0xa0, 0x80],
    ]) {
      await input
          .writeAsBytes([...utf8.encode('private-payload-'), ...invalid]);
      try {
        await const BlueprintFileReader().read(input.path);
        fail('invalid encoding must fail');
      } on BlueprintFileReadException catch (failure) {
        expect(failure.message, contains('UTF-8'));
        expect(failure.toString(), isNot(contains('private-payload')));
        expect(failure, isNot(isA<FormatException>()));
      }
      final moved = await input.rename('${root.path}/invalid-released.json');
      await moved.rename(input.path);
    }
    await input.delete();
  });

  test('missing file remains a filesystem failure', () async {
    await expectLater(
        const BlueprintFileReader().read('${root.path}/missing.json'),
        throwsA(isA<FileSystemException>()));
  });

  test('short reads and split UTF-8 sequences are completed before decoding',
      () async {
    const text = '中😀文';
    final input = _ObservedInput(utf8.encode(text), chunkSize: 2);
    expect(await _readObserved(input), text);
    expect(input.totalRead, utf8.encode(text).length);
    expect(input.closeCalls, 1);
  });

  test('oversize source reads at most the limit plus one, never the full input',
      () async {
    final input =
        _ObservedInput(Uint8List(BlueprintFileReader.maximumBytes + 8192));
    await expectLater(
        _readObserved(input), throwsA(isA<BlueprintFileReadException>()));
    expect(input.totalRead, BlueprintFileReader.maximumBytes + 1);
    expect(input.closeCalls, 1);
  });

  test('read and close IO failures propagate, with exactly one close attempt',
      () async {
    const readFailure = FileSystemException('controlled read failure');
    final input =
        _ObservedInput([1, 2], chunkSize: 1, readFailure: readFailure);
    await expectLater(_readObserved(input), throwsA(same(readFailure)));
    expect(input.closeCalls, 1);
    const closeFailure = FileSystemException('controlled close failure');
    final closeInput =
        _ObservedInput(utf8.encode('{}'), closeFailure: closeFailure);
    await expectLater(_readObserved(closeInput), throwsA(same(closeFailure)));
    expect(closeInput.closeCalls, 1);
  });
}
