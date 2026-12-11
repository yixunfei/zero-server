import 'models.dart';
import 'runtime_boundary.dart';

/// 共享语义校验：保留冲突输入供修正，不隐式改选或取得运行资源。
List<Diagnostic> validateRuntimeBoundary(BlueprintDocument blueprint) {
  final out = <Diagnostic>[];
  void reject(String code, String field, String message) => out.add(Diagnostic(
        code: code,
        severity: DiagnosticSeverity.error,
        path: 'extensions.runtimeBoundary.$field',
        explanation: message,
        suggestions: const ['返回需求与运行边界修改；已有有效配置会保留。'],
        blocking: true,
      ));
  final RuntimeBoundary? boundary;
  try {
    boundary = RuntimeBoundary.read(blueprint.extensions);
  } on FormatException catch (error) {
    reject('BOUNDARY-FORMAT', '', error.message);
    return out;
  }
  if (boundary == null) return out;
  if (!boundary.networkRequired && boundary.onlineCapabilities.isNotEmpty) {
    reject('BOUNDARY-ONLINE', 'onlineCapabilities',
        '已选择在线辅助能力，需要联网；不会自动开启网络或删除能力。');
  }
  if (!boundary.networkRequired && boundary.state != StateBoundary.local) {
    reject('BOUNDARY-STATE', 'state', '不联网时不能依赖远端权威状态，请明确本地状态边界。');
  }
  if (boundary.deployment == ServerDeployment.none &&
      (boundary.state != StateBoundary.local ||
          boundary.gameplay == GameplayLocation.server ||
          boundary.onlineCapabilities.isNotEmpty)) {
    reject('BOUNDARY-SERVER', 'deployment', '所选远端状态、服务器玩法或在线能力需要服务进程。');
  }
  if (!boundary.networkRequired &&
      blueprint.architecture.endpoints.isNotEmpty) {
    reject('BOUNDARY-ENDPOINT', 'networkRequired', '不联网设计仍有监听端点，请移除端点或明确联网需求。');
  }
  return List.unmodifiable(out);
}
