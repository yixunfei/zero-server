import 'dart:convert';
import 'package:prototype_application/prototype_application.dart';

/// 独立的 Java 21 源文件入口。检查配置引用，不输出文件值，也不替代实际质量测试。
String serviceTestPreflight(ServiceLaunchGuide guide) => '''
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Properties;

class CheckTestSettings {
    public static void main(String[] args) throws Exception {
        var settings = new Properties();
        if (args.length > 1) throw new IllegalArgumentException("expected one settings file");
        if (args.length == 1) {
            var file = Path.of(args[0]);
            if (Files.size(file) > 65536) throw new IllegalArgumentException("configuration too large");
            var content = Files.readString(file);
            settings.load(new java.io.StringReader(content.startsWith("\\uFEFF") ? content.substring(1) : content));
        }
        var required = new java.util.LinkedHashMap<String, String>();
${guide.testKeys.map((key) => '        required.put(${jsonEncode(key)}, ${jsonEncode(guide.materials[key])});').join('\n')}
        boolean missing = false;
        for (var item : required.entrySet()) {
            if (settings.getProperty(item.getKey(), "").isBlank()) {
                System.err.println("MISSING " + item.getKey() + " (" + item.getValue() + ")");
                missing = true;
            }
        }
        if (missing) throw new IllegalArgumentException("service.test.settingsFile incomplete");
        System.out.println("TEST_KEYS_PRESENT");
    }
}
''';
