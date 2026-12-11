package group.zn.zero.game.persistence;

/** 可信本地管理请求；requestId 与预期 generation 防止重试管理命令重复重放。 @author zn */
public record OutboxReplayRequest(String sourceId, String eventId, String eventHash, int expectedGeneration,
        String requestId, String operator, String reason, boolean forcePublished) {
    /** 默认仅重放 DEAD；PUBLISHED 必须使用显式 forcePublished 完整构造。 */
    public OutboxReplayRequest(String sourceId, String eventId, String eventHash, int expectedGeneration,
            String requestId, String operator, String reason) {
        this(sourceId, eventId, eventHash, expectedGeneration, requestId, operator, reason, false);
    }
    /** 校验固定身份与有界审计内容；构造无副作用、线程安全。 */
    public OutboxReplayRequest {
        for (String value : java.util.List.of(sourceId, eventId, eventHash, requestId, operator, reason)) {
            if (value.isBlank() || value.length() > 512) throw new IllegalArgumentException("invalid replay audit field");
        }
        if (expectedGeneration < 0 || expectedGeneration >= 100) throw new IllegalArgumentException("replay audit generation budget exhausted");
    }
}
