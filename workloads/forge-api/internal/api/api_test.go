package api

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

const testStatusPage = `<!doctype html><html><body><h1>InfraForge</h1><p>version {{.Version}}</p></body></html>`

func newTestServer(t *testing.T, chaosEnabled bool) *Server {
	t.Helper()
	s, err := New(Options{
		Version:        "0.1.0-test",
		Commit:         "test-commit",
		BuildDate:      "2026-12-21T00:00:00Z",
		ChaosEnabled:   chaosEnabled,
		StatusPageHTML: []byte(testStatusPage),
	})
	if err != nil {
		t.Fatalf("New() error = %v", err)
	}
	return s
}

func request(t *testing.T, s *Server, method, target string) *httptest.ResponseRecorder {
	t.Helper()
	rec := httptest.NewRecorder()
	s.Handler().ServeHTTP(rec, httptest.NewRequest(method, target, nil))
	return rec
}

func TestHealthz(t *testing.T) {
	s := newTestServer(t, false)
	rec := request(t, s, http.MethodGet, "/healthz")
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusOK)
	}
	if got := rec.Body.String(); got != "ok\n" {
		t.Fatalf("body = %q, want %q", got, "ok\n")
	}
}

func TestReadyz(t *testing.T) {
	s := newTestServer(t, false)
	rec := request(t, s, http.MethodGet, "/readyz")
	if rec.Code != http.StatusOK {
		t.Fatalf("ready status = %d, want %d", rec.Code, http.StatusOK)
	}

	s.SetReady(false)
	rec = request(t, s, http.MethodGet, "/readyz")
	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("not-ready status = %d, want %d", rec.Code, http.StatusServiceUnavailable)
	}
}

func TestVersion(t *testing.T) {
	s := newTestServer(t, false)
	rec := request(t, s, http.MethodGet, "/version")
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusOK)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "application/json" {
		t.Fatalf("Content-Type = %q, want application/json", ct)
	}

	var info VersionInfo
	if err := json.Unmarshal(rec.Body.Bytes(), &info); err != nil {
		t.Fatalf("decode version JSON: %v", err)
	}
	if info.Version != "0.1.0-test" || info.Commit != "test-commit" || info.BuildDate != "2026-12-21T00:00:00Z" {
		t.Fatalf("version payload = %+v", info)
	}
	if info.GoVersion == "" {
		t.Fatal("goVersion is empty")
	}
}

func TestIndex(t *testing.T) {
	s := newTestServer(t, false)
	rec := request(t, s, http.MethodGet, "/")
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusOK)
	}
	if ct := rec.Header().Get("Content-Type"); ct != "text/html; charset=utf-8" {
		t.Fatalf("Content-Type = %q, want text/html; charset=utf-8", ct)
	}
	body := rec.Body.String()
	if !strings.Contains(body, "InfraForge") || !strings.Contains(body, "0.1.0-test") {
		t.Fatalf("status page body missing expected content: %q", body)
	}
}

func TestUnknownPathReturns404(t *testing.T) {
	s := newTestServer(t, false)
	rec := request(t, s, http.MethodGet, "/not-a-route")
	if rec.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusNotFound)
	}
}

func TestChaosDisabledReturns404(t *testing.T) {
	s := newTestServer(t, false)
	for _, method := range []string{http.MethodGet, http.MethodPost} {
		rec := request(t, s, method, "/chaos")
		if rec.Code != http.StatusNotFound {
			t.Fatalf("%s /chaos status = %d, want %d", method, rec.Code, http.StatusNotFound)
		}
	}
}

func TestChaosErrorFaultAndReset(t *testing.T) {
	s := newTestServer(t, true)

	rec := request(t, s, http.MethodPost, "/chaos?mode=error")
	if rec.Code != http.StatusOK {
		t.Fatalf("enable chaos status = %d, want %d: %s", rec.Code, http.StatusOK, rec.Body.String())
	}

	rec = request(t, s, http.MethodGet, "/")
	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("faulted / status = %d, want %d", rec.Code, http.StatusInternalServerError)
	}

	for _, path := range []string{"/healthz", "/readyz", "/version", "/metrics"} {
		rec = request(t, s, http.MethodGet, path)
		if rec.Code != http.StatusOK {
			t.Fatalf("%s status = %d during chaos, want %d", path, rec.Code, http.StatusOK)
		}
	}

	rec = request(t, s, http.MethodPost, "/chaos?mode=off")
	if rec.Code != http.StatusOK {
		t.Fatalf("reset chaos status = %d, want %d", rec.Code, http.StatusOK)
	}
	rec = request(t, s, http.MethodGet, "/")
	if rec.Code != http.StatusOK {
		t.Fatalf("reset / status = %d, want %d", rec.Code, http.StatusOK)
	}
}

func TestChaosLatencyFault(t *testing.T) {
	s := newTestServer(t, true)
	rec := request(t, s, http.MethodPost, "/chaos?mode=latency&delay=50ms")
	if rec.Code != http.StatusOK {
		t.Fatalf("enable latency status = %d, want %d: %s", rec.Code, http.StatusOK, rec.Body.String())
	}

	start := time.Now()
	rec = request(t, s, http.MethodGet, "/")
	elapsed := time.Since(start)
	if rec.Code != http.StatusOK {
		t.Fatalf("latency / status = %d, want %d", rec.Code, http.StatusOK)
	}
	if elapsed < 40*time.Millisecond {
		t.Fatalf("latency / elapsed = %s, want >= 40ms", elapsed)
	}

	rec = request(t, s, http.MethodPost, "/chaos?mode=off")
	if rec.Code != http.StatusOK {
		t.Fatalf("reset chaos status = %d, want %d", rec.Code, http.StatusOK)
	}
}

func TestChaosValidation(t *testing.T) {
	s := newTestServer(t, true)
	tests := []struct {
		name   string
		method string
		target string
		want   int
	}{
		{name: "missing mode", method: http.MethodPost, target: "/chaos", want: http.StatusBadRequest},
		{name: "unknown mode", method: http.MethodPost, target: "/chaos?mode=bogus", want: http.StatusBadRequest},
		{name: "invalid delay", method: http.MethodPost, target: "/chaos?mode=latency&delay=soon", want: http.StatusBadRequest},
		{name: "zero delay", method: http.MethodPost, target: "/chaos?mode=latency&delay=0s", want: http.StatusBadRequest},
		{name: "delay too large", method: http.MethodPost, target: "/chaos?mode=latency&delay=10s", want: http.StatusBadRequest},
		{name: "wrong method", method: http.MethodGet, target: "/chaos", want: http.StatusMethodNotAllowed},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			rec := request(t, s, tc.method, tc.target)
			if rec.Code != tc.want {
				t.Fatalf("%s %s status = %d, want %d", tc.method, tc.target, rec.Code, tc.want)
			}
		})
	}
}

func TestMetrics(t *testing.T) {
	s := newTestServer(t, false)
	request(t, s, http.MethodGet, "/healthz")

	rec := request(t, s, http.MethodGet, "/metrics")
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusOK)
	}
	body := rec.Body.String()
	for _, want := range []string{
		"forge_api_http_requests_total",
		`path="/healthz"`,
		`status="200"`,
		"forge_api_http_request_duration_seconds",
		"forge_api_build_info",
		`version="0.1.0-test"`,
		`commit="test-commit"`,
	} {
		if !strings.Contains(body, want) {
			t.Fatalf("/metrics body missing %q:\n%s", want, body)
		}
	}
}

func TestNewRejectsInvalidStatusPage(t *testing.T) {
	_, err := New(Options{StatusPageHTML: []byte("{{.Version")})
	if err == nil {
		t.Fatal("New() error = nil, want template parse error")
	}
}
