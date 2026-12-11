import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

Future<void> main(List<String> args) async {
  const project = GeneratedProject(
    projectId: 'another-project',
    profileId: 'test-v1',
    files: [
      GeneratedProjectFile(
          path: 'child.txt', contents: 'child project', sourceRef: 'test'),
    ],
  );
  try {
    await SafeProjectWriter().write(args.single, project);
  } on ProjectGenerationException catch (failure) {
    stderr.writeln(failure.failureKind?.code ?? failure.message);
    exitCode = 1;
  }
}
