package group.zn.zero.social.friends;

/** 身份存在性和关系操作权限；线程安全，锁外调用，服务不关闭借用实现。
 * 禁止仅凭调用方传入的subject声称身份；认证由入口完成。 @author zn */
@FunctionalInterface
public interface FriendshipAccess {
    /** @param subject 可信操作者。 @param target 操作目标；本人查询时等于subject。
     * @param action 语义操作。 @return 是否允许；抛异常不写状态。 */
    boolean allowed(String subject, String target, Action action);
    /** 状态转换及本人读取；accept仍由服务强制检查被邀请方。 */
    enum Action {
        /** 发起申请。 */ REQUEST, /** 接受对方申请。 */ ACCEPT,
        /** 取消本人申请或删除好友。 */ REMOVE, /** 本人关系查询。 */ READ,
        /** 本人提交收据查询。 */ RECEIPT
    }
}
