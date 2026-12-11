/// 可选能力接缝；独立维护配方使用空实现，不增加权限或路由。
const gmCapabilityJava = r'''package group.zn.zero.prototype.gm;

import group.zn.zero.gm.GmCommandExecutor;
import group.zn.zero.gm.GmCommandRegistry;
import group.zn.zero.gm.GmIdempotencyStore;
import group.zn.zero.gm.GmOperationEndpoint;
import group.zn.zero.net.http.HttpRequest;
import group.zn.zero.net.http.HttpResponse;
import java.util.Set;

/** 组合根显式注入的 GM 能力；注册阶段单线程，运行阶段实现必须线程安全。 @author zn */
public interface GmCapability {
    /** 空能力不增加路由、权限或状态。 */
    GmCapability NONE = new GmCapability() { };
    /** 初始化命令和共享提交屏障；不启动监听。 */
    default void register(GmCommandRegistry registry, MaintenanceState state) { }
    /** 返回操作端点；空能力不处理命令。 */
    default GmOperationEndpoint endpoint(String command, GmCommandExecutor executor, GmIdempotencyStore store) { return null; }
    /** 返回额外操作者权限，不可变且允许为空。 */
    default Set<String> operatorPermissions() { return Set.of(); }
    /** 返回额外审核者权限，不可变且允许为空。 */
    default Set<String> reviewerPermissions() { return Set.of(); }
    /** 返回允许出站的安全字段，不可变且允许为空。 */
    default Set<String> resultFields() { return Set.of(); }
    /** 已认证只读查询；未知路由返回 null，不执行写入。 */
    default HttpResponse query(HttpRequest request) { return null; }
    /** 永久封闭准入和提交，不等待磁盘 IO；幂等。 */
    default void closeAdmission() { }
}
''';
