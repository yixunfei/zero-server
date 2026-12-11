import 'dart:async';

import 'package:prototype_infrastructure/prototype_infrastructure.dart';

import 'network_acceptance_docker_fault.dart';
import 'owner_acceptance_config.dart';

/// 提交后丢回执的有限故障：只临时拒绝本次新caller的精确reply topic。
/// 不修改账户/Allow ACL/旧Deny，不停止服务，动作结束必须确认精确撤销。
class OwnerReplyWriteFault {
  final NetworkDockerPauseFault identity;
  final String bootstrap;
  final String namespace;
  final String adminProperties;
  final String providerPrincipal;
  final IoProcessAdapter adapter;
  final List<Map<String, Object?>> commands = [];
  String phase = 'not-executed';
  String actionStatus = 'not-executed';
  bool? restored;
  bool _busy = false;

  OwnerReplyWriteFault(
      {required this.identity,
      required this.bootstrap,
      required this.namespace,
      required this.adminProperties,
      required this.providerPrincipal,
      this.adapter = const IoProcessAdapter()});

  Map<String, Object?> get report => {
        'phase': phase,
        'actionStatus': actionStatus,
        'restored': restored,
        'commands': commands
      };

  Future<T> withDenied<T>(
      String replyTopic, Future<T> Function() action) async {
    requireOwner(
        !_busy &&
            RegExp('^${RegExp.escape(namespace)}[.]reply[.]caller[.][a-f0-9]{32}\$')
                .hasMatch(replyTopic),
        'exact current caller reply topic required');
    _busy = true;
    Object? actionFailure;
    Object? recoveryFailure;
    T? result;
    var attempted = false;
    late String endpoint;
    try {
      endpoint = await identity.validateLocalEndpoint();
      requireOwner(
          !(await _acl(endpoint, replyTopic, ['--list']))
              .contains('permissionType=DENY'),
          'existing exact reply Deny refused');
      phase = 'adding-deny';
      attempted =
          true; // command may take effect even when the transport reports a failure
      await _acl(endpoint, replyTopic, [
        '--add',
        '--deny-principal',
        providerPrincipal,
        '--operation',
        'Write'
      ]);
      requireOwner(
          (await _acl(endpoint, replyTopic, ['--list']))
              .contains('permissionType=DENY'),
          'reply Deny was not confirmed');
      phase = 'denied';
      try {
        result = await action();
        actionStatus = 'passed';
      } on Object catch (failure) {
        actionFailure = failure;
        actionStatus =
            failure is NetworkDockerFaultCancelled ? 'cancelled' : 'failed';
      }
    } on Object catch (failure) {
      actionFailure = failure;
      if (actionStatus == 'not-executed') actionStatus = 'failed';
    } finally {
      if (attempted) {
        phase = 'restoring';
        try {
          // Recheck exact pinned container identity before modifying ACL, even after cancellation.
          final state = await identity.inspectValidatedTarget();
          requireOwner(state['running'] == true && state['paused'] == false,
              'Kafka identity/state changed during reply fault');
          await _acl(endpoint, replyTopic, [
            '--remove',
            '--deny-principal',
            providerPrincipal,
            '--operation',
            'Write',
            '--force'
          ]);
          requireOwner(
              !(await _acl(endpoint, replyTopic, ['--list']))
                  .contains('permissionType=DENY'),
              'reply Deny removal could not be confirmed');
          restored = true;
        } on Object catch (failure) {
          restored = false;
          recoveryFailure = failure;
        }
      }
      _busy = false;
      phase = recoveryFailure != null
          ? 'recovery-failed'
          : actionFailure is NetworkDockerFaultCancelled
              ? 'cancelled'
              : actionFailure != null
                  ? 'failed'
                  : 'completed';
    }
    if (recoveryFailure != null)
      throw NetworkDockerFaultRecoveryFailure(actionFailure, recoveryFailure);
    if (actionFailure != null) throw actionFailure;
    return result as T;
  }

  Future<String> _acl(
      String endpoint, String topic, List<String> operation) async {
    final args = [
      '--host',
      endpoint,
      'exec',
      identity.target.containerId,
      '/opt/kafka/bin/kafka-acls.sh',
      '--bootstrap-server',
      bootstrap,
      '--command-config',
      adminProperties,
      ...operation,
      '--topic',
      topic,
      '--resource-pattern-type',
      'literal'
    ];
    final record = <String, Object?>{
      'command': ['docker', ...args],
      'workingDirectory': identity.workingDirectory,
      'exitCode': null,
      'output': 'not-recorded; command result checked in memory'
    };
    commands.add(record);
    final result = await adapter.run('docker', args,
        workingDirectory: identity.workingDirectory,
        timeout: identity.timeout,
        environment: const {'DOCKER_CONTEXT': '', 'DOCKER_HOST': ''});
    record['exitCode'] = result.exitCode;
    record['timedOut'] = result.timedOut;
    if (result.timedOut) throw TimeoutException('reply ACL command timed out');
    requireOwner(result.succeeded, 'reply ACL command failed');
    return result.stdout;
  }
}
