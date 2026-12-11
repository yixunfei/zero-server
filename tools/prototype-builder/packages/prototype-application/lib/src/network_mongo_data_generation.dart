import 'package:prototype_domain/prototype_domain.dart';
import 'network_document_generation.dart';

/// 显式组合；不把两个独立需求隐式提升为新契约。
const networkMongoDataProfileId = 'network.handler-mongo-data-v1';
const networkMongoDataRequirementId = 'network.handler-mongo-data';
const networkMongoDataOwner = BlueprintObject(
    id: 'role.network-handler-mongo-data',
    kind: 'role',
    name: '业务接入与MongoDB文档',
    scope: ScopeKind.role,
    attributes: {'stateModel': 'persistent-mongo'});

/// 数据组合共同使用的不可变失败契约。
const networkMongoDataFailurePolicy = {
  'normal': 'loopback-json-crud',
  'timeout': 'result-unknown-no-app-retry',
  'duplicate': 'last-operation-id-replay',
  'failure': 'rollback-resources-not-committed-data',
  'overload': 'reject',
  'restart': 'persistent-data-new-listeners',
  'drain': 'stop-admission',
  'recovery': 'no-application-resend',
  'close': 'stop-admission-drain-network-executor-then-client',
  'unknownResult': 'query-before-manual-retry'
};
const networkMongoDataContract = {
  'inputs': ['JsonDocumentRequest'],
  'outputs': ['JsonDocumentResult'],
  'executionDomainRef': 'managed.network-mongo-data-root',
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
    'poolConnectionsPerServer': 8,
    'maxConnectingPerServer': 2,
    'minimumConnections': 0,
    'operationMillis': 2000,
    'selectionMillis': 2000,
    'connectMillis': 2000,
    'socketMillis': 2000,
    'poolWaitMillis': 2000,
    'driverRetryReads': false,
    'driverRetryWrites': false,
    'defaultRequestBytes': 2048
  },
  'failurePolicy': networkMongoDataFailurePolicy,
  'data': {
    'domain': 'documents',
    'namespace': 'mongo-v1',
    'provider': 'mongo',
    'versioning': 'single-document-cas',
    'idempotency': 'last-operation-only',
    'delete': 'tombstone-no-id-reuse',
    'persistence': 'mongodb-bson-envelope'
  },
  'configuration': ['ZERO_MONGO_URI', 'ZERO_MONGO_DATABASE'],
  'startup':
      'validate-create-client-probe-collection-create-service-then-listen'
};
const networkMongoDataBinding = ProviderBinding(
    contractRef: 'contract.network.handler-mongo-data',
    providerId: 'repository.zero-network-handler-mongo-data',
    moduleId: 'zero-data-mongo',
    artifactRef: 'repository.working-tree',
    templateRef: networkMongoDataProfileId,
    generatedFiles: [
      'src/main/java/group/zn/zero/prototype/NetworkMongoDataMain.java'
    ]);

const _definition = NetworkDocumentDefinition(
  profileId: networkMongoDataProfileId,
  requirementId: networkMongoDataRequirementId,
  owner: networkMongoDataOwner,
  provider: 'mongo',
  providerLabel: 'MongoDB',
  contract: networkMongoDataContract,
  binding: networkMongoDataBinding,
);

bool usesNetworkMongoData(BlueprintDocument b) =>
    usesNetworkDocument(b, _definition);

/// 精确准入复用持久文档的规范蓝图规则。
class NetworkMongoDataPlan extends NetworkDocumentPlan {
  const NetworkMongoDataPlan(super.transports, super.blockers);
  factory NetworkMongoDataPlan.resolve(BlueprintDocument b) {
    final plan = NetworkDocumentPlan.resolve(b, _definition);
    return NetworkMongoDataPlan(plan.transports, plan.blockers);
  }
}

/// 仅对空白或自身未绑定规范设计生效。
class NetworkMongoDataRequirementUseCase {
  const NetworkMongoDataRequirementUseCase();
  BlueprintDocument apply(BlueprintDocument b, List<String> transports) =>
      applyNetworkDocumentRequirement(b, transports, _definition);
}
