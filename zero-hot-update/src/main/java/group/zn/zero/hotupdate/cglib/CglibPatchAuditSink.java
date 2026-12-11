package group.zn.zero.hotupdate.cglib;

/**
 * CGLIB 修复审计输出 SPI。
 *
 * @author zn
 */
@FunctionalInterface
public interface CglibPatchAuditSink {

    /**
     * 记录一次受管修复操作。
     *
     * @param audit 审计记录；不可为空。
     */
    void record(CglibPatchAudit audit);
}
