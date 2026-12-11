package group.zn.zero.codegen;

import static org.junit.jupiter.api.Assertions.assertTrue;

import group.zn.zero.codegen.dsl.DefaultProtocolDslParser;
import group.zn.zero.codegen.model.CodegenLanguage;
import group.zn.zero.codegen.model.CodegenRequest;
import java.net.URL;
import java.net.URLClassLoader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Locale;
import java.util.List;
import java.util.stream.Stream;
import javax.tools.DiagnosticCollector;
import javax.tools.JavaFileObject;
import javax.tools.StandardLocation;
import javax.tools.ToolProvider;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** JSON codec 生成映射测试。 @author zn */
class JsonCodegenRendererTest {

    /** 临时生成目录。 */
    @TempDir
    private Path output;

    /** Java 协议生成物应包含 JSON codec 委托。 */
    @Test
    void javaGenerationShouldWriteJsonCodec() throws Exception {
        var document = new DefaultProtocolDslParser().parse("""
                namespace group.zn.zero.json
                message Ping {
                  field 1 string text
                }
                protocol Ping {
                  id 1001
                  direction client_to_server
                  codec json-gson
                }
                method ping {
                  protocol Ping
                  request Ping
                  bo PingEventBO
                }
                """);
        new DefaultCodeGenerator().generate(new CodegenRequest(document, output, List.of(CodegenLanguage.JAVA), false));
        Path generated = output.resolve("group/zn/zero/json/dto/codec/PingDTOJsonCodec.java");
        String source = Files.readString(generated, StandardCharsets.UTF_8);
        assertTrue(source.contains("new JsonProtocolCodec<>(PingDTO.class)"));
        assertTrue(source.contains("delegate.decode(definition, payload, PingDTO.class)"));
        String dispatcher = Files.readString(output.resolve(
                "group/zn/zero/json/protocol/dispatch/GeneratedProtocolDispatcher.java"), StandardCharsets.UTF_8);
        assertTrue(dispatcher.contains("dispatchJson"));
        assertTrue(dispatcher.contains("PingDTOJsonCodec.INSTANCE.decode"));
        String definitions = Files.readString(output.resolve(
                "group/zn/zero/json/protocol/GeneratedProtocolDefinitions.java"), StandardCharsets.UTF_8);
        assertTrue(definitions.contains("require(final int protocolId)"));
        verifyGeneratedJsonDispatcher(document);
    }

    private void verifyGeneratedJsonDispatcher(final group.zn.zero.codegen.dsl.ProtocolDslDocument document)
            throws Exception {
        Path sources = output.resolve("compiled-sources");
        new DefaultCodeGenerator().generate(new CodegenRequest(document, sources, List.of(CodegenLanguage.JAVA), false));
        Path classes = Files.createDirectories(output.resolve("classes"));
        var compiler = ToolProvider.getSystemJavaCompiler();
        assertTrue(compiler != null, "generated source test requires a JDK");
        List<Path> files;
        try (Stream<Path> paths = Files.walk(sources)) {
            files = paths.filter(path -> path.toString().endsWith(".java")).toList();
        }
        var diagnostics = new DiagnosticCollector<JavaFileObject>();
        try (var manager = compiler.getStandardFileManager(diagnostics, Locale.ROOT, StandardCharsets.UTF_8)) {
            manager.setLocationFromPaths(StandardLocation.CLASS_OUTPUT, List.of(classes));
            assertTrue(compiler.getTask(null, manager, diagnostics,
                    List.of("--release", "21", "-classpath", System.getProperty("java.class.path")),
                    null, manager.getJavaFileObjectsFromPaths(files)).call(), diagnostics.getDiagnostics().toString());
        }
        try (URLClassLoader loader = new URLClassLoader(new URL[] {classes.toUri().toURL()}, getClass().getClassLoader())) {
            Class<?> boType = loader.loadClass(document.namespace() + ".bo.PingEventBO");
            Class<?> dispatcherType = loader.loadClass(document.namespace() + ".protocol.dispatch.GeneratedProtocolDispatcher");
            var calls = new java.util.concurrent.atomic.AtomicReference<String>();
            Object bo = java.lang.reflect.Proxy.newProxyInstance(loader, new Class<?>[] {boType},
                    (proxy, method, args) -> {
                        calls.set((String) args[0].getClass().getField("text").get(args[0]));
                        return null;
                    });
            Object dispatcher = dispatcherType.getConstructor().newInstance();
            dispatcherType.getMethod("registerPingEventBO", boType).invoke(dispatcher, bo);
            assertTrue((boolean) dispatcherType.getMethod("dispatchJson", int.class, byte[].class)
                    .invoke(dispatcher, 1001, "{\"text\":\"hello\"}".getBytes(StandardCharsets.UTF_8)));
            assertTrue("hello".equals(calls.get()));
            assertTrue(!(boolean) dispatcherType.getMethod("dispatchJson", int.class, byte[].class)
                    .invoke(dispatcher, 9999, "{}".getBytes(StandardCharsets.UTF_8)));
        }
    }
}
