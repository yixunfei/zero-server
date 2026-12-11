/// 加密直连的材料预检。只读取选中进程涉及的身份与逐目标信任材料。
const serviceDirectTlsJava = r'''package group.zn.zero.prototype;

import group.zn.zero.net.netty.NettyTlsIdentity;
import io.netty.handler.ssl.SslContext;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.LinkedHashMap;
import java.util.Map;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.TrustManagerFactory;

/** 本进程的接收端身份与每个目标独立的信任配置。 @author zn */
record ServiceDirectTls(KeyManagerFactory identity, Map<String, TrustManagerFactory> clients, int handshakeMillis) {
    private static final int CERTIFICATE_BYTES = 256 * 1024;
    private static final int MAX_CERTIFICATES = 16;
    private static final java.util.regex.Pattern PEM = java.util.regex.Pattern.compile(
            "-----BEGIN CERTIFICATE-----\\R[A-Za-z0-9+/=\\r\\n]+\\R-----END CERTIFICATE-----");

    static ServiceDirectTls load(final String role, final String transport,
            final Map<String, ServiceDirectRuntime.Binding> outbound,
            final Map<String, ServiceDirectRuntime.Binding> inbound, final ServiceSettings settings) throws IOException {
        if (!transport.equals("https") && !transport.equals("grpcTls")) return null;
        String prefix = role + "." + transport + ".";
        var clients = new LinkedHashMap<String, TrustManagerFactory>();
        for (var binding : outbound.values()) {
            String target = binding.route().target();
            if (!clients.containsKey(target)) {
                clients.put(target, loadTrust(settings, prefix + "trust." + target + ".certificateFile"));
            }
        }
        KeyManagerFactory identity = null;
        if (!inbound.isEmpty()) {
            String store = prefix + "tls.keyStoreFile", password = prefix + "tls.passwordFile";
            try {
                identity = NettyTlsIdentity.loadKeyManagers(file(settings, store), file(settings, password)).factory();
            } catch (IOException | GeneralSecurityException | IllegalArgumentException failure) {
                throw new IOException("direct TLS requires a valid PKCS12 identity for " + store + " and " + password);
            }
        }
        return new ServiceDirectTls(identity, Map.copyOf(clients),
                settings.number(role + ".runtime.network.initializationTimeoutMillis"));
    }

    SslContext httpServer() {
        try { return NettyTlsIdentity.serverContext(identity); }
        catch (javax.net.ssl.SSLException failure) { throw new IllegalStateException("HTTPS direct context could not start"); }
    }

    SSLContext httpClient(final String target) {
        return httpClient(clients.get(target));
    }

    static SSLContext httpClient(final TrustManagerFactory trust) {
        try {
            var context = SSLContext.getInstance("TLS");
            context.init(null, trust.getTrustManagers(), null);
            return context;
        } catch (GeneralSecurityException failure) {
            throw new IllegalStateException("HTTPS direct trust could not start");
        }
    }

    static SSLParameters httpParameters() {
        var parameters = new SSLParameters();
        parameters.setProtocols(new String[] {"TLSv1.3", "TLSv1.2"});
        parameters.setEndpointIdentificationAlgorithm("HTTPS");
        return parameters;
    }

    private static Path file(final ServiceSettings settings, final String key) throws IOException {
        var path = Path.of(settings.text(key));
        if (!path.isAbsolute() || !Files.isRegularFile(path)) throw new IOException();
        return path;
    }

    static TrustManagerFactory loadTrust(final ServiceSettings settings, final String key) throws IOException {
        try (var input = Files.newInputStream(file(settings, key))) {
            var encoded = new String(ServiceSettings.readExternalInput(input, CERTIFICATE_BYTES, "invalid certificate size"),
                    StandardCharsets.US_ASCII).strip();
            var factory = CertificateFactory.getInstance("X.509");
            var store = KeyStore.getInstance("PKCS12");
            store.load(null, null);
            var certificates = PEM.matcher(encoded);
            int end = 0, count = 0;
            while (certificates.find()) {
                if (++count > MAX_CERTIFICATES || !encoded.substring(end, certificates.start()).isBlank()) throw new IOException();
                var certificate = (X509Certificate) factory.generateCertificate(
                        new ByteArrayInputStream(certificates.group().getBytes(StandardCharsets.US_ASCII)));
                certificate.checkValidity();
                store.setCertificateEntry(Integer.toString(count), certificate);
                end = certificates.end();
            }
            if (count == 0 || !encoded.substring(end).isBlank()) throw new IOException();
            var trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
            trust.init(store);
            return trust;
        } catch (IOException | GeneralSecurityException | IllegalArgumentException failure) {
            throw new IOException("direct TLS requires a valid PEM trust certificate for " + key);
        }
    }
}
''';
