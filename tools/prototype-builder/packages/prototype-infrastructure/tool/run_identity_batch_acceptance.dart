import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

Future<void> main(List<String> arguments) async {
  final parent = arguments.isEmpty
      ? await Directory.systemTemp.createTemp('zero-prototype-identity-')
      : null;
  final output = Directory(
    arguments.isEmpty
        ? path.join(parent!.path, 'generated')
        : path.normalize(path.absolute(arguments.single)),
  );
  if (arguments.length > 1) {
    throw ArgumentError('最多允许一个仓库外验收工程路径。');
  }
  if (arguments.isNotEmpty) {
    final tempRoot = path.normalize(path.absolute(Directory.systemTemp.path));
    final outputRoot = await output.parent.resolveSymbolicLinks();
    if (!path.isWithin(tempRoot, outputRoot)) {
      throw ArgumentError('复用验收目录必须位于系统临时目录内的仓库外路径。');
    }
  }

  final withRoom = const RoomLifecycleRequirementUseCase().addTo(
    BlueprintDocument(
      project: const ProjectSpec(
        id: 'identity-room-second-batch',
        name: 'Identity Room Second Batch',
        description: '本地 guest/session 与双玩家内存房间第二批验收项目',
      ),
    ),
  );
  final blueprint = const IdentityAccessRequirementUseCase().addTo(withRoom);
  final catalog = builtInCatalog();
  final plan = const PrototypeComposer().compose(
    CompositionInput(blueprint: blueprint, catalog: catalog),
  );
  final generator = GeneratePrototypeProjectUseCase(
    renderers: {
      roomLifecycleProfileId: const FirstBatchProjectRenderer(),
      identityRoomProfileId: const IdentityRoomProjectRenderer(),
    },
    writer: SafeProjectWriter(),
  );
  try {
    final write = await generator.generate(
      blueprint: blueprint,
      plan: plan,
      catalog: catalog,
      outputDirectory: output.path,
    );
    stdout.writeln('GENERATED ${write.outputDirectory}');
    final report = await FirstBatchAcceptanceDriver(
      mavenExecutable: Platform.environment['MAVEN_EXECUTABLE'] ??
          (Platform.isWindows ? 'mvn.cmd' : 'mvn'),
      identityProfile: true,
      serverJvmArguments: const ['-Dprototype.session.ttlMillis=2500'],
    ).run(output.path);

    var conflictDetected = false;
    try {
      await generator.generate(
        blueprint: blueprint,
        plan: plan,
        catalog: catalog,
        outputDirectory: output.path,
      );
    } on ProjectGenerationException catch (error) {
      conflictDetected = error.message.contains('用户修改了生成文件');
      if (!conflictDetected) rethrow;
    }
    if (!conflictDetected) {
      throw const FirstBatchAcceptanceException(
        '身份 profile 重生成没有保护已修改的 Room.java。',
      );
    }
    final reportJson = {
      ...report.toJson(),
      'profile': identityRoomProfileId,
      'userModificationConflict': 'passed',
      'acceptanceReport': path.join(
        output.path,
        'verification',
        'identity-acceptance-report.json',
      ),
    };
    await File(reportJson['acceptanceReport'] as String).writeAsString(
      const JsonEncoder.withIndent('  ').convert(reportJson),
      flush: true,
    );
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(reportJson));
    stdout.writeln('IDENTITY_BATCH_ACCEPTANCE_PASSED');
  } on Object catch (error, stackTrace) {
    stderr.writeln('IDENTITY_BATCH_ACCEPTANCE_FAILED: $error');
    stderr.writeln(stackTrace);
    stderr.writeln('Generated project retained at ${output.path}');
    exitCode = 1;
  }
}
