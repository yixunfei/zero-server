import 'dart:convert';
import 'dart:io';

import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

/// 使用与工作台相同的规则写出新的容器交付蓝图。
Future<void> main(List<String> args) async {
  if (args.length != 3) {
    stderr.writeln('用法：dart run tool/configure_service_containers.dart <blueprint.json> <container-options.json> <new-blueprint.json>');
    exitCode = 2;
    return;
  }
  try {
    const reader = BlueprintFileReader();
    const codec = BlueprintCodec();
    final base = codec.decode(await reader.read(args[0]));
    final configured = BlueprintDocument.fromJson({
      ...base.toJson(),
      'extensions': {...base.extensions, ServiceContainerSettings.extensionKey: jsonDecode(await reader.read(args[1]))},
    });
    final assembly = ServiceAssemblyPlan.applies(base) ? ServiceAssemblyPlan.resolve(base) : null;
    final settings = ServiceContainerSettings.read(configured);
    final problem = ServiceContainerSettings.validate(configured, assembly);
    if (problem != null) throw FormatException(problem.explanation);
    await const BlueprintFileWriter().write(args[2], codec.encode(settings.install(base)));
    stdout.writeln(jsonEncode({'status': 'saved', ...settings.toJson()}));
  } on FormatException catch (failure) {
    stderr.writeln(jsonEncode({'status': 'refused', 'message': failure.message}));
    exitCode = 1;
  } on IOException {
    stderr.writeln(jsonEncode({'status': 'refused', 'message': '请检查输入文件及新蓝图的写入路径。'}));
    exitCode = 1;
  }
}
