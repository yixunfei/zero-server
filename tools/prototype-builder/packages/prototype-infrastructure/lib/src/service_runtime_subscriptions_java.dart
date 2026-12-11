import 'package:prototype_domain/prototype_domain.dart';

/// 订阅只定位已选主题；初次同步与后续投递均经同一真实业务权限检查。
String serviceSubscriptionsJava(Set<OnlineCapability> features) {
  final push = features.contains(OnlineCapability.statePush);
  final chat = features.contains(OnlineCapability.chat);
  final boss = features.contains(OnlineCapability.worldBoss);
  return '''package group.zn.zero.prototype;

import com.google.gson.JsonObject;
import java.util.Objects;
import java.util.Set;

/** 从已认证主体和严格请求取得订阅授权；频道、Boss和本人主题均不是房间。 @author zn */
public final class ServiceSubscriptions {
    private ServiceSubscriptions() { }
    /** topic仅用于路由；每次真正投递之前必须在业务执行域调用authorize，不能缓存一次允许的结果。 */
    public record Grant(String topic, Runnable authorize) {
        public Grant { Objects.requireNonNull(topic); Objects.requireNonNull(authorize); }
    }
    /** 初次授权并同步当前快照；不接收客户端主题哈希、主体、状态版本或授权属性。 */
    public static Grant resolve(final ServiceResources resources, final String subject, final JsonObject request) {
        requireSubject(resources, subject);
        if (!"subscribe".equals(ServiceJson.string(request, "operation"))) throw new IllegalArgumentException("INVALID_REQUEST");
        ${push ? '''if (!request.has("kind") && resources.spec().statePush()) {
            ServiceJson.keys(request, Set.of("operation"));
            String topic = ServiceResources.topic(subject);
            resources.topics().snapshot(topic);
            return new Grant(topic, () -> { requireSubject(resources, subject); resources.topics().snapshot(topic); });
        }''' : ''}
        String kind = ServiceJson.string(request, "kind");
        ${chat ? '''if ("chat".equals(kind) && resources.spec().chat()) {
            ServiceJson.keys(request, Set.of("operation", "kind", "channel"));
            String channel = ServiceJson.string(request, "channel");
            String topic = resources.chatOperations().subscriptionTopic(subject, channel);
            return new Grant(topic, () -> {
                requireSubject(resources, subject);
                resources.chat().history(subject, channel, 0, 1);
            });
        }''' : ''}
        ${boss ? '''if ("boss".equals(kind) && resources.spec().worldBoss()) {
            ServiceJson.keys(request, Set.of("operation", "kind", "bossId"));
            String bossId = ServiceJson.string(request, "bossId");
            String topic = resources.bossOperations().subscriptionTopic(subject, bossId);
            return new Grant(topic, () -> {
                requireSubject(resources, subject);
                resources.boss().snapshot(subject, bossId);
            });
        }''' : ''}
        throw new IllegalArgumentException("SUBSCRIPTION_NOT_SELECTED");
    }
    private static void requireSubject(final ServiceResources resources, final String subject) {
        if (subject == null || !resources.subjects().contains(subject)) throw new IllegalArgumentException("FORBIDDEN");
    }
}
''';
}
