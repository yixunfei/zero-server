package group.zn.zero.hotupdate.config;

import group.zn.zero.core.error.ZeroException;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.Objects;

/** 本地启动配置的单层文件路径边界，不抵御拥有本机写权限者的并发替换。 @author zn */
public final class ConfigSourcePaths {
    private ConfigSourcePaths() { }

    /**
     * 定位静止根目录下的普通 CSV 文件；拒绝越界、链接和重解析跳转。
     * 方法线程安全但执行阻塞文件 IO，不修改文件，应由受管 IO 调用。
     * @param root 启动操作者选择的目录。
     * @param fileName 受限 ASCII 单层文件名。
     * @return 已验证的绝对规范路径；不应写入业务日志。
     * @throws ZeroException 文件不存在、不是普通文件或路径边界不满足。
     */
    public static Path resolve(final Path root, final String fileName) {
        Objects.requireNonNull(root, "root");
        if (fileName == null || !fileName.matches("[a-z][A-Za-z0-9]{0,47}\\.csv")) {
            throw ZeroException.of(ConfigReloadErrorCode.INVALID_DEFINITION);
        }
        Path directory = root.toAbsolutePath().normalize();
        Path source = directory.resolve(fileName);
        try {
            if (!Files.isDirectory(directory, LinkOption.NOFOLLOW_LINKS)
                    || !directory.toRealPath().equals(directory)
                    || !Files.isRegularFile(source, LinkOption.NOFOLLOW_LINKS)
                    || !source.toRealPath().equals(source)) {
                throw ZeroException.of(ConfigReloadErrorCode.FILE_READ_FAILED);
            }
            return source;
        } catch (IOException ex) {
            // 不携带可能含宿主路径的底层异常进入生成入口。
            throw ZeroException.of(ConfigReloadErrorCode.FILE_READ_FAILED);
        }
    }
}
