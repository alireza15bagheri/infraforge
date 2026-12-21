package forgeapi

import (
	"strings"
	"testing"
)

func TestStatusPageEmbedded(t *testing.T) {
	page := string(StatusPageHTML)
	for _, want := range []string{"InfraForge", "/healthz", "/readyz", "/version", "/metrics", "CHAOS_ENABLED"} {
		if !strings.Contains(page, want) {
			t.Fatalf("embedded status page missing %q", want)
		}
	}
}
