import 'package:prototype_domain/prototype_domain.dart';
import 'network_document_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkPostgresqlDataProfileId = 'network.handler-postgresql-data-v1';
const networkPostgresqlDataRequirementId = 'network.handler-postgresql-data';
const networkPostgresqlDataOwner = BlueprintObject(
    id: 'role.network-handler-postgresql-data',
    kind: 'role',
    name: '业务接入与PostgreSQL文档',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'persistent-postgresql'});

/// 数据组合共同使用的不可变失败契约。
const networkPostgresqlDataFailurePolicy = {
  'normal': 'loopback-json-crud',
  'timeout': 'result-unknown-no-app-retry',
  'duplicate': 'last-operation-id-replay',
  'failure': 'rollback-resources-not-committed-data',
  'overload': 'reject',
  'restart': 'persistent-data-new-listeners',
  'drain': 'stop-admission',
  'recovery': 'no-application-resend',
  'close': 'stop-admission-drain-network-executor-then-pool',
  'unknownResult': 'query-before-manual-retry'
};
const networkPostgresqlDataContract = {
  'inputs': ['JsonDocumentRequest'],
  'outputs': ['JsonDocumentResult'],
  'executionDomainRef': 'managed.network-postgresql-data-root',
  'business': {
    'host': '127.0.0.1',
    'protocolId': 910001,
    'protocolVersion': 1,
    'frameCodec': 'zero-binary-v1',
    'payload': 'big-endian-int64-and-strict-utf8',
    'textBytes': 4096,
    'frameBytes': 8192,
    'websocketPath': '/business',
    'closeDrainSeconds': 3,
    'authentication': 'none-loopback-example',
  },
  'resourceBudget': {
    'ioAcceptors': 1,
    'ioWorkers': 2,
    'handlerInflight': 64,
    'poolConnections': 8,
    'acquisitionMillis': 3000,
    'connectSeconds': 2,
    'socketSeconds': 2,
    'statementMillis': 2000,
    'defaultRequestBytes': 2048
  },
  'failurePolicy': networkPostgresqlDataFailurePolicy,
  'data': {
    'domain': 'documents',
    'namespace': 'postgresql-v1',
    'provider': 'postgresql',
    'versioning': 'single-document-cas',
    'idempotency': 'last-operation-only',
    'delete': 'tombstone-no-id-reuse',
    'persistence': 'postgresql-bytea-envelope'
  },
  'configuration': [
    'ZERO_POSTGRESQL_URL',
    'ZERO_POSTGRES_USER',
    'ZERO_POSTGRES_PASSWORD',
    'ZERO_POSTGRESQL_TABLE'
  ],
  'startup': 'validate-create-pool-initialize-schema-create-service-then-listen'
};
const networkPostgresqlDataBinding = ProviderBinding(
    contractRef: 'contract.network.handler-postgresql-data',
    providerId: 'repository.zero-network-handler-postgresql-data',
    moduleId: 'zero-data-postgresql',
    artifactRef: 'repository.working-tree',
    templateRef: networkPostgresqlDataProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkPostgresqlDataMain.java'
    ]);

const _definition = NetworkDocumentDefinition(
  profileId: networkPostgresqlDataProfileId,
  requirementId: networkPostgresqlDataRequirementId,
  owner: networkPostgresqlDataOwner,
  provider: 'postgresql',
  providerLabel: 'PostgreSQL',
  contract: networkPostgresqlDataContract,
  binding: networkPostgresqlDataBinding,
);

bool usesNetworkPostgresqlData(BlueprintDocument b) =>
    usesNetworkDocument(b, _definition);

/// 精确准入复用持久文档的规范蓝图规则。
class NetworkPostgresqlDataPlan extends NetworkDocumentPlan {
  const NetworkPostgresqlDataPlan(super.transports, super.blockers);
  factory NetworkPostgresqlDataPlan.resolve(BlueprintDocument b) {
    final plan = NetworkDocumentPlan.resolve(b, _definition);
    return NetworkPostgresqlDataPlan(plan.transports, plan.blockers);
  }
}

/// 仅对空白或自身未绑定规范设计生效。
class NetworkPostgresqlDataRequirementUseCase {
  const NetworkPostgresqlDataRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, List<String> transports) =>
      applyNetworkDocumentRequirement(b, transports, _definition);
}
