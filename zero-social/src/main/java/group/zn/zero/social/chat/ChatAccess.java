package group.zn.zero.social.chat;

/** 可信主体的频道ACL；调用在状态锁外，必须线程安全，不由组件关闭。
 * 可以重入只读方法；应快速返回。抛异常不产生写入，不记录输入内容。 @author zn */
@FunctionalInterface
public interface ChatAccess {
    /** @param subject 入口已验证的主体。 @param channel 预声明频道。 @param action 操作。
     * @return 当前是否允许；实现负责主体是否存在和频道访问范围。 */
    boolean allowed(String subject, String channel, Action action);
    /** 频道权限，查询本人收据仍要求发送权限。 */
    enum Action { /** 发言及本人收据。 */ SEND, /** 历史读取。 */ READ }
}
