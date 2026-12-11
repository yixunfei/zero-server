package group.zn.zero.boss;

import group.zn.zero.core.error.ZeroException;

/** 公共输入先限长再解析/复制；不保存可变外部集合。 @author zn */
final class BossInputs {
    private BossInputs() { }
    static String id(final String value) {
        if (value == null || value.length() > 128 || !value.matches("[A-Za-z0-9][A-Za-z0-9_.-]{0,127}")) {
            throw ZeroException.of(BossErrorCode.INVALID_REQUEST);
        }
        return value;
    }
    static int range(final int value, final int minimum, final int maximum) {
        if (value < minimum || value > maximum) throw new IllegalArgumentException("invalid Boss budget");
        return value;
    }
}
