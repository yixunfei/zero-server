package group.zn.zero.social.chat;

/** 已提交消息；sequence仅在其频道和epoch内单调，不能跨频道比较。
 * @param sequence 服务端序号。 @param subject 可信发送者。 @param text 不可变文本。
 * @author zn */
public record ChatMessage(long sequence, String subject, String text) { }
