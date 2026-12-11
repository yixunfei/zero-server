import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceCacheAccessTestJava(List<LocalCacheAccessPlan> accesses) {
  final bindings = accesses.map((access) =>
      'new Binding(${jsonEncode(access.id)}, ${jsonEncode(access.owner)}, ${jsonEncode(access.module.spec.id)})');
  return _test.replaceAll('@BINDINGS@', bindings.join(',\n        '));
}

const _test = r'''package group.zn.zero.prototype;

import group.zn.zero.cache.CacheService;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 资源关系只借用指定实例，并受原 owner 和生命周期约束。 @author zn */
class ServiceCacheAccessTest {
    private record Binding(String id, String owner, String module) { }
    private static final List<Binding> BINDINGS = List.of(
        @BINDINGS@);

    @Test void selectedLinksBorrowExistingCacheFromItsOwner() throws Exception {
        var settings = ServiceSettings.load(null);
        var other = new ServiceSpec("unselected:owner", false, false, false, false, false, false, false);
        try (var outsider = new ServiceResources(other, settings, Set.of("local"))) {
            for (var binding : BINDINGS) {
                var spec = new ServiceSpec(binding.owner(), false, false, false, false, false, false, false,
                        Set.of(), Set.of(binding.module()));
                CacheService<String, String> borrowed;
                try (var owner = new ServiceResources(spec, settings, Set.of("local"))) {
                    borrowed = owner.localCacheForLink(binding.id());
                    assertSame(owner.localCache(binding.module()), borrowed);
                    assertThrows(IllegalArgumentException.class, () -> owner.localCacheForLink("unselected:link"));
                    assertThrows(IllegalArgumentException.class, () -> owner.localCacheForLink(null));
                    assertThrows(IllegalArgumentException.class, () -> outsider.localCacheForLink(binding.id()));
                }
                assertThrows(IllegalStateException.class, () -> borrowed.get("probe"));
            }
        }
    }
}
''';
