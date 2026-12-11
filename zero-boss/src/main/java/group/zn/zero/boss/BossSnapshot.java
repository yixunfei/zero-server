package group.zn.zero.boss;

/** 不可变权威状态，进程epoch不表示持久恢复；version是该Boss的CAS基线。 @author zn */
public record BossSnapshot(String epoch, String bossId, String ruleVersion, long hp, long maximumHp, long version) { }
