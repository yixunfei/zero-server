import 'package:flutter/material.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'runtime_parameter_editor.dart';

/// 单一HTTP入口的项目配置，复用同一参数编辑与准入规则，不伪造服务职责。
class DocumentHttpConfigurationEditor extends StatelessWidget {
  final BlueprintDocument blueprint;
  final Diagnostic? focusedIssue;
  final ValueChanged<BlueprintDocument> onChanged;
  const DocumentHttpConfigurationEditor({
    super.key,
    required this.blueprint,
    required this.onChanged,
    this.focusedIssue,
  });

  @override
  Widget build(BuildContext context) {
    final configuration = DocumentHttpRuntimeConfiguration.resolve(blueprint);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('数据HTTP服务（整个工程）', style: TextStyle(fontSize: 18)),
            const Text('所选数据域共享一个HTTP入口。沿用默认值或展开参数调整；无需创建虚构的服务或实例组。'),
            const Text('默认值 → 项目设置；启动读取生成的配置资源，修改后重启生效。身份凭据保持外置。'),
            for (final diagnostic in configuration.diagnostics)
              Text(
                diagnostic.explanation,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (focusedIssue != null &&
                !configuration.values.keys.any(
                  (p) => focusedIssue!.path == 'configuration.$p',
                ))
              const Text('目标参数已失效，请核对高级配置字段；原输入保留。'),
            for (final effective in configuration.values.values)
              RuntimeParameterEditor(
                key: ValueKey('http:${effective.parameter.path}'),
                blueprint: blueprint,
                serviceId: null,
                effective: effective,
                invalid: configuration.diagnostics.any(
                  (d) => d.path == 'configuration.${effective.parameter.path}',
                ),
                reveal:
                    focusedIssue?.path ==
                    'configuration.${effective.parameter.path}',
                onChanged: onChanged,
              ),
          ],
        ),
      ),
    );
  }
}
