package group.zn.zero.hotupdate.config;

import group.zn.zero.core.error.ZeroException;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Set;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** 严格 CSV 与无发布快照端口的边界验收。 @author zn */
class ConfigStartupPolicyTest {
    /** 隔离输入文件。 */
    @TempDir private Path root;

    /** BOM、换序和 RFC 引号保持值；不可变且有序，空表合法。 */
    @Test void validSnapshots() throws IOException {
        var table = load("\uFEFFname,id\r\n\"中文,\"\"quote\"\"\r\n😀\",-1\r\n,0\r\n",
                ConfigCsvReadPolicy.startupProfile());
        assertEquals(List.of(-1, 0), table.orderedValues().stream().map(Item::id).toList());
        assertEquals("中文,\"quote\"\r\n😀", table.find(-1).orElseThrow().name());
        assertEquals("", table.find(0).orElseThrow().name());
        assertTrue(table.find(99).isEmpty());
        assertThrows(UnsupportedOperationException.class, () -> table.values().clear());
        assertEquals(0, load("id,name\n", ConfigCsvReadPolicy.startupProfile()).rowCount());
    }

    /** 结构、UTF-8、严格整数和重复数字键必须整表失败。 */
    @Test void invalidInputs() throws IOException {
        for (String csv : List.of("id,name,other\n", "id,name\n1,a,b\n", "id,id\n1,2\n",
                "id,\n1,a\n", "id\n", "id,name\n\n", "id,name\n1,\"broken\n",
                "id,name\n01,a\n1,b\n", "id,name\n+1,a\n", "id,name\n2147483648,a\n")) {
            assertThrows(ZeroException.class, () -> load(csv, ConfigCsvReadPolicy.startupProfile()));
        }
        Path source = root.resolve("bad.csv");
        Files.write(source, new byte[]{'i', 'd', ',', 'n', 'a', 'm', 'e', '\n', '1', ',', (byte) 0xc3});
        assertThrows(ZeroException.class, () -> ConfigSnapshotLoader.load(definition(source,
                ConfigCsvReadPolicy.startupProfile())));
    }

    /** 每种预算允许恰好上限，超过一项即拒绝；UTF-8 以字节计算。 */
    @Test void resourceBudgets() throws IOException {
        String csv = "id,name\n1,中\n";
        int size = csv.getBytes(StandardCharsets.UTF_8).length;
        assertEquals(1, load(csv, new ConfigCsvReadPolicy(size, 1, 2, 4, true)).rowCount());
        assertThrows(ZeroException.class, () -> load(csv, new ConfigCsvReadPolicy(size - 1, 1, 2, 4, true)));
        assertThrows(ZeroException.class, () -> load(csv, new ConfigCsvReadPolicy(size, 1, 1, 4, true)));
        assertThrows(ZeroException.class, () -> load("id,n\n1,中中\n",
                new ConfigCsvReadPolicy(100, 1, 2, 5, false)));
        assertThrows(ZeroException.class, () -> load("id,name\n1,a\n2,b\n",
                new ConfigCsvReadPolicy(100, 1, 2, 4, true)));
        assertEquals(1, load("id,name,extra\n1,a,b\n", ConfigCsvReadPolicy.defaults()).rowCount());
    }

    /** 严格标量不会吞掉非法值，long 边界与布尔量精确。 */
    @Test void scalarTypes() {
        assertEquals(Long.MIN_VALUE, ConfigScalarValues.int64("-9223372036854775808"));
        assertEquals(Long.MAX_VALUE, ConfigScalarValues.int64("9223372036854775807"));
        assertEquals(Integer.MIN_VALUE, ConfigScalarValues.int32("-2147483648"));
        assertTrue(ConfigScalarValues.bool("true"));
        assertFalse(ConfigScalarValues.bool("false"));
        for (String raw : List.of("", "+1", " 1", "1 ", "1e2", "1.0", "9223372036854775808")) {
            assertThrows(IllegalArgumentException.class, () -> ConfigScalarValues.int64(raw));
        }
        for (String raw : List.of("TRUE", "False", "0", "1", "")) {
            assertThrows(IllegalArgumentException.class, () -> ConfigScalarValues.bool(raw));
        }
    }

    /** 目录和文件边界拒绝越界及目录冒充文件。 */
    @Test void sourceBoundary() throws IOException {
        Files.writeString(root.resolve("items.csv"), "id,name\n");
        assertEquals(root.resolve("items.csv"), ConfigSourcePaths.resolve(root, "items.csv"));
        for (String name : List.of("../items.csv", "L:/items.csv", "items.CSV", "missing.csv", "a/b.csv")) {
            assertThrows(ZeroException.class, () -> ConfigSourcePaths.resolve(root, name));
        }
        Files.createDirectory(root.resolve("directory.csv"));
        assertThrows(ZeroException.class, () -> ConfigSourcePaths.resolve(root, "directory.csv"));
    }

    /** 固定 profile 的实际 4 MiB、10000 行和 4096 UTF-8 单元格边界。 */
    @Test void startupBudgetBoundaries() throws IOException {
        var policy = ConfigCsvReadPolicy.startupProfile();
        String cell = "中".repeat(1365) + "a";
        assertEquals(1, load("id,name\n1," + cell + "\n", policy).rowCount());
        assertThrows(ZeroException.class, () -> load("id,name\n1," + cell + "b\n", policy));
        StringBuilder rows = new StringBuilder("id,name\n");
        for (int i = 0; i < 10000; i++) rows.append(i).append(",a\n");
        assertEquals(10000, load(rows.toString(), policy).rowCount());
        assertThrows(ZeroException.class, () -> load(rows + "10000,a\n", policy));
        StringBuilder full = new StringBuilder("id,name\n");
        int key = 0;
        int limit = 4 * 1024 * 1024;
        while (full.length() < limit) {
            String prefix = key++ + ",";
            int count = Math.min(4096, limit - full.length() - prefix.length() - 1);
            full.append(prefix).append("a".repeat(count)).append('\n');
        }
        assertEquals(limit, full.length());
        assertTrue(load(full.toString(), policy).rowCount() > 1000);
        assertThrows(ZeroException.class, () -> load(full + "\n", policy));
    }

    /** 32 列可加载，新增第 33 列拒绝，即使定义也声明它。 */
    @Test void startupColumnBoundary() throws IOException {
        for (int count : List.of(32, 33)) {
            var columns = new java.util.LinkedHashSet<String>();
            columns.add("id");
            for (int i = 1; i < count; i++) columns.add("c" + i);
            Path source = root.resolve("columns.csv");
            Files.writeString(source, String.join(",", columns) + "\n1" + ",a".repeat(count - 1) + "\n");
            var definition = new ConfigTableDefinition<>("columns", source, "id", columns, ConfigScalarValues::int32,
                    row -> new Item(ConfigScalarValues.int32(row.require("id")), row.require("c1")),
                    ConfigTableValidator.noOp(), ConfigCsvReadPolicy.startupProfile());
            if (count == 32) assertEquals(1, ConfigSnapshotLoader.load(definition).rowCount());
            else assertThrows(ZeroException.class, () -> ConfigSnapshotLoader.load(definition));
        }
    }

    private ConfigTableSnapshot<Integer, Item> load(final String csv, final ConfigCsvReadPolicy policy)
            throws IOException {
        Path source = root.resolve("items.csv");
        Files.writeString(source, csv);
        return ConfigSnapshotLoader.load(definition(source, policy));
    }

    private ConfigTableDefinition<Integer, Item> definition(final Path path, final ConfigCsvReadPolicy policy) {
        return new ConfigTableDefinition<>("items", path, "id", Set.of("id", "name"), ConfigScalarValues::int32,
                row -> new Item(ConfigScalarValues.int32(row.require("id")), row.require("name")),
                ConfigTableValidator.noOp(), policy);
    }

    /** 不可变测试值。 @param id 主键。 @param name 名称。 */
    private record Item(int id, String name) { }
}
