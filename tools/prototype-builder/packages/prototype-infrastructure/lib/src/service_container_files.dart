import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'service_kafka_message_java.dart' show serviceKafkaRouteTopic;
import 'service_redis_container_scripts.dart';
import 'service_runtime_remote_java.dart' show serviceRemoteNamespace;

const _maven = 'maven:3.9.13-eclipse-temurin-21-noble';
const _java = 'eclipse-temurin:21.0.13.1_2-jre-jammy';
const _kafka = 'apache/kafka:3.9.1';
const _nacosStandalone = 'nacos/nacos-server:v3.2.2';
const _nacosCluster = 'nacos/nacos-server:v3.3.0';
const _redis = 'redis:7.4.2-alpine';
const _javaPath =
    'src/main/java/group/zn/zero/prototype/ServiceContainerMain.java';

/// 容器产物与同一运行计划使用相同的过程、资源和固定 Kafka 主题。
Map<String, String> serviceContainerFiles(ServiceContainerSettings settings,
    ServiceAssemblyPlan assembly, String projectId) {
  if (!settings.active) return const {};
  final builder = _ContainerFiles(settings, assembly, projectId);
  for (final id in settings.resources.keys.toList()..sort()) {
    final resource = settings.resources[id]!;
    switch (resource.provider) {
      case LocalContainerProvider.kafka:
        builder.addKafka(id, resource);
      case LocalContainerProvider.nacos:
        builder.addNacos(id, resource);
      case LocalContainerProvider.redis:
        builder.addRedis(id, resource);
    }
  }
  for (final process in settings.processes.toList()..sort()) {
    builder.addApplication(process);
  }
  return builder.finish();
}

class _ContainerFiles {
  final ServiceContainerSettings settings;
  final ServiceAssemblyPlan assembly;
  final String projectId;
  final files = <String, String>{};
  final services = <String, Object>{};
  final volumes = <String, Object>{};
  final endpoints = <String, String>{};
  final startupServices = <String, String>{};
  late final ingress = ServiceContainerSettings.publishable(assembly);

  _ContainerFiles(this.settings, this.assembly, this.projectId);

  void addApplication(String process) {
    final name = containerServiceName('app', process);
    final path = 'deploy/$name.Dockerfile';
    final owners = assembly.services
        .where((service) => assembly.processFor(service.id) == process)
        .map((service) => service.id)
        .toSet();
    final dependencies = <String>{
      for (final owner in owners)
        if (assembly.kafkaBrokers[owner] case final broker?) broker.id,
      for (final owner in owners)
        if (assembly.nacosPublications[owner] case final publication?)
          publication.nodeRef,
      for (final owner in owners)
        if (assembly.nacosDirectDirectories[owner] case final directory?)
          directory.id,
      for (final csv in assembly.csvConfigModules)
        if (owners.contains(csv.spec.ownerRef))
          if (csv.nacosSource case final source?) source.backend.id,
      for (final cache in assembly.redisCacheModules)
        if (owners.contains(cache.spec.ownerRef)) cache.backend.id,
    }.where(settings.resources.containsKey);
    final published = settings.hostIngress.entries
        .where((entry) => ingress[entry.key]!.process == process);
    files[path] = '''FROM $_maven AS build
WORKDIR /workspace
COPY pom.xml ./
COPY vendor/ vendor/
COPY src/main/ src/main/
RUN mvn -B -ntp -DskipTests package dependency:copy-dependencies

FROM $_java
WORKDIR /app
COPY --from=build /workspace/target/classes/ /app/classes/
COPY --from=build /workspace/target/dependency/ /app/lib/
USER 10001:10001
STOPSIGNAL SIGTERM
HEALTHCHECK --interval=5s --timeout=2s --start-period=60s --retries=3 CMD ["test", "-f", "/tmp/zero-service-ready"]
ENTRYPOINT ["java", "-cp", "/app/classes:/app/lib/*", "group.zn.zero.prototype.ServiceContainerMain", ${jsonEncode(process)}, "/run/zero/application.properties"]
''';
    services[name] = {
      'build': {'context': '..', 'dockerfile': path},
      'stop_grace_period': '90s',
      'volumes': [_mount(_material(name), '/run/zero')],
      if (published.isNotEmpty)
        'ports': [
          for (final entry in published)
            '127.0.0.1:${entry.value}:${ingress[entry.key]!.port}/tcp'
        ],
      if (dependencies.isNotEmpty)
        'depends_on': {
          for (final resource in dependencies)
            startupServices[resource]!: {
              'condition': startupServices[resource]!.endsWith('-init')
                  ? 'service_completed_successfully'
                  : 'service_healthy',
            },
        },
    };
    final material = assembly.materialReferences.values
        .where((value) => owners.contains(value.roleId));
    files['deploy/materials.example/$name/application.properties'] = [
      '# 将引用的材料放在容器专用目录后，再填写这些完整路径。',
      for (final value in material) '# ${value.externalKey}=/run/zero/材料文件',
      for (final cache in assembly.redisCacheModules)
        if (owners.contains(cache.spec.ownerRef))
          '# ${cache.materialKey}=/run/zero/Redis材料文件',
      for (final csv in assembly.csvConfigModules)
        if (owners.contains(csv.spec.ownerRef) && csv.nacosSource != null)
          '# ${csv.materialKey}=/run/zero/Nacos只读配置令牌',
      '',
    ].join('\n');
    for (final entry in published) {
      final endpoint = ingress[entry.key]!;
      endpoints[entry.key] =
          '${endpoint.name} · ${endpoint.transport} TLS · 主机 `127.0.0.1:${entry.value}`，容器 `$name:${endpoint.port}`。客户端须验证证书与目标名称。';
    }
  }

  void addKafka(String id, LocalContainerResource spec) {
    final group = containerServiceName('kafka', id);
    final brokers =
        List.generate(spec.nodes, (index) => spec.serviceName(id, index));
    final voters = [
      for (final (index, host) in brokers.indexed) '${index + 1}@$host:9093'
    ].join(',');
    for (final (index, name) in brokers.indexed) {
      final hostPort = spec.port + index;
      files['deploy/$name.properties'] = '''process.roles=broker,controller
node.id=${index + 1}
controller.quorum.voters=$voters
listeners=INTERNAL://0.0.0.0:9092,EXTERNAL://0.0.0.0:9094,CONTROLLER://0.0.0.0:9093
advertised.listeners=INTERNAL://$name:9092,EXTERNAL://127.0.0.1:$hostPort
controller.listener.names=CONTROLLER
inter.broker.listener.name=INTERNAL
listener.security.protocol.map=INTERNAL:SASL_SSL,EXTERNAL:SASL_SSL,CONTROLLER:SASL_SSL
sasl.mechanism.inter.broker.protocol=PLAIN
sasl.mechanism.controller.protocol=PLAIN
sasl.enabled.mechanisms=PLAIN
ssl.keystore.type=PKCS12
ssl.keystore.location=/run/zero/broker.p12
ssl.truststore.type=PKCS12
ssl.truststore.location=/run/zero/trust.p12
ssl.endpoint.identification.algorithm=https
log.dirs=/var/lib/kafka/data
auto.create.topics.enable=false
delete.topic.enable=true
num.partitions=${spec.partitions}
default.replication.factor=${spec.replicationFactor}
min.insync.replicas=${spec.minInSyncReplicas}
offsets.topic.replication.factor=${spec.replicationFactor}
transaction.state.log.replication.factor=${spec.replicationFactor}
transaction.state.log.min.isr=${spec.minInSyncReplicas}
group.initial.rebalance.delay.ms=0
authorizer.class.name=org.apache.kafka.metadata.authorizer.StandardAuthorizer
allow.everyone.if.no.acl.found=false
''';
      volumes['$name-data'] = <String, Object>{};
      services[name] = {
        'image': _kafka,
        'entrypoint': ['/bin/bash', '/deployment/kafka-start.sh'],
        'environment': {'KAFKA_HEAP_OPTS': '-Xms256m -Xmx512m'},
        'ports': ['127.0.0.1:$hostPort:9094/tcp'],
        'tmpfs': ['/mnt/shared/config', '/etc/kafka/secrets'],
        'volumes': [
          _mount('./kafka-start.sh', '/deployment/kafka-start.sh'),
          _mount('./$name.properties', '/deployment/server.properties'),
          _mount(_material(group), '/run/zero'),
          '$name-data:/var/lib/kafka/data',
        ],
        'healthcheck': _health([
          '/opt/kafka/bin/kafka-broker-api-versions.sh',
          '--bootstrap-server',
          '$name:9092',
          '--command-config',
          '/run/zero/kafka-admin.properties'
        ]),
      };
    }
    final topics = {
      for (final route in assembly.messages)
        if (route.broker?.id == id) serviceKafkaRouteTopic(projectId, route),
      for (final call in assembly.calls)
        if (call.brokerRef == id &&
            !call.discoverTarget &&
            call.stateDomainRef == null)
          '${serviceRemoteNamespace(projectId)}.${call.target}.request',
    }.toList()
      ..sort();
    final initializer = '$group-init';
    final host = spec.containerAddress(id);
    files['deploy/$initializer.sh'] = _kafkaInit(host, topics, spec);
    services[initializer] = {
      'image': _kafka,
      'entrypoint': ['/bin/bash', '/deployment/init.sh'],
      'tmpfs': [
        '/etc/kafka/secrets',
        '/mnt/shared/config',
        '/var/lib/kafka/data'
      ],
      'depends_on': {
        for (final name in brokers) name: {'condition': 'service_healthy'}
      },
      'volumes': [
        _mount('./$initializer.sh', '/deployment/init.sh'),
        _mount(_material(group), '/run/zero')
      ],
    };
    endpoints[id] =
        '容器 `$host`，主机 `${spec.hostAddress()}`。初始化固定主题 ${topics.length} 个，动态请求和回复主题由运行时持有。';
    startupServices[id] = initializer;
    files['deploy/kafka-start.sh'] = _kafkaStart;
    files['deploy/materials.example/$group/README.md'] = '''# Kafka 运行材料

放置 `broker.p12`、`trust.p12` 和 `broker-secrets.properties`。Broker 证书 SAN 包含 `127.0.0.1` 与 ${brokers.join('、')}。
首次使用空卷时，运行 Kafka 的 `kafka-storage.sh random-uuid`，将这一部署独有的结果写到 `cluster-id`（所有 broker 共享同一材料目录）。存量卷复用其 `meta.properties` 中的集群 ID；如补齐 `cluster-id`，两处必须一致。

受保护属性包含

```
ssl.keystore.password=<部署者提供>
ssl.key.password=<部署者提供>
ssl.truststore.password=<部署者提供>
listener.name.internal.plain.sasl.jaas.config=<部署者提供>
listener.name.external.plain.sasl.jaas.config=<部署者提供>
listener.name.controller.plain.sasl.jaas.config=<部署者提供>
super.users=<由部署者配置 broker 和管理主体>
```

`kafka-admin.properties` 是 Kafka CLI 的 SASL_SSL 材料。提供 `security.protocol=SASL_SSL`、`sasl.mechanism=PLAIN`、`sasl.jaas.config` 和 PEM 信任材料。按装配报告授予应用账号各自的 topic、group 与独占前缀权限。
''';
  }

  void addNacos(String id, LocalContainerResource spec) {
    final group = containerServiceName('nacos', id);
    final hosts =
        List.generate(spec.nodes, (index) => spec.serviceName(id, index));
    final names = hosts.map((name) => '$name:8848').join(' ');
    for (final (index, host) in hosts.indexed) {
      final port = spec.port + index;
      volumes['$host-data'] = <String, Object>{};
      services[host] = {
        'image': spec.nodes == 1 ? _nacosStandalone : _nacosCluster,
        'hostname': host,
        'env_file': [
          {'path': '${_material(group)}/nacos.env', 'required': false}
        ],
        'environment': {
          'MODE': spec.nodes == 1 ? 'standalone' : 'cluster',
          'PREFER_HOST_MODE': 'hostname',
          'NACOS_AUTH_ENABLE': 'true',
          'NACOS_AUTH_ADMIN_ENABLE': 'true',
          'NACOS_AUTH_CONSOLE_ENABLE': 'true',
          'JVM_XMS': '256m',
          'JVM_XMX': '512m',
          'JVM_XMN': '128m',
          if (spec.nodes > 1) ...{
            'EMBEDDED_STORAGE': 'embedded',
            'NACOS_SERVERS': names,
            'FUNCTION_MODE': 'microservice',
          },
        },
        'ports': [
          '127.0.0.1:$port:8848/tcp',
          '127.0.0.1:${port + 1000}:9848/tcp'
        ],
        'volumes': ['$host-data:/home/nacos/data'],
        'tmpfs': ['/home/nacos/logs'],
        'healthcheck': _health([
          'curl',
          '-fsS',
          'http://127.0.0.1:8848/nacos/v3/admin/core/state/readiness'
        ]),
      };
    }
    endpoints[id] =
        '容器 `${spec.containerAddress(id)}`，主机 `${spec.hostAddress()}`。以客户端 HTTP 端口加 1000 分配 gRPC 端口。';
    startupServices[id] = hosts.first;
    files['deploy/materials.example/$group/nacos.env'] = '''# 复制到所选材料目录并填写实际随机值
NACOS_AUTH_TOKEN=<BASE64随机密钥>
NACOS_AUTH_IDENTITY_KEY=<服务端身份字段>
NACOS_AUTH_IDENTITY_VALUE=<随机身份值>
''';
  }

  void addRedis(String id, LocalContainerResource spec) {
    final group = containerServiceName('redis', id);
    final hosts =
        List.generate(spec.serverCount, (index) => spec.serviceName(id, index));
    for (final host in hosts) {
      volumes['$host-data'] = <String, Object>{};
      files['deploy/$host.conf'] = '''include /run/zero/redis-private.conf
bind 0.0.0.0
protected-mode yes
port 6379
dir /data
aclfile /run/zero/users.acl
appendonly yes
${spec.redisCluster ? 'cluster-enabled yes\ncluster-config-file nodes.conf\ncluster-node-timeout 5000\ncluster-announce-hostname $host\ncluster-preferred-endpoint-type hostname\n' : ''}''';
      services[host] = {
        'image': _redis,
        'command': ['sh', '/deployment/start.sh', spec.redisCluster ? 'cluster' : 'standalone'],
        if (!spec.redisCluster) 'ports': ['127.0.0.1:${spec.port}:6379/tcp'],
        'volumes': [
          _mount('./$host.conf', '/deployment/redis.conf'),
          _mount('./redis-start.sh', '/deployment/start.sh'),
          _mount(_material(group), '/run/zero'),
          '$host-data:/data'
        ],
        'healthcheck': _health([
          'sh',
          '-ec',
          r'REDISCLI_AUTH=$$(cat /run/zero/health-password) redis-cli --user health --raw ping | grep -qx PONG'
        ]),
      };
    }
    files['deploy/redis-start.sh'] = redisContainerStart;
    if (spec.redisCluster) {
      final initializer = '$group-init';
      files['deploy/$initializer.sh'] =
          redisClusterInit(hosts, spec.replicasPerShard);
      services[initializer] = {
        'image': _redis,
        'entrypoint': ['sh', '/deployment/init.sh'],
        'depends_on': {
          for (final host in hosts) host: {'condition': 'service_healthy'}
        },
        'tmpfs': ['/data'],
        'volumes': [
          _mount('./$initializer.sh', '/deployment/init.sh'),
          _mount(_material(group), '/run/zero')
        ],
      };
      startupServices[id] = initializer;
    } else {
      startupServices[id] = hosts.single;
    }
    endpoints[id] =
        '容器 `${spec.containerAddress(id)}`。${spec.redisCluster ? 'Cluster 节点在同一 Compose 网络解析并使用 0 号库。' : '主机 `${spec.hostAddress()}`。'}';
    files['deploy/materials.example/$group/README.md'] = '''# Redis 运行材料

提供 `users.acl`，关闭 default 账号，设置仅用于 PING 的 `health`，将其密码写入 `health-password`。
创建受限缓存账号，授予选中键空间及 GET、DEL、EVAL、PSETEX。`redis-private.conf` 为运行时配置，可在单节点场景留空。
${spec.redisCluster ? 'Cluster 额外需要启停复制的 `masteruser` 和 `masterauth`，本地初始化使用 `cluster-admin-password` 与显式管理主体 `clusteradmin`。应用账号需要 CLUSTER SLOTS 和访问缓存键。' : ''}
''';
  }

  Map<String, String> finish() => {
        ...files,
        if (settings.processes.isNotEmpty) ...{
          _javaPath: _containerMain.replaceFirst(
              '@INGRESS_PREFLIGHT@', _ingressPreflight()),
          '.dockerignore':
              'target\n**/target\ndeploy\nreports\n.prototype-builder\n.git\n',
        },
        'deploy/compose.yaml': '${const JsonEncoder.withIndent('  ').convert({
              'services': services,
              if (volumes.isNotEmpty) 'volumes': volumes,
            })}\n',
        'deploy/README.md': _instructions(),
        'reports/container-deployment.json':
            '${const JsonEncoder.withIndent('  ').convert({
              ...settings.toJson(),
              'services': services.keys.toList(),
              'startupServices': startupServices,
              if (settings.hostIngress.isNotEmpty)
                'applicationIngress': {
                  for (final entry in settings.hostIngress.entries)
                    entry.key: {
                      'process': ingress[entry.key]!.process,
                      'transport': ingress[entry.key]!.transport,
                      'containerPort': ingress[entry.key]!.port,
                      'host': '127.0.0.1:${entry.value}',
                    },
                },
              'connections': {
                for (final entry in settings.resources.entries)
                  entry.key: {
                    'container': entry.value.containerAddress(entry.key),
                    if (!entry.value.redisCluster)
                      'host': entry.value.hostAddress(),
                  }
              },
            })}\n',
      };

  String _ingressPreflight() {
    final checks = <String>[];
    for (final id in settings.hostIngress.keys) {
      final endpoint = ingress[id]!;
      final prefix = '${endpoint.role}.${endpoint.transport}';
      checks.add(
          '        if (processId.equals(${jsonEncode(endpoint.process)}) && '
          '(effective.number(${jsonEncode('$prefix.port')}) != ${endpoint.port} || '
          '!"0.0.0.0".equals(effective.text(${jsonEncode('$prefix.host')})))) {\n'
          '            throw new IllegalArgumentException(${jsonEncode('container port mapping requires $prefix.host=0.0.0.0 and $prefix.port=${endpoint.port}')});\n'
          '        }\n');
    }
    return checks.join();
  }

  String _instructions() => '''# 本地容器交付

从工程根目录运行 `docker compose -f deploy/compose.yaml config --quiet`。使用 `ZERO_DEPLOYMENT_MATERIALS` 指定工程外材料根目录，按 `deploy/materials.example` 放置各实例的受保护文件。
${endpoints.entries.map((entry) => '- ${entry.key}。${entry.value}').join('\n')}

先启动选中的中间件服务并初始化账号，按 `reports/service-assembly.json` 设置权限。Nacos 单节点使用 3.2.2，3、5 节点使用 3.3.0 的 Derby/Raft 和新建数据卷。首次启动通过管理 API 初始化管理员，发现权限和配置读取权限分别授予。已有数据的集群沿用其存储和升级流程。
应用在 `/run/zero/application.properties` 读取覆盖配置。连接同一 Compose 的 Kafka、Nacos 或 Redis 时填写报告中的 `container` 地址。应用由运行材料提供的公开地址仍须匹配蓝图的绑定。
应用 `docker compose -f deploy/compose.yaml up -d --build` 启动，使用 `docker compose -f deploy/compose.yaml ps` 检查就绪。Dockerfile 也能用 `docker build -f deploy/<服务>.Dockerfile .` 单独构建。主机入口在容器产物中逐项发布到回环地址，使用所选 TLS 监听和固定容器端口。其余应用可以在自身容器内探测。
仅生成应用容器时，请在蓝图中填写容器可路由的外部中间件地址。Kafka 的通告地址、Redis Cluster 的槽位节点地址和 Nacos 的 HTTP/gRPC 入口也须可达。外部服务启用 TLS 时，运行材料中的 CA 和证书主机名须匹配实际入口。
本地 Redis Cluster 使用同一 Compose 网络的节点名和 6379/16379 端口。选中使用该集群的应用进程一同启动，或将独立应用容器接入该网络并使用相同容器入口。仅启动中间件时，可从 Compose 网络内运行集群探测和管理。
保留 Redis 卷时沿用原拓扑。增加或缩减分片、副本，或切换单节点和 Cluster 前，先备份并显式迁移数据，或切回原拓扑启动。初始化报错 `REDIS_TOPOLOGY_MISMATCH` 时保留卷并检查成员、槽位和副本配置。
自有业务入口可以调用 `ServiceContainerMain.runProcess(processId, settingsPath, businessFactory)`，保留进程选择、就绪检查和 SIGTERM 关闭。将自有类放在非受管的 `src/main/java` 包中，并在部署覆盖文件中为相应应用配置 Java 入口。
使用 `docker compose -f deploy/compose.yaml stop` 停止应用及依赖。具名数据卷由部署者管理。生成报告记录本次所选服务、路径和配置，真实运行证据由部署验证提供。
''';
}

String _material(String key) =>
    r'${ZERO_DEPLOYMENT_MATERIALS:-./materials}/' + key;

Map<String, Object> _mount(String from, String to) => {
      'type': 'bind',
      'source': from,
      'target': to,
      'read_only': true,
      'bind': {'create_host_path': false},
    };

Map<String, Object> _health(List<String> command) => {
      'test': ['CMD', ...command],
      'interval': '10s',
      'timeout': '8s',
      'retries': 12,
      'start_period': '15s',
    };

const _kafkaStart = r'''#!/bin/bash
set -eu
umask 077
cluster_id=''
if [[ -r /run/zero/cluster-id ]]; then
  cluster_id=$(cat /run/zero/cluster-id)
  cluster_id=${cluster_id%$'\r'}
fi
meta=/var/lib/kafka/data/meta.properties
if [[ -f "$meta" ]]; then
  stored_id=$(sed -n 's/^cluster\.id=//p' "$meta")
  if [[ ! "$stored_id" =~ ^[A-Za-z0-9_-]{22}$ ]] ||
      [[ -n "$cluster_id" && "$cluster_id" != "$stored_id" ]]; then
    echo 'KAFKA_CLUSTER_ID_MISMATCH: preserve the volume and provide its stored cluster ID.' >&2
    exit 1
  fi
  cluster_id=$stored_id
fi
if [[ ! "$cluster_id" =~ ^[A-Za-z0-9_-]{22}$ ]]; then
  echo 'KAFKA_CLUSTER_ID_REQUIRED: generate a new Kafka cluster ID and store it in /run/zero/cluster-id before initializing empty volumes.' >&2
  exit 1
fi
config=/tmp/zero-kafka.properties
{ cat /run/zero/broker-secrets.properties; printf '\n'; cat /deployment/server.properties; } > "$config"
/opt/kafka/bin/kafka-storage.sh format --ignore-formatted --cluster-id "$cluster_id" --config "$config"
exec /opt/kafka/bin/kafka-server-start.sh "$config"
''';

String _kafkaInit(
        String bootstrap, List<String> topics, LocalContainerResource spec) =>
    '''#!/bin/bash
set -eu
topics() {
  /opt/kafka/bin/kafka-topics.sh --bootstrap-server '$bootstrap' --command-config /run/zero/kafka-admin.properties "\$@"
}
${topics.map((topic) => '''topics --create --if-not-exists --topic '$topic' --partitions ${spec.partitions} --replication-factor ${spec.replicationFactor} --config min.insync.replicas=${spec.minInSyncReplicas} --config max.message.bytes=262144 --config retention.ms=600000
description=\$(topics --describe --topic '$topic')
printf '%s\\n' "\$description" | grep -E 'PartitionCount: *${spec.partitions}[[:space:]].*ReplicationFactor: *${spec.replicationFactor}[[:space:]].*min.insync.replicas=${spec.minInSyncReplicas}(,|[[:space:]]|\$)' > /dev/null''').join('\n')}
''';

const _containerMain = r'''package group.zn.zero.prototype;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.CountDownLatch;
import java.util.function.Function;

/** 容器入口在应用完成启动后发布就绪状态，收到 SIGTERM 时关闭选中的进程。 */
public final class ServiceContainerMain {
    private static final Path READY = Path.of("/tmp/zero-service-ready");

    private ServiceContainerMain() { }

    public static void main(final String[] args) throws Exception {
        if (args.length != 2) throw new IllegalArgumentException("process id and settings path required");
        runProcess(args[0], Path.of(args[1]), ignored -> DefaultServiceBusiness::new);
    }

    /** 用户自有容器入口可使用同一进程选择、就绪检查与关闭契约。 */
    public static void runProcess(final String processId, final Path settings,
            final Function<String, Function<ServiceResources, ServiceBusiness>> business) throws Exception {
        System.setProperty("zero.service.containerNetwork", "true");
        var stopped = new CountDownLatch(1);
        var effective = ServiceSettings.load(settings);
@INGRESS_PREFLIGHT@        try (var app = ServiceApplication.forProcess(processId, effective, business)) {
            var hook = new Thread(() -> {
                try {
                    Files.deleteIfExists(READY);
                } catch (java.io.IOException failure) {
                    System.err.println("SERVICE_CONTAINER_READY_REMOVAL_FAILED");
                } finally {
                    try { app.close(); } finally { stopped.countDown(); }
                }
            }, "container-shutdown");
            Runtime.getRuntime().addShutdownHook(hook);
            Files.writeString(READY, processId);
            System.out.println("SERVICE_CONTAINER_READY " + processId);
            stopped.await();
        } finally {
            Files.deleteIfExists(READY);
        }
    }
}
''';
