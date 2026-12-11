/// 验收专用用户业务源码；只新增到用户目录，不覆盖任何受管文件。
///
/// 业务只依赖用户私有文档端口，因此移除推送能力后仍可原样使用。
const serviceRegenerationUserFiles = <String, String>{
  'src/main/java/game/profile/DisplayNameBusiness.java': _business,
  'src/main/java/game/profile/DisplayNameDemo.java': _demo,
  'src/test/java/game/profile/DisplayNameBusinessTest.java': _test,
};

const _business = r'''package game.profile;

import com.google.gson.JsonObject;
import group.zn.zero.data.json.UserDocumentService;
import group.zn.zero.prototype.ServiceBusiness;
import group.zn.zero.prototype.ServiceJson;
import java.util.Objects;
import java.util.Set;
import java.util.regex.Pattern;

/**
 * 用户业务示例：显示名为3..24个ASCII字母/数字/空格/下划线/连字符，以字母开头。
 * 不接受客户端指定主体、存储键或原始文档；只借用线程安全文档服务，不拥有资源。
 * 相同意图仅继承仓库最后操作回放；冲突和未知写结果直接传播，不重试或发布假成功。
 * @author zn
 */
public final class DisplayNameBusiness implements ServiceBusiness {
    private static final Pattern DISPLAY_NAME = Pattern.compile("[A-Za-z][A-Za-z0-9 _-]{2,23}");
    private final UserDocumentService documents;

    /** 由生成组合根注入已选择的用户数据能力，无线程池、存储provider或网络胶水。 */
    public DisplayNameBusiness(final UserDocumentService documents) {
        this.documents = Objects.requireNonNull(documents, "documents");
    }

    /** 可信身份来自运行入口；响应只包含逻辑profile键、文档和版本。 */
    @Override public JsonObject execute(final String trustedSubject, final JsonObject request) {
        String operation = ServiceJson.string(request, "operation");
        var command = new JsonObject();
        command.addProperty("key", "profile");
        if ("profile".equals(operation) && request.keySet().equals(Set.of("operation"))) {
            command.addProperty("operation", "read");
            return documents.execute(trustedSubject, command.toString());
        }
        if (!"setDisplayName".equals(operation)
                || !request.keySet().equals(Set.of("operation", "displayName", "expectedVersion", "operationId"))) {
            throw new IllegalArgumentException("INVALID_PROFILE_REQUEST");
        }
        String name = ServiceJson.string(request, "displayName");
        if (!DISPLAY_NAME.matcher(name).matches() || !name.equals(name.strip())) {
            throw new IllegalArgumentException("INVALID_DISPLAY_NAME");
        }
        String version = ServiceJson.string(request, "expectedVersion");
        command.addProperty("operation", "0".equals(version) ? "create" : "update");
        command.addProperty("expectedVersion", version);
        command.addProperty("operationId", ServiceJson.string(request, "operationId"));
        var document = new JsonObject();
        document.addProperty("displayName", name);
        command.add("document", document);
        return documents.execute(trustedSubject, command.toString());
    }
}
''';

const _demo = r'''package game.profile;

import group.zn.zero.prototype.ServiceApplication;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceSettings;

/** 仓库外真实进程入口：复用已生成组合根运行用户规则，关闭后退出。 @author zn */
public final class DisplayNameDemo {
    private DisplayNameDemo() { }

    /** 不读取凭据、不创建网络；固定数据仅用于可复现验收，不代表完整游戏账号产品。 */
    public static void main(final String[] args) throws Exception {
        if (args.length != 0) throw new IllegalArgumentException("no arguments expected");
        try (var application = new ServiceApplication(ServiceSettings.load(null),
                id -> resources -> new DisplayNameBusiness(resources.documents()))) {
            var created = application.executeLocal("service.players", ServiceJson.parse(
                "{\"operation\":\"setDisplayName\",\"displayName\":\"Local Hero\",\"expectedVersion\":\"0\",\"operationId\":\"create-profile\"}"));
            if (!"1".equals(created.get("version").getAsString())) throw new IllegalStateException("create failed");
            boolean rejected = false;
            try {
                application.executeLocal("service.players", ServiceJson.parse(
                    "{\"operation\":\"setDisplayName\",\"displayName\":\"<bad>\",\"expectedVersion\":\"1\",\"operationId\":\"bad-name\"}"));
            } catch (IllegalArgumentException expected) {
                rejected = "INVALID_DISPLAY_NAME".equals(expected.getMessage());
            }
            var current = application.executeLocal("service.players", ServiceJson.parse("{\"operation\":\"profile\"}"));
            if (!rejected || !"1".equals(current.get("version").getAsString())
                    || !"Local Hero".equals(current.getAsJsonObject("document").get("displayName").getAsString())) {
                throw new IllegalStateException("business rules or stored state mismatch");
            }
            System.out.println("DISPLAY_NAME_RULES_OK version=1 invalidInputRejected=true");
        }
        System.out.println("DISPLAY_NAME_CLOSED");
    }
}
''';

const _test = r'''package game.profile;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import group.zn.zero.data.json.DocumentErrorCode;
import group.zn.zero.prototype.ServiceApplication;
import group.zn.zero.prototype.ServiceJson;
import group.zn.zero.prototype.ServiceResources;
import group.zn.zero.prototype.ServiceSettings;
import group.zn.zero.prototype.ServiceSpec;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 用户业务真实调用生成资源，验证规则、身份隔离、CAS和最后意图回放。 @author zn */
class DisplayNameBusinessTest {
    @Test void usesGeneratedCompositionAndRejectsInvalidNamesBeforeMutation() throws Exception {
        try (var app = new ServiceApplication(ServiceSettings.load(null),
                id -> resources -> new DisplayNameBusiness(resources.documents()))) {
            var created = app.executeLocal("service.players", change("Local Hero", "0", "create"));
            assertEquals("1", created.get("version").getAsString());
            for (String invalid : List.of("", "ab", "<script>", " Leading", "Trailing ", "a".repeat(25))) {
                var failure = assertThrows(IllegalArgumentException.class,
                    () -> app.executeLocal("service.players", change(invalid, "1", "invalid")));
                assertEquals("INVALID_DISPLAY_NAME", failure.getMessage());
            }
            var current = app.executeLocal("service.players", read());
            assertEquals("Local Hero", current.getAsJsonObject("document").get("displayName").getAsString());
            assertEquals("1", current.get("version").getAsString());
        }
    }

    @Test void rejectsOwnerInjectionAndSeparatesAuthenticatedSubjects() throws Exception {
        try (var resources = resources()) {
            var business = new DisplayNameBusiness(resources.documents());
            business.execute("alice", change("Alice Hero", "0", "create"));
            assertCode(DocumentErrorCode.NOT_FOUND, () -> business.execute("bob", read()));
            business.execute("bob", change("Bob Hero", "0", "create"));
            for (String field : List.of("subject", "owner", "id", "domain", "document")) {
                var input = change("Alice Changed", "1", "injected");
                input.addProperty(field, "bob");
                assertThrows(IllegalArgumentException.class, () -> business.execute("alice", input));
            }
            assertEquals("Alice Hero", business.execute("alice", read()).getAsJsonObject("document").get("displayName").getAsString());
            var result = business.execute("bob", read());
            assertEquals("Bob Hero", result.getAsJsonObject("document").get("displayName").getAsString());
            assertFalse(result.has("id"));
            assertEquals("profile", result.get("key").getAsString());
        }
    }

    @Test void preservesVersionConflictAndLastIntentWithoutAutomaticRetry() throws Exception {
        try (var resources = resources()) {
            var business = new DisplayNameBusiness(resources.documents());
            var create = change("Alice Hero", "0", "create");
            var first = business.execute("alice", create);
            assertEquals(first, business.execute("alice", create));
            assertCode(DocumentErrorCode.IDEMPOTENCY_CONFLICT,
                () -> business.execute("alice", change("Changed Hero", "0", "create")));
            assertCode(DocumentErrorCode.VERSION_CONFLICT,
                () -> business.execute("alice", change("Stale Hero", "2", "stale")));
            var update = change("Updated Hero", "1", "update");
            assertEquals("2", business.execute("alice", update).get("version").getAsString());
            assertEquals("2", business.execute("alice", update).get("version").getAsString());
            assertEquals("Updated Hero", business.execute("alice", read()).getAsJsonObject("document").get("displayName").getAsString());
        }
    }

    @Test void realUserEntryCompletes() throws Exception { DisplayNameDemo.main(new String[0]); }

    private ServiceResources resources() throws Exception {
        return new ServiceResources(new ServiceSpec("service.players", false, true, false),
            ServiceSettings.load(null), Set.of("alice", "bob"));
    }

    private JsonObject change(final String name, final String version, final String operationId) {
        var result = new JsonObject();
        result.addProperty("operation", "setDisplayName");
        result.addProperty("displayName", name);
        result.addProperty("expectedVersion", version);
        result.addProperty("operationId", operationId);
        return result;
    }

    private JsonObject read() { return ServiceJson.parse("{\"operation\":\"profile\"}"); }

    private void assertCode(final DocumentErrorCode expected, final Runnable operation) {
        assertEquals(expected.code(), assertThrows(ZeroException.class, operation::run).code());
    }
}
''';
