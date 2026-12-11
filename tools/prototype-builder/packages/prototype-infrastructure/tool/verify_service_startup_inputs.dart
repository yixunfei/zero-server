import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'package:prototype_infrastructure/src/service_runtime_support_java.dart';
import 'service_online_acceptance_process.dart';
import 'service_online_acceptance_project.dart' show onlineRequire;

/// 显式验证实际生成的启动输入解析器；不启动网络、不读取真实身份材料。
Future<void> main(List<String> args) async {
  onlineRequire(args.length == 2, 'repository-and-new-evidence-required');
  final repository = path.normalize(path.absolute(args[0]));
  final evidence = path.normalize(path.absolute(args[1]));
  onlineRequire(
      File(path.join(repository, 'pom.xml')).existsSync() &&
          path.isWithin(path.join(repository, '.tmp-evidence'), evidence) &&
          !FileSystemEntity.isLinkSync(repository) &&
          FileSystemEntity.typeSync(evidence, followLinks: false) ==
              FileSystemEntityType.notFound,
      'isolated-new-evidence-required');
  for (var item = evidence;; item = path.dirname(item)) {
    onlineRequire(
        !FileSystemEntity.isLinkSync(item), 'linked-evidence-rejected');
    if (path.dirname(item) == item) break;
  }
  await Directory(evidence).create(recursive: true);
  final commands = ServiceOnlineCommands(evidence);
  final report = <String, Object?>{
    'schema': 'zero.startup-input-acceptance.v1',
    'started': DateTime.now().toUtc().toIso8601String(),
    'repository': repository,
    'status': 'running',
    'scope':
        'generated Java parsers, local synthetic files and controlled growing streams; no provider/network',
    'commands': commands.records,
  };
  final files = {
    'ServiceSettings.java': serviceSettingsJava(),
    'ServiceCredentials.java': serviceCredentialsJava(),
    'StartupInputCheck.java': _fixture,
  };
  try {
    final inputs = <String, String>{};
    for (final name in [
      'tools/prototype-builder/packages/prototype-infrastructure/lib/src/service_runtime_support_java.dart',
      'tools/prototype-builder/packages/prototype-catalog/lib/src/service_runtime_parameters.dart',
      'tools/prototype-builder/packages/prototype-infrastructure/tool/verify_service_startup_inputs.dart',
    ]) {
      inputs[name] = sha256
          .convert(await File(path.join(repository, name)).readAsBytes())
          .toString();
    }
    report['sourceInputs'] = inputs;
    final sources = <String>[];
    final generated = <String, String>{};
    for (final entry in files.entries) {
      final file = File(path.join(evidence, 'source', entry.key));
      await file.parent.create(recursive: true);
      await file.writeAsString(entry.value);
      sources.add(file.path);
      generated[entry.key] =
          sha256.convert(utf8.encode(entry.value)).toString();
    }
    report['generatedSources'] = generated;
    final classes = path.join(evidence, 'classes');
    final synthetic = path.join(evidence, 'synthetic-inputs');
    await Directory(classes).create();
    await Directory(synthetic).create();
    await File(path.join(classes, 'service-runtime.properties'))
        .writeAsString('online.runtime.network.maxConnections=128\n');
    await commands.run('java-version', 'java', ['-version'], evidence,
        timeout: const Duration(seconds: 15));
    await commands.run(
        'compile-inputs',
        'javac',
        [
          '--release',
          '21',
          '-encoding',
          'UTF-8',
          '-proc:none',
          '-d',
          classes,
          ...sources,
        ],
        evidence,
        timeout: const Duration(seconds: 30));
    await commands.run(
        'run-inputs',
        'java',
        [
          '-cp',
          classes,
          'group.zn.zero.prototype.StartupInputCheck',
          synthetic,
        ],
        evidence,
        timeout: const Duration(seconds: 15));
    final runtime =
        await File(path.join(evidence, 'run-inputs.log')).readAsString();
    onlineRequire(
        runtime.contains('STARTUP_INPUT_CHECK_OK'), 'missing-runtime-success');
    for (final entry in inputs.entries) {
      onlineRequire(
          sha256
                  .convert(await File(path.join(repository, entry.key))
                      .readAsBytes())
                  .toString() ==
              entry.value,
          'source-changed-during-verification');
    }
    report['sourceInputsUnchanged'] = true;
    report['status'] = 'passed';
  } catch (failure) {
    report['status'] = 'failed';
    report['failureType'] = failure.runtimeType.toString();
    if (failure is StateError) report['reason'] = failure.message;
    exitCode = 1;
  } finally {
    report['ended'] = DateTime.now().toUtc().toIso8601String();
    await File(path.join(evidence, 'result.json'))
        .writeAsString(const JsonEncoder.withIndent('  ').convert(report));
  }
  stdout
      .writeln(jsonEncode({'status': report['status'], 'evidence': evidence}));
}

const _fixture = r'''package group.zn.zero.prototype;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.CharacterCodingException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;

/** 合成启动文件及受控增长流；不创建可用于服务认证的材料，不输出载荷。 */
public final class StartupInputCheck {
    private StartupInputCheck() { }
    public static void main(final String[] args) throws Exception {
        Path folder = Path.of(args[0]);
        for (int limit : new int[]{200, 65536, 1048576}) {
            require(ServiceSettings.readExternalInput(new ByteArrayInputStream(new byte[limit]), limit, "large").length == limit);
            var growing = new GrowingInput();
            rejects(IllegalArgumentException.class, () -> ServiceSettings.readExternalInput(growing, limit, "large"));
            require(growing.readBytes == limit + 1);
            require(growing.availableCalls == 0);
        }
        for (int invalid : new int[]{-1, 0, 1048577, Integer.MAX_VALUE}) {
            var input = new GrowingInput();
            rejects(IllegalArgumentException.class, () -> ServiceSettings.readExternalInput(input, invalid, "large"));
            require(input.readBytes == 0);
        }
        rejects(IOException.class, () -> ServiceSettings.readExternalInput(new InputStream() {
            @Override public int read() throws IOException { throw new IOException("synthetic-read-failure"); }
        }, 200, "large"));
        System.out.println("CHECK_OK actual-read-budget-and-io-failure");

        Path config = folder.resolve("override.properties");
        String line = "online.runtime.network.maxConnections=64\n";
        String exact = line + "#" + "x".repeat(65536 - line.length() - 1);
        Files.writeString(config, exact, StandardCharsets.ISO_8859_1);
        require(Files.size(config) == 65536);
        require(ServiceSettings.load(config).number("online.runtime.network.maxConnections") == 64);
        Files.writeString(config, exact + "x", StandardCharsets.ISO_8859_1);
        rejects(IllegalArgumentException.class, () -> ServiceSettings.load(config));
        Files.writeString(config, line + line, StandardCharsets.ISO_8859_1);
        rejects(IllegalArgumentException.class, () -> ServiceSettings.load(config));
        Files.writeString(config, "unknown=1", StandardCharsets.ISO_8859_1);
        rejects(IllegalArgumentException.class, () -> ServiceSettings.load(config));
        System.out.println("CHECK_OK external-properties-boundaries-and-no-key-relaxation");

        Path identities = folder.resolve("synthetic-identities.txt");
        String record = "alice\t" + "a".repeat(64) + "\n";
        Files.writeString(identities, record, StandardCharsets.UTF_8);
        require(ServiceCredentials.load(identities.toString(), 1).subjects().equals(java.util.Set.of("alice")));
        rejects(IllegalArgumentException.class, () -> ServiceCredentials.load(folder.resolve("absent").toString(), 0));
        rejects(IllegalArgumentException.class, () -> ServiceCredentials.load(folder.resolve("absent").toString(), -1));
        Files.writeString(identities, record + record, StandardCharsets.UTF_8);
        rejects(IllegalArgumentException.class, () -> ServiceCredentials.load(identities.toString(), 2));
        Files.write(identities, new byte[]{(byte) 0xc3, (byte) 0x28});
        rejects(CharacterCodingException.class, () -> ServiceCredentials.load(identities.toString(), 1));
        Files.write(identities, new byte[201]);
        rejects(IllegalArgumentException.class, () -> ServiceCredentials.load(identities.toString(), 1));
        System.out.println("CHECK_OK identity-bounds-strict-utf8-and-duplicates");
        System.out.println("STARTUP_INPUT_CHECK_OK");
    }
    private static void require(final boolean condition) {
        if (!condition) throw new AssertionError("startup-input-contract");
    }
    private static void rejects(final Class<? extends Throwable> type, final Action action) throws Exception {
        try { action.run(); } catch (Throwable failure) {
            if (type.isInstance(failure)) return;
            throw new AssertionError("unexpected-failure-type", failure);
        }
        throw new AssertionError("expected-rejection");
    }
    @FunctionalInterface private interface Action { void run() throws Exception; }
    /** 模拟预检后持续增长的源；实际读取上限不能依赖available。 */
    private static final class GrowingInput extends InputStream {
        private int readBytes;
        private int availableCalls;
        @Override public int available() { availableCalls++; return 0; }
        @Override public int read() { readBytes++; return 'x'; }
        @Override public int read(final byte[] bytes, final int offset, final int length) {
            if (length == 0) return 0;
            Arrays.fill(bytes, offset, offset + length, (byte) 'x'); readBytes += length; return length;
        }
    }
}
''';
