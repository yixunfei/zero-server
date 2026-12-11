import 'dart:convert';

import 'package:prototype_application/prototype_application.dart';

String serviceWebHdfsLogArchiveTestJava(ServiceLogCollectionPlan route) {
  final archive = route.archiveOutput!;
  final args = [route.hadoopMaterialKey, archive.nameNode, archive.directory]
      .map(jsonEncode).join(', ');
  return _test.replaceFirst('@SPEC@', 'new ServiceWebHdfsLogArchive.Spec($args, '
      'Set.of(${archive.dataNodes.map(jsonEncode).join(', ')}), ${archive.writeTimeoutMillis})');
}

const _test = r'''package group.zn.zero.prototype;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.LinkedHashMap;
import java.util.Set;
import java.util.UUID;
import org.apache.kafka.clients.consumer.ConsumerRecord;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Exercises authenticated HDFS storage with synthetic records and scoped test materials. @author zn */
class ServiceWebHdfsLogArchiveTest {
    private static final ServiceWebHdfsLogArchive.Spec SPEC = @SPEC@;
    @TempDir Path directory;

    @Test void publishesOnceChecksCollisionAndRestrictsRedirect() throws Exception {
        var settings = ServiceSettings.load(Path.of(System.getProperty("service.test.settingsFile")));
        var access = ServiceWebHdfsLogArchive.access(settings, SPEC, "test");
        String target = System.getProperty("service.test.hadoop.directory", "");
        assertTrue(target.matches("(/[A-Za-z0-9][A-Za-z0-9_-]{0,62}){1,8}")
                && !target.equals(SPEC.directory()), "set a separate precreated HDFS quality directory");
        var fixture = new ServiceWebHdfsLogArchive.Spec(SPEC.materialKey(), SPEC.nameNode(), target,
                SPEC.dataNodes(), SPEC.writeMillis());
        String topic = "quality-" + UUID.randomUUID();
        try (var archive = new ServiceWebHdfsLogArchive(fixture, access)) {
            archive.write(record(topic, "sample"));
            archive.write(record(topic, "sample"));
            assertThrows(IOException.class, () -> archive.write(record(topic, "other!")));
            assertThrows(IOException.class, () -> archive.write(record(topic, "different length")));
            archive.write(record(topic, "sample"));
            var longTopic = "x".repeat(213) + UUID.randomUUID();
            archive.write(record(longTopic, "sample"));
            archive.write(record(longTopic, "sample"));
        }
        var restricted = new ServiceWebHdfsLogArchive.Spec(SPEC.materialKey(), SPEC.nameNode(), target,
                Set.of("reject.invalid:443"), SPEC.writeMillis());
        try (var archive = new ServiceWebHdfsLogArchive(restricted, access)) {
            assertThrows(IOException.class, () -> archive.write(record(topic, "sample")));
            assertThrows(IOException.class, () -> archive.write(record("quality-" + UUID.randomUUID(), "sample")));
        }
    }

    @Test void refusesMalformedDeploymentMaterialsBeforeStartingWorker() throws Exception {
        var values = new LinkedHashMap<>(ServiceSettings.load(null).snapshot());
        for (String file : new String[]{"", "relative.properties", directory.resolve("absent.properties").toString()}) {
            values.put(SPEC.materialKey(), file);
            assertThrows(IllegalArgumentException.class, () -> ServiceWebHdfsLogArchive.access(
                    ServiceSettings.checked(values), SPEC, "test"));
        }
        var config = directory.resolve("archive.properties");
        var token = directory.resolve("token");
        var certificate = directory.resolve("certificate");
        values.put(SPEC.materialKey(), config.toString());
        for (String content : new String[]{"", "unexpected=value\n", "delegationTokenFile=relative\ntrustCertificate=relative\n"}) {
            Files.writeString(config, content);
            assertThrows(IllegalArgumentException.class, () -> ServiceWebHdfsLogArchive.access(
                    ServiceSettings.checked(values), SPEC, "test"));
        }
        Files.writeString(config, "delegationTokenFile=" + token.toString().replace('\\', '/')
                + "\ntrustCertificate=" + certificate.toString().replace('\\', '/') + "\n");
        Files.writeString(token, "short");
        assertThrows(IllegalArgumentException.class, () -> ServiceWebHdfsLogArchive.access(
                ServiceSettings.checked(values), SPEC, "test"));
        Files.writeString(token, "A".repeat(48));
        Files.writeString(certificate, "invalid certificate");
        assertThrows(IllegalArgumentException.class, () -> ServiceWebHdfsLogArchive.access(
                ServiceSettings.checked(values), SPEC, "test"));
    }

    private static ConsumerRecord<byte[], byte[]> record(final String topic, final String message) {
        return new ConsumerRecord<>(topic, 0, 0L, null,
                ("{\"schemaVersion\":\"1\",\"message\":\"" + message + "\"}").getBytes(StandardCharsets.UTF_8));
    }
}
''';
