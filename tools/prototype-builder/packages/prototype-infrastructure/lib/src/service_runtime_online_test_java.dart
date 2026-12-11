import 'package:prototype_application/prototype_application.dart';
import 'package:prototype_catalog/prototype_catalog.dart';
import 'package:prototype_domain/prototype_domain.dart';
import 'service_runtime_state_test_java.dart';
import 'service_runtime_discovery_test_java.dart';

/// 所选在线能力的实际资源/业务交汇测试；只生成JUnit，不启动进程或绕过正式准入。
String serviceRuntimeOnlineTestJava(ServiceAssemblyPlan plan,
    {List<ServiceDesign>? selectedServices}) {
  final services = selectedServices ?? plan.services;
  final features = services.expand((s) => s.features).toSet();
  final chat = features.contains(OnlineCapability.chat);
  final friends = features.contains(OnlineCapability.friends);
  final ranking = features.contains(OnlineCapability.ranking);
  final boss = features.contains(OnlineCapability.worldBoss);
  final network = services.any((s) => s.remote);
  final getters = <String>[
    if (features.contains(OnlineCapability.userData)) 'documents',
    if (features.contains(OnlineCapability.statePush) || chat || boss) 'topics',
    if (chat) ...['chat', 'chatOperations'],
    if (friends) ...['friends', 'friendshipOperations'],
    if (ranking) ...['ranking', 'rankingOperations'],
    if (boss) ...['boss', 'bossOperations'],
  ];
  final counted = <String>[
    if (chat) ...[
      'public Set<String> chatChannels() { calls.incrementAndGet(); return ServiceRules.super.chatChannels(); }',
      'public ChatAccess chatAccess() { calls.incrementAndGet(); return ServiceRules.super.chatAccess(); }',
    ],
    if (friends)
      'public FriendshipAccess friendshipAccess() { calls.incrementAndGet(); return ServiceRules.super.friendshipAccess(); }',
    if (ranking)
      'public RankingOperations.RankingReadAccess rankingReadAccess() { calls.incrementAndGet(); return ServiceRules.super.rankingReadAccess(); }',
    if (boss) ...[
      'public List<BossDefinition> bossDefinitions() { calls.incrementAndGet(); return ServiceRules.super.bossDefinitions(); }',
      'public BossAccessPolicy bossAccess() { calls.incrementAndGet(); return ServiceRules.super.bossAccess(); }',
      'public BossResultValidator bossValidator() { calls.incrementAndGet(); return ServiceRules.super.bossValidator(); }',
      'public Clock bossClock() { calls.incrementAndGet(); return ServiceRules.super.bossClock(); }',
    ],
  ];
  final bad = chat
      ? 'public Set<String> chatChannels() { return Set.of("invalid/channel"); }'
      : boss
          ? 'public List<BossDefinition> bossDefinitions() { return List.of(); }'
          : friends
              ? 'public FriendshipAccess friendshipAccess() { return null; }'
              : ranking
                  ? 'public RankingOperations.RankingReadAccess rankingReadAccess() { return null; }'
                  : '';
  return _base
      .replaceAll('@STATE_TEST_SUPPORT@',
          plan.stateDomains.isNotEmpty ? serviceStateTestFieldsJava : '')
      .replaceAll(
          '@STATE_TEST_CONFIGURATION@',
          plan.stateDomains.isNotEmpty
              ? 'stateTests.configure(values, ServiceApplication.SERVICES);'
              : '')
      .replaceAll('@DISCOVERY_TEST_CONFIGURATION@',
          discoveryTestSetup(plan.discoveryServices.isNotEmpty || plan.nacosDirectDirectories.isNotEmpty || plan.leaseDirectories.isNotEmpty))
      .replaceAll(
          '@REMOTE_TEST_CONFIGURATION@',
          services.any((s) => plan.kafkaBrokers.containsKey(s.id)) || plan.calls.any((c) =>
                  c.transport == ServiceCallTransport.kafka &&
                  services.any((s) => s.id == c.source || s.id == c.target))
              ? 'ServiceTestRemote.configure(values, ServiceApplication.SERVICES);'
              : '')
      .replaceAll(
          '@TLS_CONFIGURATION@',
          plan.network && !plan.collectorOnly
              ? 'ServiceTestTls.configure(values, temporary, ServiceApplication.SERVICES);'
              : '')
      .replaceAll(
          '@IMPORTS@',
          [
            if (chat) 'import group.zn.zero.social.chat.ChatAccess;',
            if (friends)
              'import group.zn.zero.social.friends.FriendshipAccess;',
            if (ranking)
              'import group.zn.zero.ranking.ScoreMergeMode;\nimport group.zn.zero.ranking.SeasonState;',
            if (boss)
              '''import group.zn.zero.boss.BossAccessPolicy;
import group.zn.zero.boss.BossDefinition;
import group.zn.zero.boss.BossEffect;
import group.zn.zero.boss.BossErrorCode;
import group.zn.zero.boss.BossGrant;
import group.zn.zero.boss.BossResultValidator;
import group.zn.zero.boss.QuotaActionValidator;
import java.time.Clock;
import java.time.Instant;
import java.time.ZoneId;''',
          ].join('\n'))
      .replaceAll(
          '@PARAMETERS@',
          serviceRuntimeParameters
              .where((p) =>
                  !p.path.startsWith(serviceTraceParameterPrefix) &&
                  !p.path.startsWith(serviceReadRetryParameterPrefix) &&
                  !p.path.startsWith(serviceDiscoveryParameterPrefix) &&
                  !p.path.startsWith(serviceLocalCallParameterPrefix) &&
                  !p.path.startsWith(serviceLocalCacheParameterPrefix))
              .map((p) => 'Map.entry("${p.path}", "${p.defaultValue}")')
              .join(',\n        '))
      .replaceAll('@COUNTED_RULES@',
          counted.map((s) => '@Override $s').join('\n            '))
      .replaceAll('@BAD_RULE_TEST@',
          bad.isEmpty ? '' : _badRules.replaceAll('@BAD_RULE@', bad))
      .replaceAll(
          '@CLOSED_GETTERS@',
          getters
              .map((name) =>
                  'assertThrows(IllegalStateException.class, resources::$name);')
              .join('\n        '))
      .replaceAll(
          '@TESTS@',
          [
            if (chat)
              _chat.replaceAll(
                  '@CHAT_SUBSCRIPTION@', network ? _chatSubscription : ''),
            if (friends) _friends,
            if (ranking) _ranking,
            if (boss) _boss,
          ].join('\n'));
}

const _base = r'''package group.zn.zero.prototype;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
@IMPORTS@

/** 真正装配选中的资源、规则与业务入口；不使用网络评分口或假owner。 @author zn */
class ServiceOnlineAssemblyTest {
    @TempDir Path temporary;
    @STATE_TEST_SUPPORT@
    // 受控验收覆盖共享元数据默认值；各测试再显式降低预算并触发真实边界。
    private static final Map<String, String> DEFAULTS = Map.ofEntries(@PARAMETERS@);

    @Test void preparedCapturesOnlySelectedRulesOnceAndBusinessFailureRollsBack() throws Exception {
        for (var original : ServiceApplication.SERVICES) {
            var calls = new AtomicInteger();
            var rules = counted(calls);
            var empty = new ServiceSpec(original.id(), false, false, false, false, false, false, false);
            assertThrows(IllegalArgumentException.class, () -> ServiceResources.prepare(empty, settings(empty, Map.of()), Set.of("bad/subject"), rules));
            var emptyPrepared = ServiceResources.prepare(empty, settings(empty, Map.of()), Set.of("alice"), rules);
            assertEquals(0, calls.get());
            try (var unused = new ServiceResources(emptyPrepared)) {
                assertEquals(Set.of("alice"), unused.subjects());
                assertThrows(UnsupportedOperationException.class, () -> unused.subjects().add("injected"));
                unavailable(unused);
            }
            var spec = new ServiceSpec(original.id(), false, original.userData(), original.statePush(), original.chat(), original.friends(), original.ranking(), original.worldBoss());
            var subjects = new java.util.LinkedHashSet<>(Set.of("alice", "bob"));
            var prepared = ServiceResources.prepare(spec, settings(spec, Map.of()), subjects, rules); subjects.clear();
            int expected = (spec.chat() ? 2 : 0) + (spec.friends() ? 1 : 0) + (spec.ranking() ? 1 : 0) + (spec.worldBoss() ? 4 : 0);
            assertEquals(expected, calls.get());
            var owned = new ServiceResources(prepared);
            assertEquals(Set.of("alice", "bob"), owned.subjects());
            assertEquals(expected, calls.get());
            assertThrows(IllegalStateException.class, () -> new ServiceResources(prepared));
            owned.close(); owned.close(); owned.drained().toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals(spec, owned.spec());
            unavailable(owned);
        }
        var captured = new AtomicReference<ServiceResources>();
        assertThrows(IllegalStateException.class, () -> new ServiceApplication(applicationSettings(), id -> resources -> {
            captured.set(resources); throw new IllegalStateException("business construction rejected");
        }));
        assertNotNull(captured.get());
        assertTrue(captured.get().drained().toCompletableFuture().isDone());
        unavailable(captured.get());
    }

    @BAD_RULE_TEST@
    @TESTS@

    private static void unavailable(ServiceResources resources) {
        @CLOSED_GETTERS@
    }

    private static ServiceRules counted(AtomicInteger calls) {
        return new ServiceRules() {
            @COUNTED_RULES@
        };
    }
    private static ServiceSpec only(String feature) {
        var original = ServiceApplication.SERVICES.stream().filter(s -> switch (feature) {
            case "chat" -> s.chat(); case "friends" -> s.friends(); case "ranking" -> s.ranking(); case "boss" -> s.worldBoss(); default -> false;
        }).findFirst().orElseThrow();
        return new ServiceSpec(original.id(), false, false, false, feature.equals("chat"), feature.equals("friends"), feature.equals("ranking"), feature.equals("boss"));
    }
    private static ServiceSettings settings(ServiceSpec spec, Map<String, String> overrides) throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        DEFAULTS.forEach((key, value) -> values.put(spec.id() + "." + key, value));
        overrides.forEach((key, value) -> values.put(spec.id() + ".runtime." + key, value));
        return ServiceSettings.checked(values);
    }
    /** 只用于构造阶段回滚；业务工厂必然先失败，所以没有监听取得。 */
    private ServiceSettings applicationSettings() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        byte[] token = new byte[32]; new java.security.SecureRandom().nextBytes(token);
        String digest = java.util.HexFormat.of().formatHex(java.security.MessageDigest.getInstance("SHA-256").digest(token));
        Path credentials = temporary.resolve("identity.txt"); Files.writeString(credentials, "local\t" + digest + "\n");
        for (var spec : ServiceApplication.SERVICES) {
            DEFAULTS.forEach((key, value) -> values.put(spec.id() + "." + key, value));
            if (spec.remote()) values.put(spec.id() + ".credentialsFile", credentials.toString());
        }
        @TLS_CONFIGURATION@
        @REMOTE_TEST_CONFIGURATION@
        @STATE_TEST_CONFIGURATION@@DISCOVERY_TEST_CONFIGURATION@
        return ServiceSettings.checked(values);
    }
    private static JsonObject request(String operation, String... fields) {
        var value = new JsonObject(); value.addProperty("operation", operation);
        for (int index = 0; index < fields.length; index += 2) value.addProperty(fields[index], fields[index + 1]);
        return value;
    }
    private static JsonObject result(JsonObject response) {
        assertTrue(response.get("ok").getAsBoolean(), response.toString()); return response.getAsJsonObject("result");
    }
    private static void error(JsonObject response, String code) {
        assertFalse(response.get("ok").getAsBoolean()); assertEquals(code, response.get("errorCode").getAsString());
    }
    private static JsonObject snapshot(byte[] bytes) { return ServiceJson.parse(new String(bytes, java.nio.charset.StandardCharsets.UTF_8)); }
}
''';

const _badRules =
    r'''@Test void invalidRulesFailBeforeAnyBusinessFactory() throws Exception {
        var factories = new AtomicInteger();
        assertThrows(RuntimeException.class, () -> new ServiceApplication(applicationSettings(), id -> resources -> {
            factories.incrementAndGet(); return new DefaultServiceBusiness(resources);
        }, id -> new ServiceRules() { @Override @BAD_RULE@ }));
        assertEquals(0, factories.get());
    }''';

const _chat =
    r'''@Test void chatUsesCapturedChannelsDynamicAclAndActualWindowReceiptBudgets() throws Exception {
        var spec = only("chat"); var allowed = new AtomicBoolean(true); var channels = new java.util.LinkedHashSet<>(Set.of("custom"));
        var rules = new ServiceRules() {
            @Override public Set<String> chatChannels() { return channels; }
            @Override public ChatAccess chatAccess() { return (subject, channel, action) -> allowed.get(); }
        };
        var limits = settings(spec, Map.of("chat.maxMessagesPerChannel", "1", "chat.maxQueryMessages", "1", "chat.maxReceiptsPerChannel", "2", "chat.maxReceiptsTotal", "2"));
        var prepared = ServiceResources.prepare(spec, limits, Set.of("alice", "bob"), rules); channels.clear();
        try (var resources = new ServiceResources(prepared)) {
            var business = new DefaultServiceBusiness(resources); var topic = ChatOperations.topic("custom");
            var initial = resources.topics().snapshot(topic); assertEquals(0, initial.version());
            assertEquals(resources.chat().epoch(), snapshot(initial.payload()).get("epoch").getAsString());
            assertEquals("0", snapshot(initial.payload()).get("lastSequence").getAsString());
            var seen = new ArrayList<Long>();
            try (var subscription = resources.topics().subscribe(topic, value -> { seen.add(value.version()); return CompletableFuture.completedFuture(null); })) {
                var send = request("chatSend", "channel", "custom", "operationId", "first", "text", "hello");
                var first = result(business.execute("alice", send)).getAsJsonObject("message");
                assertEquals(first, result(business.execute("alice", send)).getAsJsonObject("message"));
                result(business.execute("alice", request("chatSend", "channel", "custom", "operationId", "second", "text", "later")));
                assertEquals(List.of(0L, 1L, 2L), seen);
                var history = result(business.execute("bob", request("chatHistory", "channel", "custom", "afterSequence", "0", "limit", "1")));
                assertTrue(history.get("historyGap").getAsBoolean()); assertEquals(1, history.getAsJsonArray("messages").size());
                var receipt = result(business.execute("alice", request("chatReceipt", "channel", "custom", "epoch", resources.chat().epoch(), "operationId", "first")));
                assertEquals(first, receipt.getAsJsonObject("message"));
                error(business.execute("bob", request("chatSend", "channel", "custom", "operationId", "third", "text", "full")), "SOCIAL_CAPACITY");
                @CHAT_SUBSCRIPTION@
                allowed.set(false);
                error(business.execute("bob", request("chatHistory", "channel", "custom", "afterSequence", "0", "limit", "1")), "SOCIAL_FORBIDDEN");
                allowed.set(true);
                error(business.execute("unknown", request("chatHistory", "channel", "custom", "afterSequence", "0", "limit", "1")), "SOCIAL_FORBIDDEN");
            }
            resources.close(); assertThrows(IllegalStateException.class, resources::chat);
        }
        assertThrows(IllegalArgumentException.class, () -> ServiceResources.prepare(spec,
                settings(spec, Map.of("topics.maxPayloadBytes", "1")), Set.of("alice"), new ServiceRules() { }));
        assertThrows(IllegalArgumentException.class, () -> ServiceResources.prepare(spec,
                settings(spec, Map.of("topics.maxTopics", "1")), Set.of("alice"), new ServiceRules() {
                    @Override public Set<String> chatChannels() { return Set.of("one", "two"); }
                }));
    }''';

const _chatSubscription =
    r'''var grant = ServiceSubscriptions.resolve(resources, "alice", request("subscribe", "kind", "chat", "channel", "custom"));
                grant.authorize().run(); allowed.set(false);
                assertThrows(RuntimeException.class, grant.authorize()::run); allowed.set(true);''';

const _friends =
    r'''@Test void friendsApplyBilateralCasPermissionsReplayAndTombstoneBudget() throws Exception {
        var spec = only("friends"); var allowed = new AtomicBoolean(true);
        var rules = new ServiceRules() { @Override public FriendshipAccess friendshipAccess() {
            return (subject, target, action) -> allowed.get();
        }};
        var settings = settings(spec, Map.of("friends.maxPairs", "1", "friends.maxPairsPerSubject", "1",
                "friends.maxPendingPerSubject", "1", "friends.maxFriendsPerSubject", "1", "friends.maxPageSize", "1"));
        try (var resources = new ServiceResources(ServiceResources.prepare(spec, settings, Set.of("alice", "bob", "carol"), rules))) {
            var business = new DefaultServiceBusiness(resources);
            var invitation = request("friendsRequest", "target", "bob", "expectedVersion", "0", "operationId", "invite");
            var first = result(business.execute("alice", invitation)); assertEquals(first, result(business.execute("alice", invitation)));
            error(business.execute("bob", request("friendsAccept", "target", "alice", "expectedVersion", "0", "operationId", "stale")), "SOCIAL_VERSION_CONFLICT");
            var accepted = result(business.execute("bob", request("friendsAccept", "target", "alice", "expectedVersion", "1", "operationId", "accept")));
            assertEquals("ACCEPTED", accepted.getAsJsonObject("relationship").get("state").getAsString());
            assertEquals(1, result(business.execute("alice", request("friendsList", "afterTarget", "", "limit", "1"))).getAsJsonArray("relationships").size());
            var receipt = result(business.execute("alice", request("friendsReceipt", "epoch", resources.friends().epoch(), "operationId", "invite")));
            assertEquals("PENDING", receipt.getAsJsonObject("relationship").get("state").getAsString());
            allowed.set(false); error(business.execute("alice", request("friendsList", "afterTarget", "", "limit", "1")), "SOCIAL_FORBIDDEN"); allowed.set(true);
            error(business.execute("alice", request("friendsRequest", "target", "unknown", "expectedVersion", "0", "operationId", "invalid-target")), "SOCIAL_FORBIDDEN");
            result(business.execute("alice", request("friendsRemove", "target", "bob", "expectedVersion", "2", "operationId", "remove")));
            error(business.execute("alice", request("friendsRequest", "target", "carol", "expectedVersion", "0", "operationId", "over-budget")), "SOCIAL_CAPACITY");
            resources.close(); assertThrows(IllegalStateException.class, resources::friends);
        }
    }''';

const _ranking =
    r'''@Test void rankingStartsDeclaredSeasonAndKeepsTrustedWritesSeparateFromReads() throws Exception {
        var spec = only("ranking"); var allowed = new AtomicBoolean(true);
        var limits = settings(spec, Map.of("ranking.maxBoards", "1", "ranking.maxEntriesPerBoard", "1", "ranking.maxEntriesTotal", "1",
                "ranking.maxQueryEntries", "1", "ranking.maxReceiptsPerBoard", "2", "ranking.maxReceiptsTotal", "2"));
        var rules = new ServiceRules() { @Override public RankingOperations.RankingReadAccess rankingReadAccess() {
            return (subject, rankingId, seasonId) -> allowed.get();
        }};
        try (var resources = new ServiceResources(ServiceResources.prepare(spec, limits, Set.of("alice", "bob"), rules))) {
            var owner = resources.ranking(); var business = new DefaultServiceBusiness(resources);
            assertEquals(SeasonState.OPEN, owner.seasonState("r", "s", 1));
            var first = owner.submitScore("r", "s", "alice", -7, 0, ScoreMergeMode.SET, 1, "first");
            assertThrows(RuntimeException.class, () -> owner.submitScore("r", "s", "bob", 2, 0, ScoreMergeMode.SET, 2, "excess-player"));
            owner.submitScore("r", "s", "alice", 99, 0, ScoreMergeMode.SET, 3, "later");
            assertThrows(RuntimeException.class, () -> owner.submitScore("r", "s", "alice", 1, 0, ScoreMergeMode.ADD, 4, "excess-receipt"));
            var self = result(business.execute("alice", request("rankingSelf", "rankingId", "r", "seasonId", "s")));
            assertEquals("99", self.getAsJsonObject("self").get("score").getAsString());
            var receipt = result(business.execute("alice", request("rankingReceipt", "epoch", owner.epoch(), "rankingId", "r", "seasonId", "s", "seasonSequence", "1", "sequence", "1", "operationId", "first")));
            assertEquals(Long.toString(first.score()), receipt.getAsJsonObject("entry").get("score").getAsString());
            error(business.execute("alice", request("submitScore", "score", "100000")), "OPERATION_NOT_SELECTED");
            error(business.execute("unknown", request("rankingTop", "rankingId", "r", "seasonId", "s", "limit", "1")), "FORBIDDEN");
            allowed.set(false); error(business.execute("alice", request("rankingTop", "rankingId", "r", "seasonId", "s", "limit", "1")), "FORBIDDEN");
            assertEquals(99, owner.queryTop("r", "s", 1).getFirst().score());
            resources.close(); assertThrows(IllegalStateException.class, resources::ranking);
        }
    }''';

const _boss =
    r'''@Test void bossReferenceRulesBindActualInitialStateAndOriginalReceipt() throws Exception {
        var spec = only("boss"); var clock = new MutableClock();
        var rules = bossRules(clock, QuotaActionValidator.defaults());
        try (var resources = new ServiceResources(ServiceResources.prepare(spec, settings(spec, Map.of()), Set.of("alice", "bob"), rules))) {
            var business = new DefaultServiceBusiness(resources);
            var initial = snapshot(resources.topics().snapshot(BossOperations.topic("arena")).payload());
            assertEquals(resources.boss().epoch(), initial.get("epoch").getAsString()); assertEquals("100", initial.get("hp").getAsString());
            var permit = result(business.execute("alice", request("bossIssue", "bossId", "arena"))); clock.advance(1000);
            var submit = bossSubmit(permit, "reference"); var committed = result(business.execute("alice", submit)).getAsJsonObject("receipt");
            assertEquals("COMMITTED", committed.get("outcome").getAsString()); assertEquals("20", committed.get("damage").getAsString());
            assertEquals("80", snapshot(resources.topics().snapshot(BossOperations.topic("arena")).payload()).get("hp").getAsString());
            assertEquals(committed, result(business.execute("alice", submit)).getAsJsonObject("receipt"));
            assertEquals(committed, result(business.execute("alice", request("bossReceipt", "epoch", permit.get("epoch").getAsString(), "operationId", "reference"))).getAsJsonObject("receipt"));
            var unknown = result(business.execute("alice", request("bossReceipt", "epoch", "0".repeat(64), "operationId", "reference")));
            assertEquals("UNKNOWN_EPOCH", unknown.get("status").getAsString());
            var injected = submit.deepCopy(); injected.addProperty("damage", "999"); error(business.execute("alice", injected), "INVALID_REQUEST");
            error(business.execute("unknown", request("bossIssue", "bossId", "arena")), BossErrorCode.FORBIDDEN.code());
            assertEquals(80, resources.boss().snapshot("alice", "arena").hp());
        }
        assertThrows(IllegalArgumentException.class, () -> ServiceResources.prepare(spec,
                settings(spec, Map.of("topics.maxPayloadBytes", "1")), Set.of("alice"), rules));
    }

    @Test void replacedBossValidatorCommitsOnceAcrossConcurrentVersions() throws Exception {
        var spec = only("boss"); var clock = new MutableClock(); var entered = new CountDownLatch(2); var release = new CountDownLatch(1);
        var validations = new AtomicInteger();
        var rules = bossRules(clock, (context, evidence) -> {
            validations.incrementAndGet(); entered.countDown(); await(release); return new BossEffect(7);
        });
        try (var resources = new ServiceResources(ServiceResources.prepare(spec, settings(spec, Map.of()), Set.of("alice", "bob"), rules));
             var executor = Executors.newFixedThreadPool(2)) {
            var business = new DefaultServiceBusiness(resources);
            var alice = result(business.execute("alice", request("bossIssue", "bossId", "arena")));
            var bob = result(business.execute("bob", request("bossIssue", "bossId", "arena"))); clock.advance(1000);
            var first = executor.submit(() -> business.execute("alice", bossSubmit(alice, "one")));
            var second = executor.submit(() -> business.execute("bob", bossSubmit(bob, "two")));
            try { assertTrue(entered.await(2, TimeUnit.SECONDS)); } finally { release.countDown(); }
            var outcomes = List.of(result(first.get(2, TimeUnit.SECONDS)).getAsJsonObject("receipt"), result(second.get(2, TimeUnit.SECONDS)).getAsJsonObject("receipt"));
            assertEquals(1, outcomes.stream().filter(value -> value.get("outcome").getAsString().equals("COMMITTED")).count());
            assertEquals(1, outcomes.stream().filter(value -> value.get("outcome").getAsString().equals("REJECTED")).count());
            assertEquals(2, validations.get()); assertEquals(93, resources.boss().snapshot("alice", "arena").hp());
            assertEquals(1, resources.topics().snapshot(BossOperations.topic("arena")).version());
        }
    }

    @Test void closeRetainsActualBossValidationResponsibilityAndCommittedReceipt() throws Exception {
        var spec = only("boss"); var clock = new MutableClock(); var entered = new CountDownLatch(1); var release = new CountDownLatch(1);
        var rules = bossRules(clock, (context, evidence) -> { entered.countDown(); await(release); return new BossEffect(7); });
        var resources = new ServiceResources(ServiceResources.prepare(spec, settings(spec, Map.of()), Set.of("alice"), rules));
        var owner = resources.boss(); var operations = resources.bossOperations();
        try (var executor = Executors.newSingleThreadExecutor()) {
            var permit = result(operations.execute("alice", request("bossIssue", "bossId", "arena"))); clock.advance(1000);
            var work = executor.submit(() -> operations.execute("alice", bossSubmit(permit, "draining")));
            try {
                assertTrue(entered.await(2, TimeUnit.SECONDS)); resources.close();
                assertThrows(IllegalStateException.class, resources::boss); assertFalse(resources.drained().toCompletableFuture().isDone());
            } finally { release.countDown(); }
            var response = work.get(2, TimeUnit.SECONDS); error(response, "BOSS_COMMITTED_NOTIFICATION_FAILED");
            assertTrue(response.get("committed").getAsBoolean());
            resources.drained().toCompletableFuture().get(2, TimeUnit.SECONDS);
            assertEquals("COMMITTED", owner.querySubmission("alice", permit.get("epoch").getAsString(), "draining").status().name());
        } finally { release.countDown(); resources.close(); }
    }

    private static ServiceRules bossRules(MutableClock clock, BossResultValidator validator) {
        return new ServiceRules() {
            @Override public List<BossDefinition> bossDefinitions() { return List.of(new BossDefinition("arena", QuotaActionValidator.RULE_VERSION, 100)); }
            @Override public BossAccessPolicy bossAccess() { return (subject, bossId) -> new BossGrant("test-v1", 2, 3, 40); }
            @Override public BossResultValidator bossValidator() { return validator; }
            @Override public Clock bossClock() { return clock; }
        };
    }
    private static JsonObject bossSubmit(JsonObject permit, String operationId) {
        var request = request("bossSubmit", "epoch", permit.get("epoch").getAsString(), "attemptId", permit.get("attemptId").getAsString(),
                "operationId", operationId, "expectedVersion", permit.get("bossVersion").getAsString());
        var action = new JsonObject(); action.addProperty("sequence", "1"); action.addProperty("actionId", "strike"); action.addProperty("elapsedMillis", "1000");
        var actions = new JsonArray(); actions.add(action); request.add("actions", actions); return request;
    }
    private static void await(CountDownLatch latch) {
        try { if (!latch.await(2, TimeUnit.SECONDS)) throw new IllegalStateException("test latch deadline"); }
        catch (InterruptedException failure) { Thread.currentThread().interrupt(); throw new IllegalStateException(failure); }
    }
    private static final class MutableClock extends Clock {
        private final AtomicLong value = new AtomicLong(1000);
        void advance(long millis) { value.addAndGet(millis); }
        @Override public long millis() { return value.get(); }
        @Override public Instant instant() { return Instant.ofEpochMilli(millis()); }
        @Override public ZoneId getZone() { return java.time.ZoneOffset.UTC; }
        @Override public Clock withZone(ZoneId zone) { return this; }
    }''';
