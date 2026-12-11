package __PACKAGE__;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.Properties;

/** 版本化进程拓扑；只声明角色，不从配置创建凭证或连接外部服务。 @author zn */
public record DeploymentTopology(Map<String, Role> roles, Duration requestTimeout) {
    /** 冻结角色快照；拒绝没有唯一中心、没有逻辑节点或超出预算的拓扑。 */
    public DeploymentTopology {
        roles = Map.copyOf(roles);
        if (roles.size() < 2 || roles.size() > 128
                || roles.values().stream().filter(role -> role == Role.CENTER).count() != 1
                || roles.keySet().stream().anyMatch(id -> !id.matches("[a-z][a-z0-9-]{0,63}"))
                || requestTimeout == null || requestTimeout.isNegative() || requestTimeout.isZero()
                || requestTimeout.compareTo(Duration.ofSeconds(30)) > 0) {
            throw new IllegalArgumentException("invalid deployment topology or request budget");
        }
    }

    /** 角色必须显式属于拓扑；线程安全，无 IO。 */
    public Role requireRole(final String id) {
        Role role = roles.get(id);
        if (role == null) throw new IllegalArgumentException("unknown deployment role: " + id);
        return role;
    }

    /** 读取有界 UTF-8 properties；不修改文件，格式错误直接拒绝。 */
    public static DeploymentTopology load(final Path path) throws IOException {
        if (Files.size(path) > 65_536) throw new IllegalArgumentException("topology exceeds 64 KiB");
        var properties = new Properties();
        try (var reader = Files.newBufferedReader(path)) { properties.load(reader); }
        if (!"1".equals(properties.getProperty("schema"))) throw new IllegalArgumentException("unknown topology schema");
        var roles = new LinkedHashMap<String, Role>();
        for (String id : properties.getProperty("roles", "").split(",")) {
            String name = id.trim();
            Role role = Role.valueOf(properties.getProperty("role." + name + ".type", ""));
            if (roles.putIfAbsent(name, role) != null) throw new IllegalArgumentException("duplicate role: " + name);
        }
        return new DeploymentTopology(roles, Duration.ofMillis(Long.parseLong(properties.getProperty("requestTimeoutMillis", "3000"))));
    }

    /** 中心负责注册与路由，逻辑角色负责业务；可增加显式 adapter 以扩展部署。 */
    public enum Role { CENTER, LOGIC }
}
