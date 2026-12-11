package group.zn.zero.hotupdate.cglib;

import java.util.Optional;

/**
 * 原始 class 备份 SPI。
 *
 * @author zn
 */
public interface CglibPatchBackupStore {

    /**
     * 保存一次修复前 class。
     *
     * @param operationId 操作号；不可为空。
     * @param targetClass 目标类；不可为空。
     * @param originalClass 原始字节码；不可为空。
     */
    void save(String operationId, String targetClass, byte[] originalClass);

    /**
     * 查找原始字节码。
     *
     * @param operationId 操作号；不可为空。
     * @param targetClass 目标类；不可为空。
     * @return 字节码副本；不存在时为空。
     */
    Optional<byte[]> find(String operationId, String targetClass);

    /**
     * 删除已完成的备份。
     *
     * @param operationId 操作号；不可为空。
     * @param targetClass 目标类；不可为空。
     */
    void remove(String operationId, String targetClass);
}
