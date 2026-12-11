package group.zn.zero.boss;

/** 同一时刻的有界资源统计；无身份/许可内容，不保证随后仍相同。 @author zn */
public record BossUsage(int bosses, int subjects, int openAttempts, int receipts, int inflight, boolean closed) { }
