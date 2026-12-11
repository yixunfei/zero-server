import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

/// 生成启动时的 Kafka 身份校验，与 RPC 和消息共用同一份预检材料。
({String startup, String methods}) serviceKafkaIdentityJava(
    ServiceAssemblyPlan plan, {required bool rpc, required bool messaging}) {
  final pins = plan.kafkaBrokers.entries
      .where((entry) => entry.value.expectedClusterId != null);
  if (pins.isEmpty) return (startup: '', methods: '');
  final records = pins.map((entry) {
    final fields = [entry.key, entry.value.id, entry.value.expectedClusterId];
    return '            new KafkaIdentity(@FIELDS@)'.replaceFirst(
        '@FIELDS@', fields.map(jsonEncode).join(', '));
  }).join(',\n');
  return (
    startup: '''
        for (var identity : KAFKA_IDENTITIES) {
            var id = identity.service();
@REMOTE@@MESSAGE@        }
'''
        .replaceFirst('@REMOTE@', rpc ? _verifyRemote : '')
        .replaceFirst('@MESSAGE@', messaging ? _verifyMessage : ''),
    methods: _verify.replaceFirst('@IDENTITIES@', records),
  );
}

const _verifyRemote = '''
            var remote = remotePrepared.get(id);
            if (remote != null) {
                verifyKafkaIdentity(identity, remote.deployment(), remote.connection());
                continue;
            }
''';

const _verifyMessage = '''
            var message = kafkaMessagePrepared.get(id);
            if (message != null) verifyKafkaIdentity(identity, message.deployment(), message.connection());
''';

const _verify = r'''
    private record KafkaIdentity(String service, String resource, String clusterId) { }
    private static final List<KafkaIdentity> KAFKA_IDENTITIES = List.of(
@IDENTITIES@);

    /** 每个种子都须在启动预算内报告已审查的集群身份，校验器自行释放临时连接。 */
    private static void verifyKafkaIdentity(final KafkaIdentity identity,
            final group.zn.zero.rpc.kafka.KafkaRpcDeployment deployment,
            final group.zn.zero.rpc.kafka.KafkaRpcConnectionOptions options) {
        var parameters = deployment.clientProperties(options);
        var seeds = ((String) parameters.get("bootstrap.servers")).split(",");
        var unit = java.util.concurrent.TimeUnit.MILLISECONDS;
        var deadline = System.nanoTime() + unit.toNanos(options.startupTimeoutMillis());
        var context = " for " + identity.service() + " / " + identity.resource();
        for (var seed : seeds) {
            parameters.put("bootstrap.servers", seed);
            var admin = org.apache.kafka.clients.admin.Admin.create(parameters);
            try {
                var remaining = deadline - System.nanoTime();
                if (remaining <= 0) throw new java.util.concurrent.TimeoutException();
                var actual = admin.describeCluster().clusterId()
                        .get(remaining, java.util.concurrent.TimeUnit.NANOSECONDS);
                if (!identity.clusterId().equals(actual)) {
                    throw new IllegalArgumentException("KAFKA_CLUSTER_ID_MISMATCH" + context
                            + ": expected " + identity.clusterId() + ", received " + actual);
                }
            } catch (InterruptedException failure) {
                Thread.currentThread().interrupt();
                throw new IllegalStateException("KAFKA_CLUSTER_ID_INTERRUPTED" + context, failure);
            } catch (java.util.concurrent.ExecutionException | java.util.concurrent.TimeoutException failure) {
                throw new IllegalStateException("KAFKA_CLUSTER_ID_UNAVAILABLE" + context, failure);
            } finally {
                admin.close(java.time.Duration.ZERO);
            }
        }
    }
''';
