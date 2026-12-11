import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:prototype_infrastructure/prototype_infrastructure.dart';

const _usage = '''
dart run tool/edit_service_modules.dart preview <v1.json> [--add-kafka-node]
dart run tool/edit_service_modules.dart migrate <v1.json> <new-v2.json> [--add-kafka-node]
dart run tool/edit_service_modules.dart prepare-otlp <v2.json> <role-id>
dart run tool/edit_service_modules.dart apply-otlp <v2.json> <role-id> <confirmation-id> <new-v2.json>
dart run tool/edit_service_modules.dart prepare-nacos <v2.json> <role-id>
dart run tool/edit_service_modules.dart apply-nacos <v2.json> <role-id> <confirmation-id> <new-v2.json>
dart run tool/edit_service_modules.dart preview-move <v2.json> <module-id> <owner-ref>
dart run tool/edit_service_modules.dart preview-process-move <blueprint.json> <role-id> <process-id> [process-name]
dart run tool/edit_service_modules.dart preview-cache-batch <v2.json> <selection-and-values.json>
dart run tool/edit_service_modules.dart preview-remove-dependency <blueprint.json> <component-id>
dart run tool/edit_service_modules.dart replay <v2.json> <commands.json> <new-v2.json>
规划模块使用 addPlanningModule / renamePlanningModule / remove。
规划模块和本地缓存使用 moveModule，ownerRef 为目标职责 ID。先用 preview-move 核对关系及有效值。
本地缓存使用 configureCacheBatch，ids 为模块 ID 数组，values 中整数设置单个覆盖，null 恢复该字段的继承。
请求端口模块使用 addRequestPortModule，规划模块用 bindRequestPortModule 显式绑定。
消息端口模块用 bindMessagePortModule 绑定现有规划模块。
进程或环境预算使用 configureProcessNetwork 或 configureEnvironmentNetwork，values 按参数路径填写 {value, allowOverride}，空对象清除覆盖。
部署节点使用 setProcessNode，id 为进程 ID，nodeId 为节点标识或 null。
职责放置使用 placeServiceInProcess，id 为职责 ID，processId 为已有或新进程 ID，processName 可选。先用 preview-process-move 核对影响。移除空进程使用 removeEmptyProcess，id 为进程 ID。
运行进程使用 setProcessEnvironment 引用已有环境，environmentId 为环境 ID 或 null。
TCP/WebSocket/HTTP 监听使用 configureEndpoint，id 为服务 ID，transport 为 tcp、websocket 或 http，enabled 为布尔值。host 为监听地址，port 为整数端口。security 可选 plaintext 或 tls。可用 endpointId 指定已有监听。
KCP 入口使用 configureKcpEndpoint，id 为服务 ID，enabled 为布尔值，host 为具体 IP，port 和 dataPort 分别为 TLS TCP 控制端口和 UDP 数据端口。
Redis 缓存实例使用 addRedisCache，外部 Redis 节点使用 configureRedisEndpoint 设置公开回环 endpoint。
PostgreSQL 实例使用 addPostgresqlRepository，外部节点使用 configurePostgresqlRepositoryTarget 设置 target 的 endpoint、database 和 table，清除用 null。
ClickHouse 只读视图实例使用 addClickHouseView。资源访问绑定使用 clickHouseView，并设置 view 对象中的公开目标、投影、匹配列和查询预算。
MongoDB 实例使用 addMongoRepository，外部节点使用 configureMongoRepositoryTarget 设置 target 的 endpoint 和 database，清除用 null。
Nacos 发现实例使用 addNacosDiscovery。以资源访问关系连接外部节点，并选择绑定 nacosPublication。
CSV 热刷新连接 Nacos 时使用 configurePortResource，选择 nacosCsvSnapshot 并以 snapshot 声明端点、命名空间、组、dataId 和读取期限。
外部节点使用 addDependency，type 使用目录标识，如 nacos、redis 或 postgresql；id 填写画板同规则分配的下一标识。
节点显示名称与说明使用 configureDependency，字段为 name 和 setting。
移除外部依赖节点使用 removeDependency。先移除所属端口及关联的运行关系，并预览一同移除的规划连线和保留的引用。
本地 Actor 执行域使用 addLocalActor，为所属本地职责单独设置线程、邮箱和关闭预算。
周期维护任务使用 addLocalPeriodicTask，设置触发间隔和关闭排空期限。
Quartz UTC 调度使用 addQuartzTask，再通过 configure 指定时间字段和关闭排空期限。
启动配置使用 addStartupConfig，材料由部署提供，蓝图只设置文件字节和条目预算。
CSV 启动表使用 addCsvConfig。setCsvConfigSchema 使用项目 ID 和 schema JSON 文本，清除用 null。
CSV 整包热重载使用 addCsvReload，表结构和启动读取预算沿用 CSV 配置。
本地日志使用 addLocalLog，各模块保存独立的有界记录历史。
日志采集模块使用 addLogCollector。两条端口关系分别通过 configurePortLogCollection 和 configurePortLogStorage 绑定。
Hadoop 归档使用 configurePortLogArchive，包含 HTTPS NameNode、DataNode 地址列表、专用目录及确认期限。
日志读取使用 configurePortLogQuery，选择认证主体、最大页长、期限及在途上限。
本地指标使用 addLocalMetrics，各模块保存独立的有界样本历史。
端口命令使用 addPort / configurePort / removePort / addPortLink / configurePortLink / removePortLink。
新建 HTTPS 类型化直连使用 connectHttpsOperation，id 为预期分配的关系 ID，source、target、providePort 为稳定 ID，binding 使用 configurePortRequest 的 HTTPS 结构，name 可选。
操作契约使用 addOperationContract / configureOperationContract / removeOperationContract，关系使用 configurePortRequest 设置或清除绑定。
数据作用域使用 addDataScope / removeDataScope，新持久域使用 addScopedServiceState 选择 dataScopeRef。
跨作用域迁移使用 saveScopeMigration / removeScopeMigration，预览使用 tool/preview_scope_migration.dart。
同机服务间帧请求选择 transport=tcp 或 websocket，route 包含 channel 和固定 port，可选两端材料别名。
异步回环 TCP 的请求绑定可通过 governance 设置 maxInFlight、rate 和 circuit。
固定或静态目录的异步回环 TCP 可通过 readRetry 声明只读重试预算。
类型化同进程或 Kafka 权威状态关系通过 stateOwner 声明 domainRef 及 commit 或 receipt。
异步 TCP 请求可设置 binding.routing=staticDirectory。无状态副本组使用 saveStatelessReplicaGroup / removeStatelessReplicaGroup，可选择 static-round-robin、nacos-round-robin 或 lease-round-robin，可声明 memberWeights（0 至 100）。
副本成员网络预算使用 configureReplicaMemberNetwork，id 为组 ID，memberId 为已声明成员，values 为参数路径与整数值，空对象清除。
Nacos 目录使用 configureNacosDirectoryTarget 配置外部节点，异步 TCP 关系设置 routing=nacosDirectory 和 discoveryRef。
自定义租约目录使用 configureLeaseRegistryTarget 配置目录节点，异步 TCP 关系设置 routing=leaseDirectory 和 discoveryRef。
租约目录的 target 可选填 watchCapacity 和 minRefreshMillis，分别启用快照等待和发布者显式刷新。
资源访问关系使用 configurePortResource，binding 的 kind 为 localCache、redisCacheBackend、postgresqlRepositoryBackend 或 mongoRepositoryBackend，清除用 null。
postgresqlRepositoryBackend 的 binding 可指定 table，沿用节点的地址和数据库；省略 table 使用节点默认表。
客户端入口关系使用 configurePortIngress，binding 为 {"kind":"listener"}，清除用 null。
HTTP 客户端入口的 binding 还需指定 http，例如 {"kind":"listener","http":{"method":"GET","path":"/status"}}。
指标观察关系使用 configurePortObservation，binding 为 {"kind":"prometheusHttp","port":0}，清除用 null。
日志出口关系使用 configurePortLogExport，binding 为 {"kind":"kafkaLog","topic":"observability.logs","queueCapacity":128,"deliveryTimeoutMillis":2000,"closeTimeoutMillis":5000}，清除用 null。
消息载荷使用 addMessagePayloadContract / configureMessagePayloadContract / removeMessagePayloadContract。
单向或发布订阅关系使用 configurePortMessage。同进程绑定指定 transport=inProcess、execution=async、delivery=at-most-once 及 deadlineMillis；Kafka 绑定选择 transport=kafka、execution=async、delivery=broker-redelivery、deadlineMillis 及关系的 viaRef。同一 Kafka 发布端口的各订阅共用节点与期限。
''';

/// 重放与桌面共用应用命令。生成和来源确认仍由各自现有入口负责。
Future<void> main(List<String> arguments) async {
  final addKafkaNode = arguments.length >= 3 &&
      const {'preview', 'migrate'}.contains(arguments.first) &&
      arguments.last == '--add-kafka-node';
  final args = addKafkaNode
      ? arguments.sublist(0, arguments.length - 1)
      : arguments;
  if (args.length == 1 && args.single == '--help') {
    stdout.write(_usage);
    return;
  }
  try {
    if (args.isEmpty ||
        args.length !=
            (switch (args.first) {
              'preview' => 2,
              'migrate' => 3,
              'prepare-otlp' || 'prepare-nacos' => 3,
              'apply-otlp' || 'apply-nacos' => 5,
              'preview-cache-batch' || 'preview-remove-dependency' => 3,
              'preview-move' => 4,
              'preview-process-move' => args.length == 5 ? 5 : 4,
              'replay' => 4,
              _ => 0
            })) {
      throw const FormatException('请使用 --help 查看参数。');
    }
    const files = BlueprintFileReader();
    const codec = BlueprintCodec();
    const editing = ModuleEditing();
    final migration = switch (args.first) {
      'prepare-otlp' || 'apply-otlp' => LegacyServiceModule.otlp,
      'prepare-nacos' || 'apply-nacos' => LegacyServiceModule.nacos,
      _ => null,
    };
    final input = await files.read(args[1], preserveUtf8Bom: migration != null);
    final source = codec.decode(input.startsWith('\uFEFF') ? input.substring(1) : input);
    final report = <String, Object?>{
      'inputSchema': source.schemaVersion,
      'inputSha256': sha256.convert(utf8.encode(input)).toString(),
    };
    if (migration != null) {
      await _migrateFrameworkModule(args, source, migration, report);
      return;
    }
    if (args.first == 'preview-remove-dependency') {
      final candidate = _removeExternalDependency(source, args[2]);
      final impact = ArchitectureRemovalImpact.between(source, candidate);
      stdout.writeln(jsonEncode({
        'status': 'preview',
        ...report,
        'removed': impact.removed.map((item) => item.id).toList(),
        'referenced': impact.referenced.map((item) => item.id).toList(),
        'requirements': impact.requirements.map((item) => item.id).toList(),
      }));
      return;
    }
    if (args.first == 'preview-move') {
      final preview = const ModuleOwnerMove().preview(source, args[2], args[3]);
      stdout.writeln(jsonEncode({
        'status': 'preview',
        ...report,
        'move': _moveReport(preview),
      }));
      return;
    }
    if (args.first == 'preview-process-move') {
      final preview = _previewProcessMove(
        source, args[2], args[3], args.length == 5 ? args[4] : null,
      );
      stdout.writeln(jsonEncode({
        'status': 'preview',
        ...report,
        'processMove': _processMoveReport(preview),
      }));
      return;
    }
    if (args.first == 'preview-cache-batch') {
      final input = await files.read(args[2]);
      final selection = jsonDecode(input);
      if (selection is! Map || LocalOperationsSchema.hasDuplicateKeys(input)) {
        throw const FormatException('批量配置预览需要无重复字段的 JSON 对象。');
      }
      final preview = _previewCacheBatch(source, selection,
          fields: const {'ids', 'values'});
      stdout.writeln(jsonEncode({
        'status': 'preview',
        ...report,
        'cacheBatch': _cacheBatchReport(preview),
      }));
      return;
    }
    final BlueprintDocument result;
    if (args.first == 'replay') {
      final commands = await files.read(args[2]);
      final steps = jsonDecode(commands);
      if (steps is! List) throw const FormatException('命令文件需要数组。');
      if (LocalOperationsSchema.hasDuplicateKeys(commands)) {
        throw const FormatException('命令文件不能包含重复的 JSON 字段。');
      }
      var document = source;
      final changes = <Map<String, Object>>[];
      final moves = <Map<String, Object>>[];
      final processMoves = <Map<String, Object>>[];
      final cacheBatches = <Map<String, Object>>[];
      report['commandsSha256'] =
          sha256.convert(utf8.encode(commands)).toString();
      for (final step in steps) {
        final revision = changes.length;
        if (step is! Map ||
            step['baseRevision'] is! int ||
            step['baseRevision'] != revision) {
          throw FormatException('命令的 baseRevision 已过期，当前修订为 $revision。');
        }
        if (step['op'] == 'configureCacheBatch') {
          final preview = _previewCacheBatch(document, step,
              fields: const {'op', 'baseRevision', 'ids', 'values'});
          final batch = _cacheBatchReport(preview);
          if (!preview.canApply) {
            stderr.writeln(jsonEncode({
              'status': 'refused',
              ...report,
              'cacheBatch': batch,
            }));
            exitCode = 1;
            return;
          }
          document = preview.accept(document);
          changes.add({'ids': preview.instances.keys.toList(), 'revision': revision + 1});
          cacheBatches.add({'revision': revision + 1, ...batch});
          continue;
        }
        final id = step['id'];
        if (id is! String) throw const FormatException('命令需要稳定 ID。');
        if (step['op'] == 'configureProcessNetwork' ||
            step['op'] == 'configureEnvironmentNetwork') {
          document = _editNetworkBudget(
            document, step, id,
            scope: step['op'] == 'configureEnvironmentNetwork'
                ? ScopeKind.environment : ScopeKind.deployment,
          );
        } else if (step['op'] == 'connectHttpsOperation') {
          document = _connectHttpsOperation(document, id, step);
        } else if (step['op'] == 'configureEndpoint') {
          document = _editFrameEndpoint(document, step, id);
        } else if (step['op'] == 'configureKcpEndpoint') {
          const fields = {'op', 'baseRevision', 'id', 'enabled', 'host', 'port', 'dataPort', 'endpointId'};
          final endpointId = step['endpointId'];
          final host = step['host'];
          final enabled = step['enabled'];
          final port = step['port'];
          final dataPort = step['dataPort'];
          if (!step.keys.every(fields.contains) || host is! String ||
              enabled is! bool || port is! int || dataPort is! int ||
              (endpointId != null && endpointId is! String)) {
            throw const FormatException('KCP 入口需要启用状态、监听 IP、控制端口及数据端口。');
          }
          document = const ServiceDesignEditing().configureEndpoint(
            document, roleId: id, transport: 'kcp', enabled: enabled,
            endpointId: endpointId as String?, host: host, port: port,
            dataPort: dataPort,
          );
        } else if (step['op'] == 'placeServiceInProcess') {
          const fields = {'op', 'baseRevision', 'id', 'processId', 'processName'};
          final target = step['processId'];
          final name = step['processName'];
          if (!step.keys.every(fields.contains) ||
              target is! String ||
              (step.containsKey('processName') && name is! String)) {
            throw const FormatException('职责放置命令需要职责 ID 和进程 ID，进程名称可选。');
          }
          final preview = _previewProcessMove(document, id, target, name as String?);
          document = preview.accept(document);
          processMoves.add({'revision': revision + 1, ..._processMoveReport(preview)});
        } else if (step['op'] == 'removeEmptyProcess') {
          if (step.length != 3) {
            throw const FormatException('移除空进程只需要进程 ID。');
          }
          try {
            document = const ServiceDesignEditing().removeEmptyProcess(document, processId: id);
          } on ProjectGenerationException catch (failure) {
            throw FormatException(failure.message);
          }
        } else if (step['op'] == 'setProcessNode') {
          const fields = {'op', 'baseRevision', 'id', 'nodeId'};
          final nodeId = step['nodeId'];
          if (step.length != fields.length ||
              !step.keys.every(fields.contains) ||
              (nodeId != null && nodeId is! String)) {
            throw const FormatException('部署节点命令需要进程 ID 及 nodeId 字段，清除用 null。');
          }
          try {
            document = const ServiceDesignEditing()
                .setProcessNode(document, processId: id, nodeId: nodeId as String?);
          } on ProjectGenerationException catch (failure) {
            throw FormatException(failure.message);
          }
        } else if (step['op'] == 'setProcessEnvironment') {
          const fields = {'op', 'baseRevision', 'id', 'environmentId'};
          final environment = step['environmentId'];
          if (step.length != fields.length || !step.keys.every(fields.contains) ||
              (environment != null && environment is! String)) {
            throw const FormatException('运行环境命令需要进程 ID 及 environmentId 字段，清除用 null。');
          }
          document = ServiceProcessEnvironment.assign(
            document, id, environment as String?, base: document,
          );
        } else if (step['op'] == 'setCsvConfigSchema') {
          const fields = {'op', 'baseRevision', 'id', 'schema'};
          final raw = step['schema'];
          if (id != document.project.id || step.length != fields.length ||
              !step.keys.every(fields.contains) || (raw != null && raw is! String)) {
            throw const FormatException('CSV 表结构命令需要项目 ID 和 schema JSON 文本，清除用 null。');
          }
          try {
            final schema = raw is String ? ConfigCsvSchema.parse(raw) : null;
            document = const ServiceCsvSchemaEditing().apply(document, schema, base: document);
          } on ProjectGenerationException catch (failure) {
            throw FormatException(failure.message);
          }
        } else if (step['op'] == 'addDependency') {
          const fields = {'op', 'baseRevision', 'id', 'type'};
          final type = ArchitectureDependency.values
              .where((item) => item.name == step['type']).firstOrNull;
          if (step.length != fields.length || !step.keys.every(fields.contains) ||
              type == null) {
            throw const FormatException('添加外部节点需要选择目录中的依赖类型。');
          }
          final updated = const ArchitectureDependencyEditing().add(document, type);
          final allocated = updated.architecture.components.last.id;
          if (id != allocated) {
            throw FormatException('外部节点标识已变化。当前可分配标识为 $allocated。');
          }
          document = updated;
        } else if (step['op'] == 'configureDependency') {
          const fields = {'op', 'baseRevision', 'id', 'name', 'setting'};
          final node = document.architecture.components
              .where((object) => object.id == id).singleOrNull;
          final name = step['name'];
          final setting = step['setting'];
          if (step.length != fields.length || !step.keys.every(fields.contains) ||
              node == null || ArchitectureDependency.read(node) == null ||
              name is! String || setting is! String) {
            throw const FormatException('请选择唯一外部节点并填写名称及说明。');
          }
          document = const ArchitectureDependencyEditing().update(document, id, name, setting);
        } else if (step['op'] == 'removeDependency') {
          const fields = {'op', 'baseRevision', 'id'};
          if (step.length != fields.length || !step.keys.every(fields.contains)) {
            throw const FormatException('移除外部节点需要唯一标识。');
          }
          document = _removeExternalDependency(document, id);
        } else if (step['op'] == 'configureRedisEndpoint') {
          const fields = {'op', 'baseRevision', 'id', 'endpoint'};
          final address = step['endpoint'];
          if (step.length != fields.length || !step.keys.every(fields.contains) || address is! String) {
            throw const FormatException('Redis 节点地址命令需要明确的 endpoint。');
          }
          document = const ArchitectureDependencyEditing().configureRedisEndpoint(document, id, address);
        } else if (step['op'] == 'configurePostgresqlRepositoryTarget') {
          const fields = {'op', 'baseRevision', 'id', 'target'};
          final rawTarget = step['target'];
          final target = PostgresqlRepositoryTarget.read(rawTarget);
          if (step.length != fields.length || !step.keys.every(fields.contains) ||
              (rawTarget != null && target == null)) {
            throw const FormatException('PostgreSQL 目标需要回环 endpoint、database 和 table。');
          }
          document = const ArchitectureDependencyEditing().configurePostgresqlRepositoryTarget(document, id, target);
        } else if (step['op'] == 'configureMongoRepositoryTarget') {
          const fields = {'op', 'baseRevision', 'id', 'target'};
          final rawTarget = step['target'];
          final target = MongoRepositoryTarget.read(rawTarget);
          if (step.length != fields.length || !step.keys.every(fields.contains) ||
              (rawTarget != null && target == null)) {
            throw const FormatException('MongoDB 目标需要回环 endpoint 和业务 database。');
          }
          document = const ArchitectureDependencyEditing().configureMongoRepositoryTarget(document, id, target);
        } else if (step['op'] == 'configureNacosDirectoryTarget') {
          const fields = {'op', 'baseRevision', 'id', 'target'};
          final raw = step['target'];
          final target = NacosDirectoryTarget.read(raw);
          if (step.length != fields.length || !step.keys.every(fields.contains) ||
              (raw != null && target == null)) {
            throw const FormatException('Nacos 目录需要 serverAddr 与 namespace。');
          }
          document = const ArchitectureDependencyEditing()
              .configureNacosDirectoryTarget(document, id, target);
        } else if (step['op'] == 'configureLeaseRegistryTarget') {
          const fields = {'op', 'baseRevision', 'id', 'target'};
          final raw = step['target'];
          final target = LeaseRegistryTarget.read(raw);
          if (step.length != fields.length || !step.keys.every(fields.contains) ||
              (raw != null && target == null)) {
            throw const FormatException('租约目录需要回环地址、租期、心跳周期和请求期限。');
          }
          document = const ArchitectureDependencyEditing()
              .configureLeaseRegistryTarget(document, id, target);
        } else if (step['op'] == 'configureReplicaMemberNetwork') {
          const fields = {'op', 'baseRevision', 'id', 'memberId', 'values'};
          final member = step['memberId'];
          if (step.length != fields.length || !step.keys.every(fields.contains) ||
              member is! String) {
            throw const FormatException('成员网络预算需要副本组 ID、memberId 和 values。');
          }
          document = const StatelessReplicaGroupEditing().configureMemberNetwork(
            document, id, member,
            StatelessReplicaGroup.readMemberNetworkBudget(step['values']),
            base: document,
          );
        } else if (step['op'] == 'saveStatelessReplicaGroup' ||
            step['op'] == 'removeStatelessReplicaGroup') {
          const base = {'op', 'baseRevision', 'id'};
          final saving = step['op'] == 'saveStatelessReplicaGroup';
          final fields = saving
              ? {...base, 'name', 'deploymentRef', 'members',
                  if (step.containsKey('policy')) 'policy',
                  if (step.containsKey('memberWeights')) 'memberWeights'}
              : base;
          if (step.length != fields.length || !step.keys.every(fields.contains)) {
            throw const FormatException('副本组命令存在缺失字段或未知字段。');
          }
          final group = switch (step) {
            {'name': final String name, 'deploymentRef': final String deployment,
              'members': final List members} when members.every((member) => member is String) =>
                StatelessReplicaGroup(id, name, deployment, members.cast<String>(),
                    routing: step.containsKey('policy')
                        ? StatelessReplicaRouting.fromWire(step['policy'])
                        : StatelessReplicaRouting.staticDirectory,
                    memberWeights: step.containsKey('memberWeights')
                        ? StatelessReplicaGroup.readWeights(step['memberWeights'])
                        : const {}),
            _ when !saving => null,
            _ => throw const FormatException('副本组需要名称、部署进程和成员 ID 列表。'),
          };
          document = const StatelessReplicaGroupEditing()
              .apply(document, id, group, base: document);
        } else if (step['op'] == 'saveScopeMigration' ||
            step['op'] == 'removeScopeMigration') {
          document = _editScopeMigration(document, step, id);
        } else if (step['op'] == 'addDataScope' ||
            step['op'] == 'removeDataScope' ||
            step['op'] == 'addScopedServiceState') {
          document = _editDataScope(document, step, id);
        } else if (step['op'] == 'moveModule') {
          const keys = {'op', 'baseRevision', 'id', 'ownerRef'};
          final owner = step['ownerRef'];
          if (owner is! String ||
              step.length != keys.length ||
              !step.keys.every(keys.contains)) {
            throw const FormatException('移动模块需要目标职责 ownerRef。');
          }
          final preview = const ModuleOwnerMove().preview(document, id, owner);
          final move = _moveReport(preview);
          if (!preview.canApply) {
            stderr.writeln(jsonEncode({
              'status': 'refused',
              ...report,
              'move': move,
            }));
            exitCode = 1;
            return;
          }
          document = preview.accept(document);
          moves.add({'revision': revision + 1, ...move});
        } else {
          final portCommand = decodePortEdit(step, id);
          document = portCommand == null
              ? editing.apply(document, _command(step), base: document)
              : const ArchitecturePortEditing()
                  .apply(document, portCommand, base: document);
        }
        changes.add({'id': id, 'revision': revision + 1});
      }
      report['changes'] = changes;
      if (moves.isNotEmpty) report['moduleMoves'] = moves;
      if (processMoves.isNotEmpty) report['processMoves'] = processMoves;
      if (cacheBatches.isNotEmpty) report['cacheBatches'] = cacheBatches;
      result = document;
    } else {
      final preview = editing.previewMigration(source, addKafkaNode: addKafkaNode);
      report['idMapping'] = preview.cacheIds;
      if (preview.needsKafkaNode) report['needsKafkaNode'] = true;
      if (preview.addedKafkaNode case final node?) report['addedKafkaNode'] = node;
      if (preview.upgraded == null) {
        stderr.writeln(jsonEncode({
          'status': 'refused',
          ...report,
          'diagnostics':
              preview.diagnostics.map((item) => item.toJson()).toList(),
        }));
        exitCode = 1;
        return;
      }
      result = preview.upgraded!;
    }
    final encoded = codec.encode(result);
    final plan = ServiceAssemblyPlan.resolve(result);
    final processBudgets = result.architecture.deployments
        .where((process) => result.configuration.any((value) =>
            ServiceProcessNetworkBudget.isDeclaration(value) &&
            value.scopeRef == process.id))
        .toList();
    final environmentBudgets = result.configuration
        .where(ServiceProcessNetworkBudget.isEnvironmentDeclaration)
        .map((value) => value.scopeRef)
        .whereType<String>()
        .toSet();
    final processEnvironments = {
      if (result.schemaVersion == ModuleInstanceSpec.schemaVersion)
        for (final process in result.architecture.deployments)
          if (ServiceProcessEnvironment.forProcess(result.architecture, process)
              case final environment?)
            process.id: environment.id,
    };
    if (args.first != 'preview') {
      await const BlueprintFileWriter().write(args.last, encoded);
    }
    stdout.writeln(jsonEncode({
      'status': args.first == 'preview' ? 'preview' : 'applied',
      ...report,
      'outputSchema': result.schemaVersion,
      'outputSha256': sha256.convert(utf8.encode(encoded)).toString(),
      'modules': plan.localCacheModules.map((item) => item.toJson()).toList(),
      if (processBudgets.isNotEmpty)
        'processNetworkBudgets': [
          for (final process in processBudgets)
            {
              'processId': process.id,
              'roles': _budgetRoles(result, plan, process.id, ScopeKind.deployment),
            },
        ],
      if (processEnvironments.isNotEmpty) 'processEnvironments': processEnvironments,
      if (environmentBudgets.isNotEmpty)
        'environmentNetworkBudgets': [
          for (final id in environmentBudgets)
            {
              'environmentId': id,
              'roles': _budgetRoles(result, plan, id, ScopeKind.environment),
            },
        ],
      if (plan.statelessReplicas.isNotEmpty)
        'statelessReplicaGroups': plan.statelessReplicas.map((item) => item.toJson()).toList(),
      if (plan.nacosDirectDirectories.isNotEmpty)
        'nacosDirectDirectories': plan.nacosDirectDirectories.map((role, node) => MapEntry(role, node.toJson())),
      if (plan.leaseDirectories.isNotEmpty)
        'leaseDirectories': plan.leaseDirectories.map((directory) => directory.toJson()).toList(),
      if (plan.redisCacheModules.isNotEmpty)
        'redisCacheModules': plan.redisCacheModules.map((item) => item.toJson()).toList(),
      if (plan.postgresqlRepositoryModules.isNotEmpty)
        'postgresqlRepositoryModules': plan.postgresqlRepositoryModules.map((item) => item.toJson()).toList(),
      if (plan.mongoRepositoryModules.isNotEmpty)
        'mongoRepositoryModules': plan.mongoRepositoryModules.map((item) => item.toJson()).toList(),
      if (plan.localActorModules.isNotEmpty)
        'localActorModules': plan.localActorModules.map((item) => item.toJson()).toList(),
      if (plan.localPeriodicTaskModules.isNotEmpty)
        'localPeriodicTaskModules': plan.localPeriodicTaskModules.map((item) => item.toJson()).toList(),
      if (plan.startupConfigModules.isNotEmpty)
        'startupConfigModules': plan.startupConfigModules.map((item) => item.toJson()).toList(),
      if (plan.csvConfigModules.isNotEmpty)
        'csvConfigModules': plan.csvConfigModules.map((item) => item.toJson()).toList(),
      if (plan.localLogModules.isNotEmpty)
        'localLogModules': plan.localLogModules.map((item) => item.toJson()).toList(),
      if (plan.logCollectors.isNotEmpty)
        'logCollectors': [for (final item in plan.logCollectors) item.toJson(plan.processFor(item.module.ownerRef))],
      if (plan.logQueries.isNotEmpty)
        'logQueries': [for (final item in plan.logQueries) item.toJson(plan.processFor(item.service))],
      if (plan.localMetricsModules.isNotEmpty)
        'localMetricsModules': plan.localMetricsModules.map((item) => item.toJson()).toList(),
      if (plan.localCacheAccesses.isNotEmpty)
        'resourceAccesses':
            plan.localCacheAccesses.map((item) => item.toJson()).toList(),
      if (result.architecture.moduleInstances
          .any((item) => item.isPlanningOnly))
        'planningModules': [
          for (final item in result.architecture.moduleInstances)
            if (item.isPlanningOnly) item.toJson(),
        ],
      if (result.architecture.moduleInstances
          .any((item) => item.isRequestPortModule))
        'requestPortModules': [
          for (final item in result.architecture.moduleInstances)
            if (item.isRequestPortModule) item.toJson(),
        ],
      if (result.architecture.moduleInstances
          .any((item) => item.isMessagePortModule))
        'messagePortModules': [
          for (final item in result.architecture.moduleInstances)
            if (item.isMessagePortModule) item.toJson(),
        ],
      if (result.architecture.ports.isNotEmpty)
        'ports':
            result.architecture.ports.map((port) => port.toJson()).toList(),
      if (result.architecture.links.any(ArchitecturePortLink.isDeclared))
        'portLinks': result.architecture.links
            .where(ArchitecturePortLink.isDeclared)
            .map((link) => link.toJson())
            .toList(),
      if (result.architecture.protocols.any(OperationContract.isDeclared))
        'operationContracts': result.architecture.protocols
            .where(OperationContract.isDeclared)
            .map((protocol) => protocol.toJson())
            .toList(),
      if (result.architecture.protocols.any(MessagePayloadContract.isDeclared))
        'messagePayloadContracts': result.architecture.protocols
            .where(MessagePayloadContract.isDeclared)
            .map((protocol) => protocol.toJson())
            .toList(),
      'diagnostics': plan.diagnostics.map((item) => item.toJson()).toList(),
      'runtimeVerifiedByThisCommand': false,
    }));
  } on Object catch (failure) {
    stderr.writeln(jsonEncode({
      'status': 'refused',
      'failureType': failure.runtimeType.toString(),
      // JSON 解码异常可能包含原文，除共享命令诊断外使用固定说明。
      'message': failure is FormatException && failure.source == null
          ? failure.message
          : '请核对蓝图、命令文件及未使用的新输出路径。',
    }));
    exitCode = 1;
  }
}

Future<void> _migrateFrameworkModule(List<String> args, BlueprintDocument source,
    LegacyServiceModule kind, Map<String, Object?> report) async {
  final preview = const ServiceFrameworkMigration().preview(source, args[2], kind);
  final encoded = const BlueprintCodec().encode(preview.accept(source));
  final bytes = utf8.encode(encoded);
  if (bytes.length > BlueprintFileReader.maximumBytes) {
    throw const FormatException('迁移蓝图超过 4 MiB。');
  }
  final outputSha256 = sha256.convert(bytes).toString();
  final confirmation = sha256.convert(utf8.encode(jsonEncode([
    'service-${kind.name}-module-v1', report['inputSha256'], args[2], outputSha256,
  ]))).toString();
  final applying = args.first.startsWith('apply-');
  if (applying) {
    if (args[3] != confirmation) {
      throw FormatException('蓝图或迁移目标已变化，请重新预览${kind.label}迁移。');
    }
    final output = File(args.last);
    await output.create(exclusive: true);
    try {
      await output.writeAsBytes(bytes, flush: true);
    } on FileSystemException {
      await output.delete();
      rethrow;
    }
  }
  stdout.writeln(jsonEncode({
    'status': applying ? 'applied' : 'preview',
    ...report,
    'confirmationId': confirmation,
    'outputSha256': outputSha256,
    'migration': preview.toJson(),
  }));
}

LocalCacheBatchPreview _previewCacheBatch(
  BlueprintDocument document,
  Map<dynamic, dynamic> input, {
  required Set<String> fields,
}) {
  final ids = input['ids'];
  final values = input['values'];
  if (input.length != fields.length ||
      !input.keys.every(fields.contains) ||
      ids is! List ||
      ids.any((id) => id is! String) ||
      values is! Map ||
      values.entries.any((entry) =>
          entry.key is! String || (entry.value != null && entry.value is! int))) {
    throw const FormatException('批量配置需要 ids 数组，values 只接受整数或 null。');
  }
  return const LocalCacheBatchEdit().preview(
      document, ids.cast<String>(), Map<String, int?>.from(values));
}

Map<String, Object> _cacheBatchReport(LocalCacheBatchPreview preview) => {
      'canApply': preview.canApply,
      'differentCurrentValues': [
        for (final path in preview.instances.values
            .expand((item) => item.before.keys)
            .toSet())
          if (preview.currentValuesDiffer(path)) path,
      ],
      'instances': {
        for (final entry in preview.instances.entries)
          entry.key: {
            'ownerRef': entry.value.ownerRef,
            'before': entry.value.before.map((key, value) => MapEntry(key, value.toJson())),
            'after': entry.value.after.map((key, value) => MapEntry(key, value.toJson())),
          },
      },
      'diagnostics': preview.diagnostics.map((item) => item.toJson()).toList(),
    };

ServiceProcessMovePreview _previewProcessMove(
  BlueprintDocument blueprint, String id, String processId, String? processName,
) {
  try {
    return const ServiceProcessMove().preview(
      blueprint, roleId: id, processId: processId,
      processName: processName ?? '服务进程',
    );
  } on ProjectGenerationException catch (failure) {
    throw FormatException(failure.message);
  }
}

Map<String, Object> _processMoveReport(ServiceProcessMovePreview preview) => {
  'changed': preview.changed,
  'roleId': preview.roleId,
  'sourceProcesses': preview.sources.map((item) => item.id).toList(),
  'targetProcess': preview.target.id,
  'affectedLinks': preview.affectedLinks,
  'parameters': {
    for (final entry in preview.parameters.entries)
      entry.key: {
        'before': entry.value.before?.toJson(),
        'after': entry.value.after?.toJson(),
        'allowedOverrideBefore': entry.value.before?.allowsOverride,
        'allowedOverrideAfter': entry.value.after?.allowsOverride,
      },
  },
  'newBlockers': preview.newBlockers.map((item) => item.toJson()).toList(),
};

Map<String, Object> _moveReport(ModuleOwnerMovePreview preview) => {
      'moduleId': preview.module.id,
      'fromOwnerRef': preview.module.ownerRef,
      'ownerRef': preview.targetOwner,
      'affectedLinks': preview.affectedLinks,
      'before': {
        for (final entry in preview.before.entries)
          entry.key: entry.value.toJson(),
      },
      'after': {
        for (final entry in preview.after.entries)
          entry.key: entry.value.toJson(),
      },
      'canApply': preview.canApply,
      'diagnostics': preview.diagnostics.map((item) => item.toJson()).toList(),
    };

List<Map<String, Object>> _budgetRoles(
  BlueprintDocument document,
  ServiceAssemblyPlan plan,
  String id,
  ScopeKind scope,
) => [
  for (final role in ServiceProcessNetworkBudget.consumers(document, id, scope: scope))
    {
      'id': role.id,
      'effective': {
        for (final path in ServiceProcessNetworkBudget.paths)
          if (plan.configurations[role.id]?.values[path] case final value?)
            path: value.toJson(),
      },
    },
];

BlueprintDocument _editFrameEndpoint(
    BlueprintDocument document, Map<dynamic, dynamic> step, String roleId) {
  const fields = {
    'op', 'baseRevision', 'id', 'transport', 'enabled', 'host', 'port',
    'security', 'endpointId',
  };
  final transport = step['transport'];
  final enabled = step['enabled'];
  final host = step['host'];
  final port = step['port'];
  final endpointId = step['endpointId'];
  if (!step.keys.every(fields.contains) ||
      transport is! String ||
      !const {'tcp', 'websocket', 'http'}.contains(transport) ||
      enabled is! bool ||
      host is! String ||
      port is! int ||
      (endpointId != null && endpointId is! String)) {
    throw const FormatException('TCP/WebSocket/HTTP 监听命令需要传输方式、启用状态、地址和整数端口。');
  }
  final security = switch (step['security']) {
    'plaintext' => ServiceEndpointSecurity.plaintext,
    'tls' => ServiceEndpointSecurity.tls,
    null when !step.containsKey('security') => null,
    _ => throw const FormatException('监听保护必须显式选择 plaintext 或 tls。'),
  };
  try {
    return const ServiceDesignEditing().configureEndpoint(
      document,
      roleId: roleId,
      transport: transport,
      enabled: enabled,
      endpointId: endpointId as String?,
      security: security,
      host: host,
      port: port,
    );
  } on ProjectGenerationException catch (failure) {
    throw FormatException(failure.message);
  }
}

BlueprintDocument _editNetworkBudget(
    BlueprintDocument document, Map<dynamic, dynamic> step, String id,
    {required ScopeKind scope}) {
  const fields = {'op', 'baseRevision', 'id', 'values'};
  final input = step['values'];
  if (step.length != fields.length ||
      !step.keys.every(fields.contains) ||
      input is! Map) {
    throw const FormatException('网络预算命令需要明确的作用域 ID 和 values 对象。');
  }
  final values = <String, ({int value, bool allowOverride})>{};
  for (final entry in input.entries) {
    final setting = entry.value;
    if (entry.key is! String ||
        setting is! Map ||
        setting.length != 2 ||
        setting['value'] is! int ||
        setting['allowOverride'] is! bool) {
      throw const FormatException('网络预算值需要整数 value 和布尔 allowOverride。');
    }
    values[entry.key as String] = (
      value: setting['value'] as int,
      allowOverride: setting['allowOverride'] as bool,
    );
  }
  return ServiceProcessNetworkBudget.apply(
    document, id, values, base: document, scope: scope,
  );
}

ModuleEdit _command(Map<dynamic, dynamic> step) {
  const base = {'op', 'baseRevision', 'id'};
  final fields = switch (step['op']) {
    'add' || 'addPlanningModule' || 'addRequestPortModule' || 'addRedisCache' || 'addPostgresqlRepository' || 'addMongoRepository' || 'addNacosDiscovery' || 'addLocalActor' || 'addLocalPeriodicTask' || 'addQuartzTask' || 'addStartupConfig' || 'addLocalMetrics' || 'addLocalLog' || 'addLogCollector' || 'addCsvConfig' || 'addCsvReload' || 'addClickHouseView' =>
      {...base, 'ownerRef', 'name'},
    'renamePlanningModule' => {...base, 'name'},
    'configure' => {...base, 'values'},
    'remove' || 'bindRequestPortModule' || 'bindMessagePortModule' => base,
    _ => const <String>{},
  };
  if (step.length != fields.length || !step.keys.every(fields.contains)) {
    throw const FormatException('存在未知命令或缺失字段。');
  }
  return switch (step) {
    {
      'op': 'add',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddCacheModule(id, ownerRef: owner, name: name),
    {
      'op': 'addRedisCache',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddRedisCacheModule(id, ownerRef: owner, name: name),
    {
      'op': 'addPostgresqlRepository',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddPostgresqlRepositoryModule(id, ownerRef: owner, name: name),
    {
      'op': 'addClickHouseView',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddClickHouseViewModule(id, ownerRef: owner, name: name),
    {
      'op': 'addMongoRepository',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddMongoRepositoryModule(id, ownerRef: owner, name: name),
    {
      'op': 'addNacosDiscovery',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddNacosDiscoveryModule(id, ownerRef: owner, name: name),
    {
      'op': 'addLocalActor',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddLocalActorModule(id, ownerRef: owner, name: name),
    {
      'op': 'addLocalPeriodicTask',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddLocalPeriodicTaskModule(id, ownerRef: owner, name: name),
    {
      'op': 'addQuartzTask',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddLocalPeriodicTaskModule(id, ownerRef: owner, name: name, quartz: true),
    {
      'op': 'addStartupConfig',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddStartupConfigModule(id, ownerRef: owner, name: name),
    {
      'op': final String operation,
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } when operation == 'addCsvConfig' || operation == 'addCsvReload' =>
      AddCsvConfigModule(id, ownerRef: owner, name: name, reload: operation == 'addCsvReload'),
    {
      'op': 'addLocalLog',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddLocalLogModule(id, ownerRef: owner, name: name),
    {
      'op': 'addLogCollector',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } => AddLogCollectorModule(id, ownerRef: owner, name: name),
    {
      'op': 'addLocalMetrics',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddLocalMetricsModule(id, ownerRef: owner, name: name),
    {
      'op': 'addPlanningModule',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddPlanningModule(id, ownerRef: owner, name: name),
    {
      'op': 'addRequestPortModule',
      'id': final String id,
      'ownerRef': final String owner,
      'name': final String name
    } =>
      AddRequestPortModule(id, ownerRef: owner, name: name),
    {'op': 'bindRequestPortModule', 'id': final String id} =>
      BindRequestPortModule(id),
    {'op': 'bindMessagePortModule', 'id': final String id} =>
      BindMessagePortModule(id),
    {
      'op': 'renamePlanningModule',
      'id': final String id,
      'name': final String name
    } =>
      RenamePlanningModule(id, name: name),
    {'op': 'configure', 'id': final String id, 'values': final Map values}
        when values.entries
            .every((entry) => entry.key is String && entry.value is int) =>
      ConfigureModule(id, Map<String, int>.from(values)),
    {'op': 'remove', 'id': final String id} => RemoveModule(id),
    _ => throw const FormatException('命令字段类型无效。'),
  };
}

BlueprintDocument _removeExternalDependency(BlueprintDocument source, String id) {
  try {
    return const ArchitectureDependencyEditing().removeExternal(source, id);
  } on ProjectGenerationException catch (failure) {
    throw FormatException(failure.message);
  }
}

BlueprintDocument _editDataScope(
    BlueprintDocument document, Map step, String id) {
  const base = {'op', 'baseRevision', 'id'};
  final fields = switch (step['op']) {
    'addDataScope' => {...base, 'name', 'kind', 'namespace'},
    'addScopedServiceState' => {...base, 'owner', 'name', 'dataScopeRef'},
    _ => base,
  };
  if (step.length != fields.length || !step.keys.every(fields.contains)) {
    throw const FormatException('数据作用域命令存在缺失字段或未知字段。');
  }
  return switch (step) {
    {
      'op': 'addDataScope',
      'name': final String name,
      'kind': final String kind,
      'namespace': final String namespace,
    } => const DataScopeEditing().add(document,
        id: id,
        name: name,
        kind: DataScopeKind.values.byName(kind),
        namespace: namespace),
    {'op': 'removeDataScope'} => const DataScopeEditing().remove(document, id),
    {
      'op': 'addScopedServiceState',
      'owner': final String owner,
      'name': final String name,
      'dataScopeRef': final String scope,
    } => _addScopedState(document, id, owner, name, scope),
    _ => throw const FormatException('数据作用域命令字段类型不合法。'),
  };
}

BlueprintDocument _addScopedState(
    BlueprintDocument document, String id, String owner, String name, String scope) {
  final next = const ServiceStateEditing().add(document,
      owner: owner, name: name, dataScopeRef: scope);
  if (next.architecture.dataDomains.last.id != id) {
    throw const FormatException('预期的持久状态标识与当前设计分配结果不一致。');
  }
  return next;
}

BlueprintDocument _editScopeMigration(
    BlueprintDocument document, Map step, String id) {
  const editing = ScopeMigrationEditing();
  if (step['op'] == 'removeScopeMigration' && step.length == 3) {
    return editing.remove(document, id);
  }
  if (step['op'] == 'saveScopeMigration' && step.length == 4) {
    final migration = ScopeMigrationSpec.fromJson(step['migration']);
    if (migration.id == id) return editing.save(document, migration);
  }
  throw const FormatException('迁移命令需要一致的迁移标识及完整声明。');
}

BlueprintDocument _connectHttpsOperation(
    BlueprintDocument document, String id, Map step) {
  const keys = {'op', 'baseRevision', 'id', 'source', 'target', 'providePort', 'binding', 'name'};
  final source = step['source'];
  final target = step['target'];
  final port = step['providePort'];
  final name = step['name'] ?? '';
  if (!step.keys.every(keys.contains) || source is! String || target is! String ||
      port is! String || name is! String) {
    throw const FormatException('HTTPS 直连需要两端职责、提供端口和请求配置。');
  }
  final next = const ServiceOperationLinkEditing().connect(document,
      source: source, target: target, providePortIds: {port}, name: name,
      transport: ServiceCallTransport.https,
      httpsBinding: PortRequestBinding.fromJson(step['binding']));
  final allocated = next.architecture.links.last.id;
  if (allocated != id) throw FormatException('关系标识已变化，当前可分配标识为 $allocated。');
  return next;
}
