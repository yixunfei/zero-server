package group.zn.zero.hotupdate;

import group.zn.zero.hotupdate.activity.ActivityPluginManifest;
import group.zn.zero.hotupdate.activity.ClassLoaderActivityPluginLoader;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.jar.JarEntry;
import java.util.jar.JarOutputStream;
import javax.tools.ToolProvider;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotSame;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** 真实独立 JAR 的加载、替换和启动失败补偿；不连接发布系统。 @author zn */
class ActivityPluginLifecycleTest {
    /** 隔离构建目录。 */
    @TempDir private Path temporary;

    /** 插件在两个阶段抛出同一个异常时仍须释放类加载器。 */
    @Test
    void repeatedFailureStillClosesLoader() {
        var released = new java.util.concurrent.atomic.AtomicBoolean();
        var failure = new IllegalStateException("plugin stopped");
        var plugin = new group.zn.zero.hotupdate.activity.ActivityPlugin() {
            @Override public void start() { }
            @Override public void stop() { throw failure; }
            @Override public void close() { throw failure; }
        };
        var handle = new group.zn.zero.hotupdate.activity.ActivityPluginHandle(
                manifest("v1"), plugin, () -> released.set(true));
        org.junit.jupiter.api.Assertions.assertSame(failure, assertThrows(IllegalStateException.class, handle::close));
        org.junit.jupiter.api.Assertions.assertTrue(released.get());
    }

    @Test
    void loadsReplacesAndClosesIsolatedArtifacts() throws Exception {
        try (var loader = new ClassLoaderActivityPluginLoader(manifest -> true)) {
            var first = loader.load(manifest("v1"), List.of(artifact("first", false)));
            var second = loader.replace(first, manifest("v2"), List.of(artifact("second", false)));
            assertNotSame(first.plugin().getClass().getClassLoader(), second.plugin().getClass().getClassLoader());
            assertEquals(1, first.plugin().getClass().getField("closed").getInt(first.plugin()));
            second.close();
            second.close();
            assertEquals(1, second.plugin().getClass().getField("closed").getInt(second.plugin()));
            assertThrows(IllegalArgumentException.class,
                    () -> loader.replace(second, manifest("v3"), List.of(temporary.resolve("second/second.jar"))));
        }
    }

    @Test
    void startupFailureClosesPluginAndPreservesCleanupFailure() throws Exception {
        var loader = new ClassLoaderActivityPluginLoader(manifest -> true);
        var failure = assertThrows(IllegalStateException.class,
                () -> loader.load(manifest("broken"), List.of(artifact("broken", true))));
        assertEquals("start failed", failure.getCause().getMessage());
        assertEquals("close failed", failure.getCause().getSuppressed()[0].getMessage());
        loader.close();
        assertThrows(IllegalStateException.class, () -> loader.load(manifest("v1"), List.of()));
    }

    @Test
    void untrustedManifestIsRejectedBeforeReadingArtifacts() throws Exception {
        try (var loader = new ClassLoaderActivityPluginLoader(manifest -> false)) {
            assertThrows(SecurityException.class, () -> loader.load(manifest("v1"), List.of()));
        }
    }

    private ActivityPluginManifest manifest(final String version) {
        return new ActivityPluginManifest("event", version, "fixture.Plugin", "test", "local-fixture", Map.of());
    }

    private Path artifact(final String name, final boolean broken) throws Exception {
        Path directory = Files.createDirectories(temporary.resolve(name));
        Path source = directory.resolve("Plugin.java");
        Files.writeString(source, """
                package fixture;
                public final class Plugin implements group.zn.zero.hotupdate.activity.ActivityPlugin {
                    public int closed;
                    public void start() { %s }
                    public void stop() { }
                    public void close() { closed++; %s }
                }
                """.formatted(broken ? "throw new IllegalStateException(\"start failed\");" : "",
                        broken ? "throw new IllegalStateException(\"close failed\");" : ""));
        String classpath = Path.of(group.zn.zero.hotupdate.activity.ActivityPlugin.class
                .getProtectionDomain().getCodeSource().getLocation().toURI()).toString();
        assertEquals(0, ToolProvider.getSystemJavaCompiler().run(null, null, null,
                "-classpath", classpath, "-d", directory.toString(), source.toString()));
        Path jar = directory.resolve(name + ".jar");
        try (var output = new JarOutputStream(Files.newOutputStream(jar))) {
            output.putNextEntry(new JarEntry("fixture/Plugin.class"));
            Files.copy(directory.resolve("fixture/Plugin.class"), output);
            output.closeEntry();
        }
        return jar;
    }
}
