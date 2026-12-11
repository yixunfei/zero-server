package group.zn.zero.wizard;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.file.Path;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTrue;

/** Exercises the public REST wire contract over a real loopback HTTP listener. */
class WizardServiceContractTest {
    private WizardService service;
    private HttpClient client;
    private String baseUrl;

    @BeforeEach
    void startService() throws Exception {
        service = new WizardService(Path.of(".").toAbsolutePath().normalize());
        service.start(0);
        client = HttpClient.newHttpClient();
        baseUrl = "http://127.0.0.1:" + service.boundPort() + "/api/v1";
    }

    @AfterEach
    void closeService() {
        service.close();
    }

    @Test
    void planReturnsStablePlanFieldsForAValidRequest() throws Exception {
        HttpResponse<String> response = post("/plan", requestJson());

        assertEquals(200, response.statusCode());
        JsonObject body = JsonParser.parseString(response.body()).getAsJsonObject();
        assertEquals("PROTOTYPE", body.get("status").getAsString());
        assertTrue(body.get("generationAllowed").getAsBoolean());
        assertTrue(body.has("modules"));
        assertTrue(body.has("dependencies"));
        assertTrue(body.has("gaps"));
        assertTrue(body.has("warnings"));
        assertTrue(body.has("moduleDetails"));
        assertTrue(body.getAsJsonArray("moduleDetails").size() > 0);
    }

    @Test
    void malformedAndInvalidRequestsReturnMachineReadableErrors() throws Exception {
        HttpResponse<String> malformed = post("/plan", "{");
        assertError(malformed, 400, "INVALID_JSON");

        HttpResponse<String> invalid = post("/plan", "{\"projectName\":\"demo\"}");
        assertError(invalid, 422, "INVALID_REQUEST");
    }

    @Test
    void methodMismatchAndUnknownEndpointReturnJsonErrors() throws Exception {
        HttpResponse<String> method = get("/plan");
        assertEquals(405, method.statusCode());
        assertEquals("POST", method.headers().firstValue("Allow").orElse(""));
        assertCode(method, "METHOD_NOT_ALLOWED");

        assertError(get("/missing"), 404, "NOT_FOUND");
    }

    @Test
    void requestBodyAndTaskPathsAreBounded() throws Exception {
        HttpResponse<String> oversized = post("/plan", " ".repeat(1_000_001));
        assertError(oversized, 413, "REQUEST_TOO_LARGE");

        assertError(get("/tasks"), 400, "TASK_ID_REQUIRED");
        assertError(get("/tasks/not-a-task"), 404, "TASK_NOT_FOUND");
        assertError(get("/tasks/not-a-task/extra"), 400, "TASK_ID_REQUIRED");
    }

    @Test
    void adapterContractsArePlannableButMissingGenerationInputsRemainBlocked() throws Exception {
        for (String selection : new String[]{"activity", "config", "config-watch", "config-cluster", "code"}) {
            JsonObject request = JsonParser.parseString(requestJson()).getAsJsonObject();
            request.addProperty("hotUpdate", selection);
            HttpResponse<String> response = post("/plan", request.toString());
            assertEquals(200, response.statusCode());
            JsonObject plan = JsonParser.parseString(response.body()).getAsJsonObject();
            assertTrue(plan.get("generationAllowed").getAsBoolean(), selection);
            assertEquals(0, plan.getAsJsonArray("missingCapabilities").size(), selection);
        }
        for (String[] selection : new String[][]{{"applicationProtocol", "protobuf"}, {"transport", "kcp"},
                {"architecture", "center-logic"}, {"architecture", "cluster"}}) {
            JsonObject request = JsonParser.parseString(requestJson()).getAsJsonObject();
            request.addProperty(selection[0], selection[1]);
            HttpResponse<String> response = post("/plan", request.toString());
            assertEquals(200, response.statusCode(), selection[1]);
            JsonObject plan = JsonParser.parseString(response.body()).getAsJsonObject();
            assertTrue(plan.get("generationAllowed").getAsBoolean(), selection[1]);
            assertEquals(0, plan.getAsJsonArray("missingCapabilities").size(), selection[1]);
        }
    }

    @Test
    void schemaExposesStructuredConfigurationOverRest() throws Exception {
        var response = get("/schema");
        assertEquals(200, response.statusCode());
        var questions = JsonParser.parseString(response.body()).getAsJsonArray();
        assertTrue(questions.asList().stream().map(item -> item.getAsJsonObject())
                .filter(item -> item.get("id").getAsString().equals("storage"))
                .flatMap(item -> item.getAsJsonArray("options").asList().stream())
                .anyMatch(item -> item.getAsJsonObject().getAsJsonObject("detail")
                        .getAsJsonArray("configurationSpecs").size() > 0));
        java.nio.file.Files.writeString(Path.of("target/schema-preview.json"), response.body());
    }

    private HttpResponse<String> post(final String path, final String body) throws Exception {
        HttpRequest request = HttpRequest.newBuilder(URI.create(baseUrl + path))
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(body)).build();
        return client.send(request, HttpResponse.BodyHandlers.ofString());
    }

    private HttpResponse<String> get(final String path) throws Exception {
        return client.send(HttpRequest.newBuilder(URI.create(baseUrl + path)).GET().build(),
                HttpResponse.BodyHandlers.ofString());
    }

    private static void assertError(final HttpResponse<String> response, final int status, final String code) {
        assertEquals(status, response.statusCode());
        assertCode(response, code);
    }

    private static void assertCode(final HttpResponse<String> response, final String code) {
        JsonObject body = JsonParser.parseString(response.body()).getAsJsonObject();
        assertEquals(code, body.get("code").getAsString());
        assertTrue(body.has("message"));
        assertTrue(body.has("details"));
    }

    private static String requestJson() {
        return """
                {"projectName":"demo","packageName":"group.example.demo","template":"local",
                "transport":"none","applicationProtocol":"binary-dsl","loginFlow":"local-demo",
                "dataStore":"none","cache":"none","architecture":"single",
                "communicationGovernance":"none","configuration":"file","observability":"basic",
                "gm":"none","hotUpdate":"none","components":[],"sourceId":"local",
                "outputDir":"target/demo","runVerification":false}
                """;
    }
}
