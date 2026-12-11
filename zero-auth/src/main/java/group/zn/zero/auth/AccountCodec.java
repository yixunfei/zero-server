package group.zn.zero.auth;

import group.zn.zero.protocol.buffer.ZeroReader;
import group.zn.zero.protocol.buffer.ZeroWriter;
import group.zn.zero.protocol.codec.ZeroPayloadCodec;

/** 账号存储 codec v1；字段顺序为账号名、版本、玩家 ID、密码哈希。 @author zn */
public final class AccountCodec implements ZeroPayloadCodec<Account> {
    /** 返回稳定名称；无状态、线程安全。 */ 
    @Override public String name() { return "auth-account-v1"; }
    /** 返回实体类型；无状态、线程安全。 */
    @Override public Class<Account> messageType() { return Account.class; }
    /** 写入账号；调用方独占 writer，本类无状态。 @param writer 写入器。 @param value 账号。 */
    @Override public void write(final ZeroWriter writer, final Account value) {
        writer.writeString(value.id());
        writer.writeLong(value.version());
        writer.writeString(value.playerId());
        writer.writeString(value.passwordHash());
    }
    /** 读取账号；调用方独占 reader，无其他状态变更。 @param reader 读取器。 @return 不可变账号。 */
    @Override public Account read(final ZeroReader reader) {
        return new Account(reader.readString(), reader.readLong(), reader.readString(), reader.readString());
    }
}

