import 'dart:convert';

import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'package:test/test.dart';

void main() {
  test('built-in catalog maps every candidate and reserves topic 22', () {
    final catalog = builtInCatalog();
    final diagnostics = CatalogValidator().validate(catalog);
    expect(
      diagnostics,
      isEmpty,
      reason: diagnostics
          .map((item) => '${item.code} ${item.path}: ${item.explanation}')
          .join('\n'),
    );
    for (final category in catalog.categories) {
      if (category.extensionSlot) {
        expect(category.optionIds, isEmpty);
      } else {
        for (final id in category.optionIds) {
          expect(catalog.option(id), isNotNull, reason: id);
        }
      }
    }
    expect(catalog.categories, hasLength(22));
    expect(catalog.options, hasLength(197));
    expect(
      catalog.options.map((option) => option.id).toSet(),
      catalogCandidateKinds.keys.toSet(),
    );
    expect(catalog.recipeIds, contains('RECIPE-22'));
    expect(catalog.recipes, hasLength(22));
    expect(catalog.scenarios, hasLength(8));
    expect(catalog.verticalCapabilities, hasLength(28));
    final mappedRecipeIds = catalog.verticalCapabilities
        .expand((capability) => capability.recipeIds)
        .toSet();
    expect(mappedRecipeIds, containsAll(catalog.recipeIds));
    expect(
      catalog.scenarios.every(
        (scenario) =>
            scenario.flow.isNotEmpty &&
            scenario.capabilityIds.isNotEmpty &&
            scenario.failureCases.isNotEmpty &&
            scenario.recoveryCases.isNotEmpty &&
            scenario.acceptanceCases.isNotEmpty,
      ),
      isTrue,
    );
    expect(catalog.policies.where((policy) => policy.trigger.isNotEmpty),
        hasLength(77));
    expect(catalog.policies.where((policy) => policy.id.startsWith('RULE-')),
        hasLength(18));
    expect(catalog.policies.map((policy) => policy.id).toSet(),
        hasLength(catalog.policies.length));
    expect(catalog.configurationFields, hasLength(242));
    expect(catalog.configurationFields.map((field) => field.path).toSet(),
        hasLength(catalog.configurationFields.length));
    expect(catalog.sources, hasLength(6));
    expect(catalog.sources.map((source) => source.sha256),
        everyElement(matches(r'^[0-9a-f]{64}$')));
    expect(
      catalog.options.every(
        (option) =>
            option.candidateSpecification != null &&
            option.scenarioSpecification != null &&
            option.configPaths.isNotEmpty,
      ),
      isTrue,
    );
  });

  test('account structure stays in identity while GM owns account operations',
      () {
    final catalog = builtInCatalog();
    final account = catalog.option('AUTH.ACCOUNT')!;
    final capabilities = catalog.option('ADMIN.ACCOUNT.CAPABILITY')!;

    expect(
      catalog.categories
          .firstWhere((category) => category.number == '01')
          .optionIds,
      isNot(contains('ADMIN.ACCOUNT.CAPABILITY')),
    );
    expect(
      catalog.categories
          .firstWhere((category) => category.number == '17')
          .optionIds,
      contains('ADMIN.ACCOUNT.CAPABILITY'),
    );
    expect(account.relation, SelectionRelation.single);
    expect(account.candidates, ['单身份账户', '多身份账户']);
    expect(capabilities.relation, SelectionRelation.multi);
    expect(capabilities.scope, ScopeKind.project);
    expect(capabilities.candidates, [
      '游客升级',
      '账号找回',
      '账号合并',
      '家庭组',
      '组织成员',
      '封禁',
      '申诉',
      '账号注销',
      '数据导出',
    ]);

    final all = [...account.candidates, ...capabilities.candidates];
    expect(
      all.where(
          (candidate) => candidate.contains('单选') || candidate.contains('多选')),
      isEmpty,
      reason: '关系语义应放在界面提示中，不能混进候选标签',
    );
    for (final candidate in account.candidates) {
      expect(
        catalogCandidatePresentation(account.id, candidate),
        isNotNull,
        reason: '账号结构候选缺少说明：$candidate',
      );
    }
    for (final candidate in capabilities.candidates) {
      expect(
        catalogCandidatePresentation(capabilities.id, candidate),
        isNotNull,
        reason: '账号能力候选缺少说明：$candidate',
      );
    }
  });

  test('every option declares what its candidates mean', () {
    final catalog = builtInCatalog();

    expect(catalog.option('NET.TRANSPORT')!.candidateKind,
        CatalogCandidateKind.implementation);
    expect(catalog.option('ADMIN.ACCOUNT.CAPABILITY')!.candidateKind,
        CatalogCandidateKind.capability);
    expect(catalog.option('AUTH.BALANCE')!.candidateKind,
        CatalogCandidateKind.strategy);
    expect(catalog.option('AUTH.STEP')!.candidateKind,
        CatalogCandidateKind.workflow);
    expect(catalog.option('DEF.PROJECT')!.candidateKind,
        CatalogCandidateKind.value);
    expect(catalog.option('EXEC.BUDGET')!.candidateKind,
        CatalogCandidateKind.dimension);
    expect(catalog.option('COMPONENT.CATALOG')!.candidateKind,
        CatalogCandidateKind.implementation);
    expect(catalog.option('REALM.MERGE')!.candidateKind,
        CatalogCandidateKind.strategy);
    expect(catalog.option('OBS.ALERT')!.candidateKind,
        CatalogCandidateKind.dimension);

    expect(catalogCandidateKindTitle(CatalogCandidateKind.workflow), '流程节点');
    expect(catalogCandidateKindTitle(CatalogCandidateKind.value), '建议默认值');
    expect(
        catalogCandidateKindTitle(CatalogCandidateKind.dimension), '预算 / 目标维度');
    for (final option in catalog.options) {
      expect(option.candidateKind, catalogCandidateKindFor(option.id),
          reason: option.id);
    }
  });

  test('candidate presentation keeps stable values while using natural labels',
      () {
    expect(
      catalogCandidateDisplayLabel('REALM.CHANNEL', '固定频道'),
      '固定分线',
    );
    expect(
      catalogCandidateDisplayLabel('AUTH.TICKET', '恢复票据'),
      '恢复令牌',
    );
    expect(
      catalogNaturalizeText('场景配方、接入票据和频道聊天'),
      '场景模板、接入凭据和世界/区域/房间群聊',
    );
    expect(
      catalogCandidateDisplayLabel('REALM.CHANNEL', '固定频道'),
      isNot('固定频道'),
    );
  });

  test('single-choice options hold one decision dimension', () {
    final catalog = builtInCatalog();

    expect(catalog.option('AUTH.GATEWAY')!.relation, SelectionRelation.single);
    expect(catalog.option('AUTH.BALANCE')!.candidates,
        ['轮询', '加权', '最少连接', '最少负载', '账号哈希']);
    expect(catalog.option('AUTH.BALANCE.SCOPE')!.candidates,
        ['按区域', '最低延迟', 'owner 定向', '租户隔离']);

    expect(
        catalog.option('AUTH.REPEAT')!.candidates, ['拒绝后来者', '踢旧连接', '多端共存']);
    expect(
        catalog.option('AUTH.REPEAT')!.candidates, isNot(contains('管理端强制下线')));
    expect(catalog.option('AUTH.REPEAT.LIMIT')!.candidates, ['按设备限额', '按渠道限额']);
    expect(catalog.option('AUTH.ADMISSION.CONTROL')!.candidates,
        contains('管理端强制下线'));

    expect(catalog.option('REALM.REGION')!.candidates,
        ['单区域', '主写+只读区域', '按地理区域']);
    expect(catalog.option('REALM.REGION.ISOLATION')!.candidates,
        ['按延迟', '合规隔离', '租户隔离']);
    expect(
        catalog.option('REALM.CHANNEL')!.candidates, ['无频道', '固定频道', '动态频道']);
    expect(catalog.option('REALM.CHANNEL.PARTITION')!.candidates,
        ['地图分片', '场景分片', '兴趣区域', '实例池']);
    expect(catalog.option('REALM.MATCH')!.candidates, ['无匹配', '队列匹配', '房间匹配']);
    expect(catalog.option('REALM.MATCH.INSTANCE')!.candidates,
        ['专用对局实例', '临时副本', '赛事实例']);
    expect(catalog.option('REALM.STATE')!.candidates,
        ['字段租户', 'schema', '独立库', '分库分表']);
    expect(catalog.option('REALM.STATE.REPLICATION')!.candidates,
        ['世界分片', '复制', '快照']);
    expect(catalog.option('REALM.CROSS')!.candidates, ['跨服活动', '临时跨服']);

    expect(catalog.option('ROLE.SCALE')!.candidates, ['静态实例', '手动扩容', '自动扩容']);
    expect(catalog.option('ROLE.SCALE.DIMENSION')!.candidates,
        ['按区服', '按房间', '按热点', '按队伍亲和']);
    expect(catalog.option('EXEC.CALLBACK')!.candidates,
        ['回原 owner', '专用 callback', '消息投递']);
    expect(catalog.option('EXEC.CANCEL')!.candidates, ['可中断取消', '不可中断取消']);

    expect(catalog.option('CONN.BINDING')!.candidates, isNot(contains('连接代际')));
    expect(catalog.option('HOT.METHOD')!.candidates, isNot(contains('滚动/重启')));
    expect(catalog.option('NET.CODEC')!.candidates, isNot(contains('流控')));
    expect(catalog.option('BUILD.WEB')!.candidates,
        isNot(contains('独立 admin 服务')));
    expect(catalog.option('BUILD.MODULE')!.relation, SelectionRelation.single);
    expect(catalog.option('ROLE.TOPOLOGY')!.relation, SelectionRelation.single);
  });

  test('multi-choice options separate limits, controls and delivery', () {
    final catalog = builtInCatalog();

    expect(catalog.option('AUTH.ADMISSION')!.candidates,
        ['IP 限流', '账号限流', '设备限流', '登录队列', '验证码']);
    expect(catalog.option('AUTH.ADMISSION.CONTROL')!.candidates,
        ['封禁', '维护准入', '区域黑白名单', '风险评分', '管理端强制下线']);
    expect(catalog.option('BIZ.PROTECTION')!.candidates,
        ['IP 限流', '账号限流', '设备限流', '玩家限流', '协议限流', '并发', '报文预算']);
    expect(catalog.option('BIZ.PROTECTION.RISK')!.candidates,
        ['验证码', '封禁', '异常行为探测', '反作弊接口']);
    expect(catalog.option('CONN.FLOW')!.candidates,
        ['IP 限流', '账号限流', '会话限流', '最大在途', '出站队列']);
    expect(catalog.option('CONN.FLOW.OVERFLOW')!.candidates,
        ['丢弃', '合并', '断开', '优先级']);
    expect(catalog.option('EXT.GM')!.candidates,
        ['独立 GM', '同进程管理端点', '内部 RPC', 'CLI']);
    expect(catalog.option('EXT.GM.CONTROL')!.candidates,
        ['审批流', 'dry-run', 'RBAC', 'IP 白名单']);
    expect(catalog.option('EXT.WEBHOOK')!.candidates, ['入站订阅', '出站通知']);
    expect(catalog.option('EXT.WEBHOOK.DELIVERY')!.candidates,
        ['签名', '时间窗', '重试', '死信']);
    expect(catalog.option('LOG.RETENTION')!.candidates, ['按时间', '按大小', '按事件']);
    expect(catalog.option('LOG.RETENTION.ACTION')!.candidates,
        ['冷热分层', '删除', '合规保留', '访问审计']);
  });

  test('observability and performance options separate provider from coverage',
      () {
    final catalog = builtInCatalog();

    expect(catalog.option('OBS.METRIC')!.candidates,
        ['Prometheus/Micrometer', 'OTel metrics', 'JMX']);
    expect(catalog.option('OBS.METRIC.SCOPE')!.candidates,
        ['运行时/JVM', '业务/玩法', '队列/池/数据']);
    expect(
        catalog.option('OBS.TRACE')!.candidates, ['手动 span', '库集成', 'agent']);
    expect(catalog.option('OBS.TRACE.EXPORT')!.candidates,
        ['OTLP', '头部采样', '尾采样', '跨 RPC/DB/MQ 关联']);
    expect(catalog.option('OBS.HEALTH')!.relation, SelectionRelation.multi);
    expect(catalog.option('OBS.HEALTH')!.candidates,
        ['liveness', 'readiness', 'startup']);
    expect(catalog.option('OBS.HEALTH.OPERATIONAL')!.candidates,
        ['依赖健康', '排空', '维护', '容量', '配置版本']);
    expect(catalog.option('OBS.ALERT')!.candidates,
        ['阈值', '错误率', '延迟', '积压', '资源', '业务异常']);
    expect(
        catalog.option('OBS.ALERT.BEHAVIOR')!.candidates, ['恢复通知', '抑制', '合并']);
    expect(catalog.option('TEST.PERF')!.candidates,
        ['微基准', '协议吞吐', '并发机器人', '长稳']);
    expect(catalog.option('TEST.PERF.METRIC')!.candidates,
        ['p95/p99', '内存', '队列', 'GC']);
  });

  test('payment, platform and webhook capabilities use multi-select', () {
    final catalog = builtInCatalog();

    expect(catalog.option('EXT.PAY')!.relation, SelectionRelation.repeatMulti);
    expect(catalog.option('EXT.PLATFORM')!.relation,
        SelectionRelation.repeatMulti);
    expect(catalog.option('EXT.PAY')!.candidates,
        containsAll(['渠道回调', '主动查询', '补单', '对账', '退款']));
    expect(catalog.option('EXT.PLATFORM')!.candidates,
        containsAll(['登录', '成就', '排行榜', '推送']));
    expect(catalog.option('EXT.WEBHOOK')!.relation,
        SelectionRelation.repeatSingle);
    expect(catalog.option('CONN.STICKY')!.candidates,
        ['网关粘性', 'owner 路由', '无状态均衡']);
    expect(catalog.option('CONN.RECONNECT')!.candidates,
        containsAll(['连接迁移', '重连重选']));
    expect(
        catalog.option('TEST.CONSOLE')!.candidates, isNot(contains('补全/权限')));
  });

  test('scheduler coordination, product and storage stay separate', () {
    final catalog = builtInCatalog();

    expect(catalog.option('SCHED.PERSIST')!.candidates, ['内存', '数据库', '事件日志']);
    expect(catalog.option('SCHED.DISTRIBUTED')!.candidates,
        ['leader', '租约抢占', '分片', '队列 worker']);
    expect(catalog.option('SCHED.PRODUCT')!.candidates,
        ['Quartz', 'XXL-JOB', 'ElasticJob', 'Kubernetes CronJob', '外部调度器']);
    expect(catalog.option('SCHED.PRODUCT')!.relation, SelectionRelation.single);
    expect(catalog.option('LOG.EVENT')!.relation, SelectionRelation.multi);
    expect(catalog.option('LOG.SINK')!.relation, SelectionRelation.multi);
  });

  test('default suggestions do not hide multiple numeric settings', () {
    final catalog = builtInCatalog();

    expect(catalog.option('DEF.AUTH')!.candidates, [
      '会话 15min',
      '票据 30s',
      '握手 5s',
      '心跳间隔 10s',
      '心跳超时 30s',
      '重连 60s',
    ]);
    expect(catalog.option('DEF.FLOW')!.candidates, [
      '1000 连接',
      '32 在途',
      '64KiB 消息',
      '出站队列 256 条',
      '出站字节 1MiB',
    ]);
    expect(catalog.option('DEF.EXEC')!.candidates, [
      'lane 1–4',
      '队列 1024',
      '阻塞 IO 核心 8',
      '阻塞 IO 最大 64',
      '虚拟线程关闭',
    ]);
    expect(catalog.option('DEF.DATA')!.candidates, [
      'SQL 连接 8',
      '普通查询 2s',
      '本地缓存 10000 条',
      '本地缓存 TTL 300s',
      '保存 5s',
    ]);
    for (final id in ['DEF.AUTH', 'DEF.FLOW', 'DEF.EXEC', 'DEF.DATA']) {
      for (final candidate in catalog.option(id)!.candidates) {
        expect(candidate,
            isNot(matches(RegExp(r'\d+\s*(?:s|min|条)?\s*[+/]\s*\d+'))),
            reason: '$id: $candidate');
      }
    }
  });

  test('candidate labels stay choices and cover the split option families', () {
    final catalog = builtInCatalog();

    for (final option in catalog.options) {
      final specification = option.candidateSpecification ?? '';
      expect(
        specification,
        isNot(contains('；')),
        reason: '${option.id} 的候选说明不应把适用边界混进候选列表；请把说明移到 scenarios。',
      );
      for (final candidate in option.candidates) {
        expect(candidate, isNotEmpty, reason: option.id);
        expect(candidate, isNot(contains('；')),
            reason: '${option.id}: $candidate');
        expect(candidate, isNot(contains('。')),
            reason: '${option.id}: $candidate');
        expect(candidate.length, lessThan(40),
            reason: '${option.id} 的候选过长，可能仍是说明句：$candidate');
      }
      expect(option.candidates.toSet(), hasLength(option.candidates.length),
          reason: '${option.id} 的候选标签重复');
    }

    expect(catalog.option('ROLE.CORE')!.relation, SelectionRelation.multi);
    expect(catalog.option('ROLE.CORE')!.candidates, contains('场景'));
    expect(catalog.option('AUTH.SOURCE')!.relation, SelectionRelation.multi);
    expect(catalog.option('AUTH.SOURCE')!.candidates, contains('邮箱 OTP'));
    expect(catalog.option('AUTH.SOURCE')!.candidates, contains('手机 OTP'));
    expect(
      catalog.option('AUTH.ADMISSION')!.candidates,
      containsAll(['IP 限流', '账号限流', '设备限流']),
    );

    final codegen = catalog.option('PROTO.GEN')!;
    final targets = catalog.option('PROTO.GEN.TARGET')!;
    expect(codegen.relation, SelectionRelation.single);
    expect(codegen.candidates, ['构建期生成', '运行时反射', '手写映射']);
    expect(targets.relation, SelectionRelation.multi);
    expect(targets.candidates,
        containsAll(['Java', 'C#', 'Dart', 'TypeScript', 'Go', 'Rust']));

    final csv = catalog.option('CFG.CSV')!;
    final csvParser = catalog.option('CFG.CSV.PARSER')!;
    expect(csv.relation, SelectionRelation.single);
    expect(csv.candidates, isNot(contains('分隔符/引号/BOM/多行单元格')));
    expect(csvParser.relation, SelectionRelation.multi);
    expect(csvParser.candidates, contains('完整 CSV 解析'));

    expect(catalog.option('EXEC.POOL')!.candidates, ['固定大小池', '弹性池', '虚拟线程池']);
    expect(catalog.option('OBS.SLO')!.relation, SelectionRelation.multi);
    expect(catalog.option('OBS.SLO')!.candidates, hasLength(5));

    expect(catalog.option('RESOURCE.SOURCE')!.candidates,
        ['内置素材', '本地素材', '远程素材']);
    expect(
        catalog.option('RESOURCE.CATALOG')!.relation, SelectionRelation.multi);
    expect(catalog.option('SECRET.MODE')!.candidates,
        ['环境变量', '文件引用', '密钥服务', '证书文件']);
    expect(
        catalog.option('SECRET.GOVERNANCE')!.relation, SelectionRelation.multi);
    expect(catalog.option('DEPLOY.MODE')!.candidates,
        ['本地进程', 'Compose', '容器', 'Kubernetes', 'VM', '托管服务']);
    expect(
        catalog.option('DEPLOY.STRATEGY')!.relation, SelectionRelation.single);
    expect(catalog.option('IDENTIFIER.SUBJECT')!.relation,
        SelectionRelation.multi);
    expect(
        catalog.option('IDENTIFIER.MODE')!.relation, SelectionRelation.single);
    expect(catalog.option('IDENTIFIER.DETERMINISM')!.relation,
        SelectionRelation.multi);
    expect(catalog.option('BIZ.SOCIAL')!.relation, SelectionRelation.multi);

    expect(catalog.option('DATA.STORE')!.candidates,
        isNot(contains('每数据域可不同，不默认全项目单库')));
    expect(catalog.option('HOT.METHOD')!.candidates,
        isNot(contains('每变更对象选择快照切换')));
    expect(
        catalog.option('CFG.MAPPING')!.candidates, isNot(contains('版本和不可变性')));
  });

  test('every option has a user-facing name and purpose', () {
    final catalog = builtInCatalog();
    final idOnly = catalog.options
        .where((option) => option.title == option.id)
        .map((option) => option.id)
        .toList(growable: false);
    expect(idOnly, isEmpty, reason: '缺少展示名：${idOnly.join(', ')}');
    expect(
      catalog.options.where(
        (option) =>
            option.description.isEmpty ||
            option.description.contains('用户候选来自完整设计目录'),
      ),
      isEmpty,
    );
    final titles = catalog.options.map((option) => option.title).toList();
    expect(titles.toSet(), hasLength(titles.length), reason: '展示名必须唯一');
  });

  test('catalog rows retain source, category and structured constraints', () {
    final catalog = builtInCatalog();
    final policy = catalog.policy('POL-04-01');
    expect(policy, isNotNull);
    expect(policy!.trigger, contains('超时'));
    expect(policy.actions, contains('幂等'));
    expect(policy.parametersAndAcceptance, contains('deadline'));
    expect(policy.source, contains('policy-decisions.zh-CN.md#L'));

    final field = catalog.configurationField('auth.sessions[].ttl');
    expect(field, isNotNull);
    expect(field!.type, contains('duration'));
    expect(field.validation, isNotEmpty);
    expect(field.categoryNumber, '01');
    expect(field.source, contains('configuration-dictionary.zh-CN.md#L'));
  });

  test('catalog codec exports a deterministic complete snapshot', () {
    final catalog = builtInCatalog();
    final codec = CatalogCodec();
    final encoded = codec.encode(catalog);
    final decoded = codec.decode(encoded);

    expect(codec.encode(decoded), encoded);
    expect(decoded.categories, hasLength(22));
    expect(decoded.options, hasLength(catalog.options.length));
    expect(decoded.policies, hasLength(235));
    expect(decoded.configurationFields, hasLength(242));
    expect(decoded.recipes, hasLength(22));
    expect(decoded.scenarios, hasLength(8));
    expect(decoded.verticalCapabilities, hasLength(28));
    expect(decoded.sources, hasLength(6));
    expect(encoded, contains('zero.prototype.catalog'));
    expect(encoded, contains('"schemaVersion": "1.3.0"'));
    expect(encoded, contains('"candidateKind": "workflow"'));
    expect(decoded.option('AUTH.STEP')!.candidateKind,
        CatalogCandidateKind.workflow);
  });

  test('catalog codec reads a 1.0 snapshot without optional capability data',
      () {
    final document = jsonDecode(CatalogCodec().encode(builtInCatalog()))
        as Map<String, dynamic>;
    document['schemaVersion'] = '1.0.0';
    final oldCatalog = Map<String, dynamic>.from(document['catalog'] as Map)
      ..remove('verticalCapabilities')
      ..remove('scenarios');
    document['catalog'] = oldCatalog;

    final decoded = CatalogCodec().decode(jsonEncode(document));
    expect(decoded.verticalCapabilities, isEmpty);
    expect(decoded.scenarios, isEmpty);
  });

  test('catalog codec defaults candidate kind in a 1.2 snapshot', () {
    final document = jsonDecode(CatalogCodec().encode(builtInCatalog()))
        as Map<String, dynamic>;
    document['schemaVersion'] = '1.2.0';
    final oldCatalog = Map<String, dynamic>.from(document['catalog'] as Map);
    oldCatalog['options'] = (oldCatalog['options'] as List)
        .map((item) =>
            Map<String, dynamic>.from(item as Map)..remove('candidateKind'))
        .toList(growable: false);
    document['catalog'] = oldCatalog;

    final decoded = CatalogCodec().decode(jsonEncode(document));
    expect(
      decoded.option('AUTH.STEP')!.candidateKind,
      CatalogCandidateKind.implementation,
    );
  });

  test('catalog codec defaults missing status in an intermediate snapshot', () {
    final document = jsonDecode(CatalogCodec().encode(builtInCatalog()))
        as Map<String, dynamic>;
    document['schemaVersion'] = '1.1.0';
    final oldCatalog = Map<String, dynamic>.from(document['catalog'] as Map);
    for (final key in ['scenarios', 'verticalCapabilities']) {
      oldCatalog[key] = (oldCatalog[key] as List)
          .map((item) =>
              Map<String, dynamic>.from(item as Map)..remove('status'))
          .toList(growable: false);
    }
    document['catalog'] = oldCatalog;

    final decoded = CatalogCodec().decode(jsonEncode(document));
    expect(decoded.scenarios.first.status.decision, DecisionState.pending);
    expect(
      decoded.verticalCapabilities.first.status.implementation,
      ImplementationState.absent,
    );
  });

  test('catalog codec rejects unknown schema major', () {
    const source = '''
      {"schema":"zero.prototype.catalog","schemaVersion":"2.0.0","catalog":{}}
    ''';
    expect(
      () => CatalogCodec().decode(source),
      throwsA(isA<CatalogSchemaException>()),
    );
  });

  test('catalog validator reports a dangling relationship', () {
    const catalog = CatalogSnapshot(
      version: 'test',
      categories: [
        CatalogCategory(
          id: 'topic.01',
          number: '01',
          title: 'test',
          optionIds: ['A'],
        ),
        CatalogCategory(
          id: 'topic.22',
          number: '22',
          title: '扩展',
          optionIds: const [],
          extensionSlot: true,
        ),
      ],
      options: [
        CatalogOption(
          id: 'A',
          categoryId: 'topic.01',
          title: 'A',
          description: 'A',
          relation: SelectionRelation.single,
          scope: ScopeKind.project,
          requires: ['MISSING'],
        ),
      ],
    );
    expect(
      CatalogValidator().validate(catalog).map((item) => item.code),
      contains('CAT-06'),
    );
  });

  test('catalog validator rejects duplicate topic numbers', () {
    const catalog = CatalogSnapshot(
      version: 'test',
      categories: [
        CatalogCategory(
          id: 'topic.01.a',
          number: '01',
          title: '重复主题',
          optionIds: const [],
        ),
        CatalogCategory(
          id: 'topic.01.b',
          number: '01',
          title: '重复主题',
          optionIds: const [],
        ),
        CatalogCategory(
          id: 'topic.22',
          number: '22',
          title: '扩展',
          optionIds: const [],
          extensionSlot: true,
        ),
      ],
      options: const [],
    );
    expect(
      CatalogValidator().validate(catalog).map((item) => item.code),
      containsAll(<String>['CAT-05', 'CAT-14']),
    );
  });

  test('catalog validator rejects a candidate omitted from its category', () {
    const catalog = CatalogSnapshot(
      version: 'test',
      categories: [
        CatalogCategory(
          id: 'topic.01',
          number: '01',
          title: 'test',
          optionIds: const [],
        ),
        CatalogCategory(
          id: 'topic.22',
          number: '22',
          title: '扩展',
          optionIds: const [],
          extensionSlot: true,
        ),
      ],
      options: [
        CatalogOption(
          id: 'A',
          categoryId: 'topic.01',
          title: 'A',
          description: 'A',
          relation: SelectionRelation.single,
          scope: ScopeKind.project,
        ),
      ],
    );
    expect(
      CatalogValidator().validate(catalog).map((item) => item.code),
      contains('CAT-15'),
    );
  });

  test('catalog validator rejects a reserved topic mapped as a capability', () {
    final json = builtInCatalog().toJson();
    final capability = Map<String, dynamic>.from(
      (json['verticalCapabilities'] as List).first as Map,
    )..['topicNumbers'] = ['22'];
    json['verticalCapabilities'] = [
      capability,
      ...(json['verticalCapabilities'] as List).skip(1),
    ];
    final catalog = CatalogSnapshot.fromJson(json);

    expect(
      CatalogValidator().validate(catalog).map((item) => item.code),
      contains('CAT-18'),
    );
  });
}
