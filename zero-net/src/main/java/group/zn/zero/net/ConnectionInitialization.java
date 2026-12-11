package group.zn.zero.net;

/**
 * 由可信认证层确认连接初始化完成的能力；不转移连接资源所有权。
 * 实现本身不验证身份，调用方必须先完成认证及连接主体一致性校验。
 *
 * @author zn
 */
public interface ConnectionInitialization {
    /**
     * 原子确认初始化；必须在业务派发之前调用并检查结果。
     * @return 在绝对期限内确认且连接尚未关闭时为 true；重复确认幂等。
     *         已过期、已关闭或没有受管初始化记录时为 false，不会恢复连接或续期。
     *         线程安全；true 只描述本次检查时刻，不保证之后连接仍保持打开。
     */
    boolean completeInitialization();
}
