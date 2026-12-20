import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'account_server_templates.dart';
import 'account_room_lifecycle_support.dart';
import 'account_process_lifecycle.dart';
import 'account_room_template.dart';
import 'account_test_template.dart';
import 'repository_project_renderer.dart';
import 'repository_source_snapshot.dart';
import 'room_lifecycle_renderer.dart';
import 'wallet_renderer_support.dart';
import 'wallet_outbox_admin_template.dart';
import 'wallet_outbox_test_template.dart';
import 'generated_diagnostic_logging.dart';

/// PostgreSQL 账号、Redis token 与真实仓库房间的组合装配。
class AccountProjectRenderer implements ProjectRendererPort {
  final RepositorySourceSnapshot snapshot;
  final bool compositionBase;
  const AccountProjectRenderer(this.snapshot, {this.compositionBase = false});

  @override
  GeneratedProject render(BlueprintDocument blueprint, CompositionPlan plan,
      CatalogSnapshot catalog) {
    final wallet = usesWalletLedger(blueprint);
    final delivery = usesWalletOutboxDelivery(blueprint);
    final profileId = delivery
        ? walletOutboxDeliveryProfileId
        : wallet
            ? walletLedgerProfileId
            : accountRoomProfileId;
    _requireModules(wallet, delivery);
    final base = RepositoryProjectRenderer(
            snapshot: snapshot, recipe: const FirstBatchProjectRenderer())
        .render(blueprint, plan, catalog);
    final ttl = const RuntimeProfileSupport().sessionTtlMillis(blueprint);
    final namespace = sha256
        .convert(utf8.encode(blueprint.project.id))
        .toString()
        .substring(0, 24);
    final refs = blueprint.requirements.nodes.map((node) => node.id).toList();
    GeneratedProjectFile file(
            String name, String contents) =>
        GeneratedProjectFile(
            path: name,
            contents: contents
                .replaceAll('@TTL@', '$ttl')
                .replaceAll('@NAMESPACE@', namespace),
            sourceRef: 'repository.account-room',
            requirementRefs: refs);
    final replacements =
        _replacements(blueprint, ttl, namespace, profileId, wallet, delivery);
    final files = <GeneratedProjectFile>[
      for (final item in base.files)
        if (item.path != 'reports/file-ownership.json' &&
            !item.path.startsWith('src/test/') &&
            item.path != 'verification/dependency-lock.json')
          replacements.containsKey(item.path) ||
                  item.path.endsWith('/Room.java')
              ? file(
                  item.path,
                  replacements[item.path] ??
                      (item.path.endsWith('/Room.java')
                          ? _room(item.contents)
                          : item.contents))
              : item,
      file('src/main/java/group/zn/zero/prototype/LoginServer.java',
          accountRoomLoginLifecycleTemplate()),
      file('src/main/java/group/zn/zero/prototype/ServerEndpoint.java',
          accountRoomEndpointLifecycleTemplate()),
      file('src/main/java/group/zn/zero/prototype/RuntimeResources.java',
          accountRuntimeTemplate),
      file('src/main/java/group/zn/zero/prototype/AccountServerProcess.java',
          accountServerProcessJava),
      if (!compositionBase)
        file('src/main/java/group/zn/zero/prototype/ShutdownActions.java',
            accountRoomShutdownTemplate),
      file(
          'src/test/java/group/zn/zero/prototype/AccountLifecycleContractTest.java',
          accountLifecycleContractJava),
      file('src/main/java/group/zn/zero/prototype/AuthResponses.java',
          accountResponsesTemplate),
      file('src/main/java/group/zn/zero/prototype/MongoGamePersistence.java',
          mongoGamePersistenceTemplate),
      if (delivery)
        file('src/main/java/group/zn/zero/prototype/WalletOutboxRuntime.java',
            walletOutboxRuntimeTemplate),
      if (delivery)
        file('src/main/java/group/zn/zero/prototype/WalletOutboxAdmin.java',
            walletOutboxAdminTemplate),
      if (delivery)
        file(
            'src/test/java/group/zn/zero/prototype/WalletOutboxProcessTest.java',
            walletOutboxTestTemplate),
      if (delivery)
        file('observability/wallet-outbox-alerts.yaml', walletOutboxAlerts),
      file('src/test/java/group/zn/zero/prototype/AccountRoomTest.java',
          accountRoomTestTemplate),
      file('contracts/identity-access.json',
          _identityContract(ttl, wallet, delivery)),
      file(
          'verification/dependency-lock.json',
          jsonEncode({
            'source': 'reports/repository-source.json',
            'externalDependencies': snapshot.externalDependencies
                .map((item) => item.toJson())
                .toList(),
            'applicationVersions': {
              'netty': repositoryNettyVersion,
              'jackson': '2.22.4',
              'junit': '6.1.3'
            },
            'repository': 'https://repo.maven.apache.org/maven2/',
          })),
    ];
    if (wallet) {
      files
          .add(file('contracts/wallet-ledger.json', _walletContract(delivery)));
    }
    if (delivery) {
      files.add(
          file('contracts/wallet-outbox-kafka.json', _walletOutboxContract()));
    }
    final runtimeFiles = wallet
        ? bindWalletRuntime(files, delivery: delivery)
        : List<GeneratedProjectFile>.from(files);
    files.clear();
    files.addAll(runtimeFiles);
    if (!compositionBase) {
      _appendAccountDiagnostics(files, file, profileId, delivery: delivery);
    }
    files.add(file(
        'reports/file-ownership.json',
        jsonEncode({
          'schema': 'zero.prototype.file-ownership',
          'schemaVersion': '1.0.0',
          'files': [
            for (final item in files)
              {
                'path': item.path,
                'owner': item.owner.name,
                'sourceRef': item.sourceRef,
                'requirementRefs': item.requirementRefs,
                'conflictPolicy': 'fail'
              }
          ],
        })));
    return GeneratedProject(
        projectId: blueprint.project.id, profileId: profileId, files: files);
  }

  /// 复用已锁定的第三方日志绑定；组合外层已有同一贡献，基座不可重复装配。
  void _appendAccountDiagnostics(List<GeneratedProjectFile> files,
      GeneratedProjectFile Function(String, String) file, String profile,
      {required bool delivery}) {
    for (var index = 0; index < files.length; index++) {
      final item = files[index];
      if (item.path == 'pom.xml') {
        files[index] = file(item.path, withDiagnosticLogging(item.contents));
      } else if (item.path == 'verification/dependency-lock.json') {
        files[index] =
            file(item.path, withDiagnosticDependencyLock(item.contents));
      }
    }
    files.add(file('src/main/resources/simplelogger.properties',
        '$diagnosticLoggingProperties${delivery ? '# Kafka configuration values stay out of application diagnostics.\norg.slf4j.simpleLogger.log.org.apache.kafka=warn\n' : ''}'));
    files.add(file(
        'reports/account-diagnostics.json',
        jsonEncode({
          'schema': 'zero.prototype.account-diagnostics',
          'schemaVersion': '1.0.0',
          'profile': profile,
          'source': 'reports/repository-source.json',
          'diagnosticLogging': diagnosticLoggingManifest,
          'runtimeDependencies': diagnosticLoggingDependencies,
          'outcomes': delivery
              ? 'LOGIN_SERVER_*, GAME_SERVER_* and OUTBOX_* markers'
              : 'LOGIN_SERVER_* and GAME_SERVER_* markers',
        })));
  }

  // 装配前验证能力源码闭包，避免缺少真实运行依赖时输出工程。
  void _requireModules(bool wallet, bool delivery) {
    final requiredModules = {
      'zero-auth',
      'zero-auth-redis',
      'zero-data-postgresql',
      'zero-data-mongo',
      'zero-game-persistence',
      if (wallet) 'zero-game-persistence-mongo',
      'zero-player'
    };
    if (delivery) requiredModules.add('zero-outbox-kafka');
    if (!snapshot.modules
        .map((module) => module.id)
        .toSet()
        .containsAll(requiredModules)) {
      throw const ProjectGenerationException('账号生成缺少认证或数据库源码闭包。');
    }
  }

  Map<String, String> _replacements(BlueprintDocument blueprint, int ttl,
          String namespace, String profileId, bool wallet, bool delivery) =>
      {
        'src/main/java/group/zn/zero/prototype/PrototypeServer.java':
            accountLegacyGameLifecycleTemplate(wallet: wallet),
        'src/main/java/group/zn/zero/prototype/RoomService.java':
            accountRoomServiceTemplate,
        'README.md': wallet
            ? '$accountReadme\n${delivery ? accountWalletReadme.replaceAll(walletDeliveryGap, '') : accountWalletReadme}${delivery ? '\n${accountWalletDeliveryReadme}' : ''}'
            : accountReadme,
        'configuration/runtime-profile.json': jsonEncode({
          'profile': profileId,
          'sessionTtlMillis': ttl,
          'redisNamespace': namespace,
          'processes': [
            'LoginServer',
            'PrototypeServer',
            if (delivery) 'WalletOutboxRuntime dispatcher',
            if (delivery) 'WalletOutboxRuntime consumer'
          ],
          'accountStorage': 'postgresql',
          'tokenStorage': 'redis',
          'roomStorage': 'memory',
          'gameDataStorage': 'mongodb',
          if (wallet) 'walletStorage': 'mongodb-replica-set-transactions',
          if (wallet)
            'walletIdempotency': 'realm+playerUid+currencyId+transactionId',
          if (delivery)
            'walletDelivery': 'kafka-at-least-once-with-mongo-inbox',
          'selections':
              blueprint.selections.map((item) => item.toJson()).toList(),
        }),
        'verification/minimal-protocol-client-plan.json': jsonEncode({
          'profile': profileId,
          'status': 'requires-real-dependencies',
          'cases': blueprint.requirements.acceptanceCases
              .map((item) => item.toJson())
              .toList(),
        }),
      };

  String _identityContract(int ttl, bool wallet, bool delivery) => jsonEncode({
        'profile': wallet
            ? (delivery ? walletOutboxDeliveryProfileId : walletLedgerProfileId)
            : accountRoomProfileId,
        'capability': identityAccessCapabilityId,
        'sourceModules': [
          'zero-auth',
          'zero-auth-redis',
          'zero-data-postgresql'
        ],
        'loginMessages': [
          'account.register',
          'account.login',
          'session.revoke'
        ],
        'gameMessages': [
          'session.status',
          'player.profile',
          'player.rename',
          'room.*',
          'match.status',
          if (wallet) 'wallet.query',
          if (wallet) 'wallet.result'
        ],
        'token': {
          'kind': 'opaque',
          'bytes': 32,
          'store': 'redis-sha256-key',
          'ttlMillis': ttl,
          'expiryClock': 'redis',
          'refresh': false,
          'revocation': 'delete-current-token',
          'multiLogin': 'independent-tokens'
        },
        'restart': {
          'account': 'recoverable',
          'token': 'while-redis-retains-state',
          'room': 'unavailable'
        },
        'unknownLoginResult':
            'reauthenticate; unreceived token expires naturally',
        'limits': {
          'accountPerMinute': 10,
          'ipPerMinute': 60,
          'connections': 1024,
          'queuePerExecutor': 128,
          'inFlightPerConnection': 1
        },
      });

  String _walletContract(bool delivery) => jsonEncode({
        'schema': 'zero.prototype.wallet-ledger-contract',
        'schemaVersion': '1.0.0',
        'capability': walletLedgerCapabilityId,
        'provider': 'repository.zero-wallet.mongo-transaction',
        'modules': [
          'zero-game-persistence',
          'zero-game-persistence-mongo',
          'zero-data-mongo'
        ],
        'topology': 'mongodb-replica-set-required',
        'collections': [
          'wallet_accounts',
          'wallet_ledger',
          'wallet_receipts',
          'wallet_outbox'
        ],
        'idempotencyKey': [
          'realmId',
          'playerUid',
          'currencyId',
          'transactionId'
        ],
        'amount':
            'positive-int64-minor-unit-plus-direction; balance 0..Long.MAX_VALUE',
        'currencies':
            'ZERO_WALLET_CURRENCIES comma-separated startup allowlist; default gold; scale 0',
        'realm': 'realm.primary',
        'retention': 'no automatic ledger/receipt/outbox expiry',
        'readConsistency':
            'primary majority; no linearizable or cross-query snapshot guarantee',
        'transaction': 'snapshot-read+majority-commit',
        'unknownCommit':
            'query-receipt-by-original-business-key; never-switch-key',
        'messages': {
          'wallet.query': 'session-authenticated balance/version query',
          'wallet.grant':
              'trusted server-side WalletTransactionPort command; rejected at client ingress',
          'wallet.result':
              'session-scoped receipt query by authenticated player, currencyId and transactionId',
          'WalletChanged': delivery
              ? 'transactional outbox; independent Kafka dispatcher and Mongo observation consumer'
              : 'transactional outbox record; external delivery is not bound in this profile'
        },
        'recovery':
            'confirmed transactions survive process restart; pending outbox delivery requires a consumer',
      });

  String _walletOutboxContract() => jsonEncode({
        'schema': 'zero.prototype.wallet-outbox-kafka-contract',
        'schemaVersion': '1.0.0',
        'capability': walletOutboxDeliveryCapabilityId,
        'provider': 'repository.zero-wallet.outbox-kafka',
        'modules': [
          'zero-game-persistence',
          'zero-game-persistence-mongo',
          'zero-data-mongo',
          'zero-outbox-kafka'
        ],
        'topic': '<project>.<environment>.wallet-changed.v1',
        'delivery': 'at-least-once',
        'consumer': 'wallet-change-projection-v1',
        'ordering':
            'partition-local; accountVersion prevents projection rollback',
        'sideEffects':
            'observation projection only; no asset grant/inventory/mail transaction',
        'replay': 'same sourceId/eventId/eventHash with durable audit',
      });

  String _room(String contents) => contents
      .replaceFirst('public void publish(ObjectNode response) {',
          'public void publish(ObjectNode response, java.util.function.BiConsumer<Channel, ObjectNode> sender) {')
      .replaceFirst(
          '''channel -> channel.writeAndFlush(new io.netty.handler.codec.http.websocketx.TextWebSocketFrame(
            Protocol.push(response).toString()))''',
          'channel -> sender.accept(channel, response)');
}

/// 生成工程的操作与边界说明；凭据由运行环境传入，不进入蓝图。
const accountReadme = r'''# PostgreSQL 账号 / Redis token / 双玩家房间

本工程包含两个独立 Java 21 进程。LoginServer 使用账号密码与 PostgreSQL Repository 注册/登录，
向 Redis 写入 token；PrototypeServer 只读 Redis 校验 token，使用 MongoDB 保存 principal/玩家 UID 映射、玩家档案和已确认结算，再调用随工程交付的 zero-room。
账号、token、档案和结算可跨进程重启恢复；正在运行的房间和房间命令缓存仍在游戏进程内存中。

## 构建

在本目录运行：
```powershell
mvn -B -ntp -s verification/maven-settings.xml "-Dmaven.repo.local=verification/maven-repository" clean verify
mvn -B -ntp -s verification/maven-settings.xml "-Dmaven.repo.local=verification/maven-repository" dependency:build-classpath "-Dmdep.outputFile=verification/runtime-classpath.txt"
```

源码位于 vendor/<module>/src/main/java，原始 POM 位于 provenance/repository，
仅溯源、不继承。应用 POM 编译 vendor 源码，依赖固定外部坐标，不要求安装父仓库制品。
reports/repository-source.json 记录工作树快照 SHA256 与 MIT 许可证，所有源码受重生成冲突保护。

## 启动

先配置 PostgreSQL 与 Redis。登录进程读取 ZERO_POSTGRESQL_URL（JDBC URL，配置 connectTimeout/socketTimeout）、
ZERO_POSTGRES_USER、ZERO_POSTGRES_PASSWORD、ZERO_POSTGRESQL_TABLE（可选），
以及 ZERO_LOGIN_REDIS_URI。数据库应用账户需在专用 schema 创建并读写对象表，无需超级用户。
游戏进程读取 ZERO_GAME_REDIS_URI 与 ZERO_MONGO_URI、ZERO_MONGO_DATABASE，不需要 PostgreSQL 或登录侧 Redis 凭据。
两个 URI 指向同一 Redis 数据库；游戏 Redis ACL 只允许 GET 和连接命令，key 范围 zero:auth:@NAMESPACE@:token:*。
登录 ACL 需 GET/SET/DEL/EVAL/INCR/PEXPIRE/TIME，key 范围 zero:auth:@NAMESPACE@:*。
凭据保存在运行环境或 secret 文件中，不放入命令行、蓝图或版本库。

编译完成后在两个终端分别执行（Windows 用分号拼接 classpath）：
```powershell
$classpath = "target/classes;" + (Get-Content verification/runtime-classpath.txt -Raw).Trim()
java -cp $classpath group.zn.zero.prototype.LoginServer 18081
# 另一个仅配置游戏凭据的终端
java -cp $classpath group.zn.zero.prototype.PrototypeServer 18080
```

均监听 127.0.0.1，端点 /ws。默认配置只用于本机原型；跨主机接入需提供 TLS 终止并审查入口配置。
不把 HTTP 反向代理头当作限流 IP，使用连接对端地址。
端口参数可以是 0，启动成功后打印 LOGIN_SERVER_READY/GAME_SERVER_READY 及实际 port。
运行终端按回车或关闭 stdin 会有序关闭；全部资源关闭成功后打印对应 SERVER_CLOSED 并退出 0。
非法参数在创建组合根前拒绝；启动或关闭失败退出非 0，不把强制结束进程当作排空成功。

## 协议

所有请求为 WebSocket 文本 JSON，包含 protocolVersion:1、requestId、type。
登录端 account.register/account.login 使用 username、password；
注册返回 playerId，登录返回 playerId、sessionToken、expiresAtEpochMillis。
session.revoke 在登录端接收 sessionToken，撤销当前 token，不撤销其他设备会话。
账号名为 3–64 位 ASCII 字母/数字/下划线，转小写；密码 12–128 字符，PBKDF2-SHA256 600000 次。

游戏端 session.status、player.profile、player.rename、room.* 和 match.status 必须携带 sessionToken。
`player.rename` 使用 expectedVersion CAS；`room.finish` 必须携带 UUID matchId 与 roomId/commandId；`match.status` 只允许参与者查询。
房间还会发送没有 requestId 的 room.stateChanged 异步状态消息，客户端应与请求响应分开处理。
每次推送重新核验 token；已撤销会话收到异步鉴权错误，并停止接收该连接的状态推送。
账号 principal 与持久玩家 UID 是不同身份维度；玩家 UID 由服务端解析，客户端不得自行替换。
房间命令结果查询使用 queryCommandId。玩家 UID 由 MongoDB 持久映射派生；客户端声明不一致则拒绝。未知身份不能查询他人命令结果。
每连接仅一个在途请求，收到响应后再发下一条。room.stateChanged 为异步推送。

token 使用 32 字节随机值，Redis 只保存 SHA256 key；TTL 为 @TTL@ 毫秒，以 Redis 时间与 TTL 为准。
Redis 读取故障拒绝命令，推送亦重新校验。校验后的在途命令可在撤销竞态中完成。
登录响应未知时重新认证取得新 token；未收到的 token 自然过期。重复注册不能覆盖账号，
可通过登录确认之前的注册结果。重启游戏服不会恢复房间；Redis 数据丢失需要重新登录。
限流为账号每分钟 10 次、IP 每分钟 60 次，注册和登录共享额度。

## 验证与继续开发

verification/minimal-protocol-client-plan.json 列出所需验收，文件生成本身不代表验收通过。
认证业务位于 vendor/zero-auth，Redis 适配位于 vendor/zero-auth-redis。
房间协议规则位于 RoomService.java / Room.java，状态机位于 vendor/zero-room。
用户扩展放在独立用户包和自有 Main 中，不修改生成器管理的默认实现。
由 PrototypeServer 的 start/close 管理网络、执行域和外部客户端；运行后通过
profiles()/settlements() 借用 provider 中立的异步业务门面，钱包方案另有 wallet()。
用户 Service 接收这些门面即可调用业务，不需要创建线程池或中间件客户端；不要关闭借用资源、
跨组合根生命周期保留门面，或把客户端自报 principal/UID 当作授权依据。
未启动及关闭后的组合根拒绝取得门面；新增用户文件在再次生成时保留，受管修改仍拒绝覆盖。
外部依赖故障可能产生提交结果未知；停止服务默认保留数据库与 Redis 数据。
账号删除、密码重置、封禁、refresh token、跨游戏服 owner 路由及房间恢复尚未实现。跨文档钱包事务仅在钱包 profile 装配。
''';

const accountWalletReadme = r'''## 玩家货币账本

钱包 profile 要求 MongoDB 副本集。游戏进程启动时创建钱包集合和唯一索引，并验证副本集拓扑；MongoDB standalone 会拒绝启动钱包服务。
货币账户、不可变账本、业务收据和 WalletChanged outbox 在一个 snapshot/majority 多文档事务中提交。
余额范围为 0..Long.MAX_VALUE，变更金额以正整数最小单位表达，业务键为区服、认证玩家 UID、货币 ID 和 transactionId。重复同载荷返回原收据，同键异载荷报冲突。

ZERO_WALLET_CURRENCIES 是启动时的逗号分隔币种白名单，默认 gold；默认精度为 0（整数枚），新增币种须由业务定义最小单位，禁止重解释已有余额。区服固定 realm.primary。
余额查询使用 primary/majority，不承诺 linearizable；不同请求之间可能有新交易。账本、收据和 outbox 不自动过期，尚无归档清理器。
客户端可发送 wallet.query 查询自己的余额，也可用 wallet.result 和原 transactionId 查询结果；玩家 UID 来自 Redis token 校验后的身份。
客户端不能调用 wallet.grant。可信服务端业务应通过 MongoGamePersistence.wallet() 使用 WalletCommand 提交入账或扣减，禁止把客户端余额或来源作为入账依据。
余额不足是稳定的幂等拒绝结果。提交响应未知时保留原 transactionId，并使用 wallet.result 查询；不能换键重放。事务确认前不会返回成功。

outbox 记录与账本原子提交，但本 profile 尚未绑定外部消息消费者；通知投递和消费端去重仍需后续实现。单节点副本集验收不覆盖主从故障切换、备份恢复或生产 RPO/RTO。
''';

const walletDeliveryGap =
    'outbox 记录与账本原子提交，但本 profile 尚未绑定外部消息消费者；通知投递和消费端去重仍需后续实现。';

const accountWalletDeliveryReadme = r'''## Kafka outbox 投递

delivery profile 额外生成两个独立进程：`WalletOutboxRuntime dispatcher` 和 `WalletOutboxRuntime consumer`。它们分别拥有 Mongo/Kafka 资源，处理失败会退出进程。启动命令（先构建并生成依赖 classpath）：

```text
java -cp "target/classes;<dependency-classpath>" group.zn.zero.prototype.WalletOutboxRuntime dispatcher
java -cp "target/classes;<dependency-classpath>" group.zn.zero.prototype.WalletOutboxRuntime consumer
```

Windows classpath 分隔符为分号，Linux 使用冒号。必须显式设置 `ZERO_MONGO_URI`、`ZERO_MONGO_DATABASE`、`ZERO_OUTBOX_SOURCE_ID`、`ZERO_OUTBOX_KAFKA_BOOTSTRAP`、`ZERO_OUTBOX_KAFKA_TOPIC`、`ZERO_OUTBOX_KAFKA_GROUP_ID` 与 `ZERO_OUTBOX_WORKER_ID`。游戏进程必须使用同一 sourceId；每个 worker 使用独立 ID。topic 必须预先建立。模板默认无 TLS/SASL；认证部署用 ZERO_OUTBOX_KAFKA_PROPERTIES_FILE 引用受限 UTF-8 properties 文件，不能把凭据写进蓝图。topic 必须 cleanup.policy=delete，启动凭据需要 Describe/DescribeConfigs 权限。

新消费组的无提交位点分区从当前保留起点初始化；已有提交位点越界会失败，不能自动跳过。不要删除消费组位点来修复 retention 缺口。测试可设置 `ZERO_OUTBOX_RUN_SECONDS`（1–86400）在预算后正常关闭；默认 0 持续运行。

producer 使用 `acks=all` 与幂等发送；outbox 以 Mongo server time 做 lease/fencing，PUBLISHED 只代表 broker 确认。consumer 使用固定 group、手动 offset、Mongo inbox 与观察投影事务幂等，允许 accountVersion 乱序并防止倒退。`wallet_consumer_failures` 持久隔离非法 schema 或幂等冲突，隔离写成功前不会推进 offset。

运维入口为 `WalletOutboxAdmin`：`status <source> <event>`、`metrics`、`replay-dead <source> <event> <hash> <generation> <requestId> <operator> <reason>`。`replay-published` 使用相同参数并显式强制原事件重投；`replay-consumer <failureId> <rawHash> <requestId> <operator> <reason>` 只处理可完整核验的原文。重放不改变事件身份，也不是重新发放资产；每事件最多 100 个审计 generation。

每个进程可用 ZERO_OUTBOX_METRICS_FILE 指定独占的 Prometheus textfile 路径（父目录预建）。进程计数重启归零；数据库状态另运行 Admin metrics 采样。`observability/wallet-outbox-alerts.yaml` 是待调整阈值的原型告警，不提供生产 SLA。

生成副本中设置 B3B_GENERATED_ACCEPT=true、ZERO_MONGO_URI 和 ZERO_OUTBOX_KAFKA_BOOTSTRAP 后运行 Maven verify，可新建隔离测试库/topic，执行两个独立进程及消费者重启验收；日志保留在 target/b3b-acceptance。默认测试跳过外部依赖，不能把跳过当验收通过。

该 profile 的观察消费者不发放资产，不写背包、邮件或结算文档。单成员 Mongo 与单 broker Kafka 仅用于本地协议验收，不代表故障切换、备份恢复或生产容量证据。''';
