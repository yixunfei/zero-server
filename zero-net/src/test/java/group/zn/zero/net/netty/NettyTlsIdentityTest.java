package group.zn.zero.net.netty;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;

import io.netty.buffer.UnpooledByteBufAllocator;
import io.netty.handler.ssl.util.SelfSignedCertificate;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.security.cert.Certificate;
import java.security.cert.CertificateExpiredException;
import java.security.cert.CertificateNotYetValidException;
import java.time.Instant;
import java.util.Arrays;
import java.util.Base64;
import java.util.Date;
import java.util.List;
import javax.crypto.spec.SecretKeySpec;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

/** 严格材料预检，不创建网络或线程；所有材料仅存本次临时目录并由 JUnit 清理。 @author zn */
class NettyTlsIdentityTest {
    @TempDir private Path root;

    @Test void validIdentityPreservesPasswordSpacesAndAcceptsOnlyAnOptionalFinalNewline() throws Exception {
        var certificate = new SelfSignedCertificate("localhost");
        try {
            String password = " " + randomPassword() + " ";
            Path store = store(certificate, password, 1);
            for (String suffix : List.of("", "\n", "\r\n")) {
                Path file = password(password + suffix);
                var identity = NettyTlsIdentity.loadPkcs12(store, file);
                assertFalse(identity.context().isClient());
                assertEquals(certificate.cert().getNotAfter().toInstant(), identity.expiresAt());
                var engine = identity.context().newEngine(UnpooledByteBufAllocator.DEFAULT);
                assertEquals(List.of("TLSv1.3", "TLSv1.2"), Arrays.asList(engine.getEnabledProtocols()));
                engine.closeOutbound();
            }
        } finally { delete(certificate); }
    }

    @Test void malformedPasswordIsRejectedBeforeOpeningTheKeyStore() throws Exception {
        Path missing = root.resolve("missing.p12");
        for (String value : List.of("short", " ".repeat(20), "line-one-1234\nline-two", "control-1234\0suffix",
                "prefix-123456\n\n", "x".repeat(1025), "prefix-123456\r", "prefix-123456\u2028suffix")) {
            var failure = assertThrows(IOException.class, () -> NettyTlsIdentity.loadPkcs12(missing, password(value)));
            assertTrue(failure.getMessage().startsWith("TLS "), "format failure precedes opening the missing store");
            assertFalse(failure.getMessage().contains(value));
        }
        Path malformed = root.resolve("malformed");
        Files.write(malformed, new byte[]{(byte) 0xc3, 0x28});
        assertThrows(java.nio.charset.CharacterCodingException.class, () -> NettyTlsIdentity.loadPkcs12(missing, malformed));
    }

    @Test void wrongPasswordMissingAndOversizedStoreDoNotReturnAContext() throws Exception {
        var certificate = new SelfSignedCertificate("localhost");
        try {
            String password = randomPassword();
            Path store = store(certificate, password, 1);
            assertThrows(IOException.class, () -> NettyTlsIdentity.loadPkcs12(store, password(randomPassword())));
            Path valid = password(password);
            assertThrows(IOException.class, () -> NettyTlsIdentity.loadPkcs12(root.resolve("missing"), valid));
            Files.write(store, new byte[1024 * 1024 + 1]);
            assertEquals("TLS material file exceeds budget",
                    assertThrows(IOException.class, () -> NettyTlsIdentity.loadPkcs12(store, valid)).getMessage());
        } finally { delete(certificate); }
    }

    @Test void exactlyOnePrivateIdentityIsRequired() throws Exception {
        var certificate = new SelfSignedCertificate("localhost");
        try {
            String password = randomPassword();
            Path valid = password(password);
            for (int count : List.of(0, 2)) {
                Path store = store(certificate, password, count);
                assertThrows(IOException.class, () -> NettyTlsIdentity.loadPkcs12(store, valid));
            }
            var keyStore = KeyStore.getInstance("PKCS12"); keyStore.load(null, null);
            byte[] key = new byte[16]; new SecureRandom().nextBytes(key);
            keyStore.setEntry("secret", new KeyStore.SecretKeyEntry(new SecretKeySpec(key, "AES")),
                    new KeyStore.PasswordProtection(password.toCharArray()));
            Arrays.fill(key, (byte) 0);
            Path store = write(keyStore, password);
            assertThrows(IOException.class, () -> NettyTlsIdentity.loadPkcs12(store, valid));
        } finally { delete(certificate); }
    }

    @Test void expiredAndNotYetValidCertificatesFailDuringPreflight() throws Exception {
        Instant now = Instant.now();
        var expired = new SelfSignedCertificate("localhost", Date.from(now.minusSeconds(7200)), Date.from(now.minusSeconds(3600)));
        try {
            String password = randomPassword();
            Path store = store(expired, password, 1);
            Path valid = password(password);
            assertThrows(CertificateExpiredException.class, () -> NettyTlsIdentity.loadPkcs12(store, valid));
        } finally { delete(expired); }
        var future = new SelfSignedCertificate("localhost", Date.from(now.plusSeconds(3600)), Date.from(now.plusSeconds(7200)));
        try {
            String password = randomPassword();
            Path store = store(future, password, 1);
            Path valid = password(password);
            assertThrows(CertificateNotYetValidException.class, () -> NettyTlsIdentity.loadPkcs12(store, valid));
        } finally { delete(future); }
    }

    private Path store(final SelfSignedCertificate certificate, final String password, final int count) throws Exception {
        var store = KeyStore.getInstance("PKCS12"); store.load(null, null);
        for (int i = 0; i < count; i++) {
            store.setKeyEntry("identity" + i, certificate.key(), password.toCharArray(), new Certificate[]{certificate.cert()});
        }
        if (count == 0) store.setCertificateEntry("certificate-only", certificate.cert());
        return write(store, password);
    }

    private Path write(final KeyStore store, final String password) throws Exception {
        Path file = root.resolve("identity.p12");
        try (var output = Files.newOutputStream(file)) { store.store(output, password.toCharArray()); }
        return file;
    }

    private Path password(final String value) throws IOException {
        Path file = root.resolve("password"); Files.writeString(file, value, StandardCharsets.UTF_8); return file;
    }

    private static String randomPassword() {
        byte[] bytes = new byte[24]; new SecureRandom().nextBytes(bytes);
        try { return Base64.getEncoder().encodeToString(bytes); } finally { Arrays.fill(bytes, (byte) 0); }
    }

    private static void delete(final SelfSignedCertificate certificate) {
        certificate.delete();
        assertFalse(Files.exists(certificate.certificate().toPath()));
        assertFalse(Files.exists(certificate.privateKey().toPath()));
    }
}
