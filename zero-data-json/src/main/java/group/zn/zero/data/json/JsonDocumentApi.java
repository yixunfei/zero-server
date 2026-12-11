package group.zn.zero.data.json;

import com.google.gson.JsonObject;
import group.zn.zero.core.error.ZeroException;
import java.util.Map;
import java.util.Set;

/**
 * 可信服务端 JSON 文档 API；无网络、无隐式授权，外部接入必须另行鉴权。
 * 请求只允许 create/read/update/delete；版本使用十进制字符串，避免 JS 精度损失。
 * @author zn
 */
public final class JsonDocumentApi {
    /** 独立域到仓库的不可变注册表。 */
    private final Map<String, JsonDocumentRepository> repositories;

    /** 固定域注册表；不读写存储，可并发调用，仓库生命周期由调用者负责。 */
    public JsonDocumentApi(final Map<String, JsonDocumentRepository> repositories) {
        this.repositories = Map.copyOf(repositories);
    }

    /**
     * 执行一个 JSON 请求；同步且可并发，只对写命令修改所选域的单文档。
     * @param input 有界严格 JSON 请求
     * @return 含 ok/result 或 ok/errorCode 的 JSON；不输出后端异常或凭据
     * @throws IllegalStateException JVM 不具备必需算法等程序错误，不隐藏为业务错误
     */
    public String execute(final String input) {
        JsonObject output = new JsonObject();
        try {
            JsonObject request = StrictDocumentJson.parse(input);
            String operation = string(request, "operation");
            boolean read = "read".equals(operation);
            boolean delete = "delete".equals(operation);
            Set<String> fields = read ? Set.of("operation", "domain", "id")
                    : delete ? Set.of("operation", "domain", "id", "expectedVersion", "operationId")
                    : Set.of("operation", "domain", "id", "expectedVersion", "operationId", "document");
            if (!request.keySet().equals(fields)) throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
            String domain = string(request, "domain");
            JsonDocumentRepository repository = repositories.get(domain);
            if (repository == null) throw ZeroException.of(DocumentErrorCode.DOMAIN_NOT_FOUND);
            String id = string(request, "id");
            JsonObject result;
            if (read) {
                result = repository.read(id);
            } else {
                String rawVersion = string(request, "expectedVersion");
                if (!rawVersion.matches("0|[1-9][0-9]{0,18}")) throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
                long version = Long.parseLong(rawVersion);
                result = repository.mutate(operation, id, version, string(request, "operationId"),
                        delete ? null : request.get("document").toString());
            }
            output.addProperty("ok", true);
            output.add("result", result);
        } catch (ZeroException failure) {
            output.addProperty("ok", false);
            output.addProperty("errorCode", failure.code());
        } catch (NumberFormatException failure) {
            output.addProperty("ok", false);
            output.addProperty("errorCode", DocumentErrorCode.INVALID_REQUEST.code());
        }
        return output.toString();
    }

    private static String string(final JsonObject value, final String field) {
        if (!value.has(field) || !value.get(field).isJsonPrimitive()
                || !value.get(field).getAsJsonPrimitive().isString()) {
            throw ZeroException.of(DocumentErrorCode.INVALID_REQUEST);
        }
        return value.get(field).getAsString();
    }
}

