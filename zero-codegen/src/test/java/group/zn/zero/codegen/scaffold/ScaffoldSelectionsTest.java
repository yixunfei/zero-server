package group.zn.zero.codegen.scaffold;

import org.junit.jupiter.api.Test;

import java.util.Map;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertThrows;

/** Verifies stable parsing and defaulting of the wizard-to-codegen selection contract. */
class ScaffoldSelectionsTest {

    @Test
    void parsesWireIdsIntoTypedSelections() {
        ScaffoldSelections selections = ScaffoldSelections.fromIds(Map.of(
                "transport", "tcp", "protocol", "binary-dsl", "login", "token",
                "governance", "cluster", "gm", "rest", "hotUpdate", "config-watch",
                "configuration", "env", "observability", "trace", "architecture", "kubernetes"));

        assertEquals(ScaffoldSelections.Transport.TCP, selections.transport());
        assertEquals(ScaffoldSelections.CommunicationGovernance.CLUSTER, selections.governance());
        assertEquals("kubernetes", selections.ids().get("architecture"));
    }

    @Test
    void rejectsUnknownWireIdsInsteadOfSilentlyFallingBack() {
        assertThrows(IllegalArgumentException.class,
                () -> ScaffoldSelections.fromIds(Map.of("transport", "sctp")));
    }
}
