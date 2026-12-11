import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

import 'service_runtime_state_java.dart' show serviceStateResourceId;

Map<String, String> serviceScopeMigrationJavaFiles(ServiceAssemblyPlan plan) {
  if (plan.scopeMigrations.isEmpty) return const {};
  const main = 'src/main/java/group/zn/zero/prototype/';
  const test = 'src/test/java/group/zn/zero/prototype/';
  return {
    '${main}ScopeMigrationDryRun.java': _java.replaceAll(
      '@PLANS@',
      plan.scopeMigrations.map(_plan).join(',\n            '),
    ),
    '${test}ScopeMigrationDryRunTest.java': _test,
  };
}

String _plan(ScopeMigrationPlan plan) {
  final spec = plan.spec;
  return 'new Plan(${jsonEncode(spec.id)}, '
      '${_address(plan, source: true)}, ${_address(plan, source: false)}, '
      '${spec.sourceRoutingEpoch}L, ${spec.targetRoutingEpoch}L, '
      '${spec.sourceCheckpointVersion}L, ${spec.targetCheckpointVersion}L, '
      '${jsonEncode(spec.schemaVersion)}, ${jsonEncode(spec.codecVersion)}, '
      '${jsonEncode(spec.ruleRef)}, ${jsonEncode(spec.aliasMappingRef)})';
}

String _address(ScopeMigrationPlan plan, {required bool source}) {
  final side = source ? plan.source : plan.target;
  final resource = serviceStateResourceId(
    plan.projectId,
    side.scope,
    side.domain.id,
  );
  return 'new Address(${jsonEncode(plan.projectId)}, '
      '${jsonEncode(side.scope.namespace)}, ${jsonEncode(side.domain.id)}, '
      '${side.domain.generation}L, ${jsonEncode(resource)})';
}

const _java = r'''package group.zn.zero.prototype;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Objects;
import java.util.regex.Pattern;

/** 仅接收检查点元数据，调用用户提供的纯审查规则。预览不取得持久资源。 @author zn */
public final class ScopeMigrationDryRun {
    private static final List<Plan> PLANS = List.of(
            @PLANS@);
    private static final Pattern IDENTIFIER = Pattern.compile("[A-Za-z0-9][A-Za-z0-9_.-]{0,95}");
    private static final Pattern RULE_CODE = Pattern.compile("[A-Z][A-Z0-9_]{0,63}");

    private ScopeMigrationDryRun() { }

    public record Address(String projectId, String namespace, String domainRef, long generation,
            String persistentResourceId) { }

    public record Plan(String id, Address source, Address target, long sourceRoutingEpoch,
            long targetRoutingEpoch, long sourceCheckpointVersion, long targetCheckpointVersion,
            String schemaVersion, String codecVersion, String ruleRef, String aliasMappingRef) {
        public long proposedTargetRoutingEpoch() { return Math.addExact(targetRoutingEpoch, 1); }
    }

    public record Checkpoint(String projectId, String namespace, String domainRef, long generation,
            long routingEpoch, long checkpointVersion, String schemaVersion, String codecVersion,
            boolean historyComplete) { }

    public record Alias(String source, String target) {
        public Alias {
            requireIdentifier(source);
            requireIdentifier(target);
        }
    }

    public record Evidence(Checkpoint source, Checkpoint target, String aliasMappingRef, List<Alias> aliases) {
        public Evidence {
            Objects.requireNonNull(source);
            Objects.requireNonNull(target);
            if (aliasMappingRef != null) requireIdentifier(aliasMappingRef);
            if (Objects.requireNonNull(aliases).size() > 1024) {
                throw new IllegalArgumentException("at most 1024 alias mappings");
            }
            aliases = List.copyOf(aliases);
        }
    }

    /** 用户实现应为纯检查；返回空列表表示通过，最多返回 64 个稳定诊断码。 */
    @FunctionalInterface
    public interface Rules {
        List<String> review(Plan plan, Evidence evidence);
    }

    /** 调用方显式提供与蓝图 ruleRef 一致的规则。 */
    public record RuleBinding(String ref, Rules rules) {
        public RuleBinding {
            requireIdentifier(ref);
            Objects.requireNonNull(rules);
        }
    }

    public record Issue(String code, String path) { }

    public record Result(Plan plan, List<Issue> issues) {
        public Result { issues = List.copyOf(issues); }

        public boolean readyForReview() { return issues.isEmpty(); }
        public boolean executionAllowed() { return false; }
    }

    public static List<Plan> plans() { return PLANS; }

    public static Result preview(String id, Evidence evidence, RuleBinding binding) {
        Objects.requireNonNull(evidence);
        var plan = PLANS.stream().filter(candidate -> candidate.id().equals(id)).findFirst()
                .orElseThrow(() -> new IllegalArgumentException("undeclared scope migration"));
        var issues = new ArrayList<Issue>();
        checkCheckpoint(issues, "source", plan.source(), evidence.source(),
                plan.sourceRoutingEpoch(), plan.sourceCheckpointVersion(), plan);
        checkCheckpoint(issues, "target", plan.target(), evidence.target(),
                plan.targetRoutingEpoch(), plan.targetCheckpointVersion(), plan);
        checkAliases(issues, plan, evidence);
        if (plan.ruleRef() == null) issues.add(new Issue("RULES_REQUIRED", "ruleRef"));
        else if (binding == null) issues.add(new Issue("RULES_NOT_BOUND", "ruleRef"));
        else if (!plan.ruleRef().equals(binding.ref())) issues.add(new Issue("RULE_BINDING_MISMATCH", "ruleRef"));
        if (issues.isEmpty()) reviewRule(issues, plan, evidence, binding);
        return new Result(plan, issues);
    }

    private static void checkCheckpoint(List<Issue> issues, String path, Address expected, Checkpoint observed,
            long routingEpoch, long checkpointVersion, Plan plan) {
        if (!expected.projectId().equals(observed.projectId()) || !expected.namespace().equals(observed.namespace())
                || !expected.domainRef().equals(observed.domainRef()) || expected.generation() != observed.generation()) {
            issues.add(new Issue("PERSISTENT_IDENTITY_MISMATCH", path));
        }
        if (observed.routingEpoch() != routingEpoch) issues.add(new Issue("ROUTING_EPOCH_MISMATCH", path));
        if (observed.checkpointVersion() != checkpointVersion) issues.add(new Issue("CHECKPOINT_VERSION_MISMATCH", path));
        if (!plan.schemaVersion().equals(observed.schemaVersion()) || !plan.codecVersion().equals(observed.codecVersion())) {
            issues.add(new Issue("CHECKPOINT_COMPATIBILITY_MISMATCH", path));
        }
        if (!observed.historyComplete()) issues.add(new Issue("CHECKPOINT_HISTORY_INCOMPLETE", path));
    }

    private static void checkAliases(List<Issue> issues, Plan plan, Evidence evidence) {
        if (!Objects.equals(plan.aliasMappingRef(), evidence.aliasMappingRef())
                || (plan.aliasMappingRef() == null && !evidence.aliases().isEmpty())) {
            issues.add(new Issue("ALIAS_MAPPING_MISMATCH", "aliasMappingRef"));
        }
        var sources = new HashSet<String>();
        var targets = new HashSet<String>();
        for (int index = 0; index < evidence.aliases().size(); index++) {
            var alias = evidence.aliases().get(index);
            String path = "aliases." + index;
            if (!sources.add(alias.source())) issues.add(new Issue("DUPLICATE_SOURCE_ALIAS", path));
            if (!targets.add(alias.target())) issues.add(new Issue("TARGET_ALIAS_CONFLICT", path));
        }
    }

    private static void reviewRule(List<Issue> issues, Plan plan, Evidence evidence, RuleBinding binding) {
        final List<String> supplied;
        try {
            supplied = binding.rules().review(plan, evidence);
        } catch (RuntimeException failure) {
            issues.add(new Issue("RULE_REVIEW_FAILED", "ruleRef"));
            return;
        }
        if (supplied == null || supplied.size() > 64
                || supplied.stream().anyMatch(code -> code == null || !RULE_CODE.matcher(code).matches())) {
            issues.add(new Issue("RULE_REVIEW_INVALID", "ruleRef"));
            return;
        }
        for (String code : supplied) issues.add(new Issue(code, "ruleRef"));
    }

    private static void requireIdentifier(String value) {
        if (value == null || !IDENTIFIER.matcher(value).matches()) {
            throw new IllegalArgumentException("invalid migration identifier");
        }
    }
}
''';

const _test = r'''package group.zn.zero.prototype;

import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

class ScopeMigrationDryRunTest {
    @Test void metadataAndMissingRulesBlockBeforeTheUserHook() {
        var plan = ScopeMigrationDryRun.plans().getFirst();
        var matching = evidence(plan, plan.targetCheckpointVersion(), List.of());
        var missing = ScopeMigrationDryRun.preview(plan.id(), matching, null);
        assertEquals(plan.ruleRef() == null ? "RULES_REQUIRED" : "RULES_NOT_BOUND", missing.issues().getFirst().code());
        assertFalse(missing.readyForReview());
        assertFalse(missing.executionAllowed());
        var calls = new AtomicInteger();
        var wrong = new ScopeMigrationDryRun.RuleBinding("wrong-rule", (candidate, observed) -> {
            calls.incrementAndGet(); return List.of();
        });
        var old = evidence(plan, different(plan.targetCheckpointVersion()), List.of(
                new ScopeMigrationDryRun.Alias("source-a", "shared"),
                new ScopeMigrationDryRun.Alias("source-b", "shared")));
        var result = ScopeMigrationDryRun.preview(plan.id(), old, wrong);
        assertTrue(result.issues().stream().anyMatch(issue -> issue.code().equals("CHECKPOINT_VERSION_MISMATCH")));
        assertTrue(result.issues().stream().anyMatch(issue -> issue.code().equals("TARGET_ALIAS_CONFLICT")));
        assertEquals(0, calls.get());
        assertThrows(IllegalArgumentException.class, () -> ScopeMigrationDryRun.preview("unknown", matching, null));
    }

    @Test void explicitUserHookCanRejectAndItsFailureIsRedacted() {
        for (var plan : ScopeMigrationDryRun.plans()) {
            var input = evidence(plan, plan.targetCheckpointVersion(), List.of());
            if (plan.ruleRef() == null) {
                assertFalse(ScopeMigrationDryRun.preview(plan.id(), input, null).readyForReview());
                continue;
            }
            var accepted = ScopeMigrationDryRun.preview(plan.id(), input,
                    new ScopeMigrationDryRun.RuleBinding(plan.ruleRef(), (selected, observed) -> {
                        assertSame(plan, selected);
                        assertSame(input, observed);
                        return List.of();
                    }));
            assertTrue(accepted.readyForReview());
            assertFalse(accepted.executionAllowed());
            assertEquals(plan.targetRoutingEpoch() + 1, plan.proposedTargetRoutingEpoch());
            var rejected = ScopeMigrationDryRun.preview(plan.id(), input,
                    new ScopeMigrationDryRun.RuleBinding(plan.ruleRef(), (selected, observed) -> List.of("FIXTURE_CONFLICT")));
            assertEquals(List.of(new ScopeMigrationDryRun.Issue("FIXTURE_CONFLICT", "ruleRef")), rejected.issues());
            var failed = ScopeMigrationDryRun.preview(plan.id(), input,
                    new ScopeMigrationDryRun.RuleBinding(plan.ruleRef(), (selected, observed) -> {
                        throw new IllegalStateException("arbitrary extension details");
                    }));
            assertEquals(List.of(new ScopeMigrationDryRun.Issue("RULE_REVIEW_FAILED", "ruleRef")), failed.issues());
        }
    }

    private static ScopeMigrationDryRun.Evidence evidence(ScopeMigrationDryRun.Plan plan, long targetVersion,
            List<ScopeMigrationDryRun.Alias> aliases) {
        return new ScopeMigrationDryRun.Evidence(
                checkpoint(plan, plan.source(), plan.sourceRoutingEpoch(), plan.sourceCheckpointVersion()),
                checkpoint(plan, plan.target(), plan.targetRoutingEpoch(), targetVersion), plan.aliasMappingRef(), aliases);
    }

    private static ScopeMigrationDryRun.Checkpoint checkpoint(ScopeMigrationDryRun.Plan plan,
            ScopeMigrationDryRun.Address address, long epoch, long version) {
        return new ScopeMigrationDryRun.Checkpoint(address.projectId(), address.namespace(), address.domainRef(),
                address.generation(), epoch, version, plan.schemaVersion(), plan.codecVersion(), true);
    }

    private static long different(long version) { return version == 0 ? 1 : version - 1; }
}
''';
