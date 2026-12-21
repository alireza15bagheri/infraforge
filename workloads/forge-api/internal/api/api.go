// Package api implements the HTTP contract for the forge-api reference workload.
package api

import (
	"bytes"
	"encoding/json"
	"fmt"
	"html/template"
	"net/http"
	"runtime"
	"sync/atomic"

	"github.com/prometheus/client_golang/prometheus"
	"github.com/prometheus/client_golang/prometheus/promhttp"

	forgeapi "github.com/alireza15bagheri/infraforge/workloads/forge-api"
)

// VersionInfo is the JSON payload returned by GET /version.
type VersionInfo struct {
	Version   string `json:"version"`
	Commit    string `json:"commit"`
	BuildDate string `json:"buildDate"`
	GoVersion string `json:"goVersion"`
}

// Options configures a Server.
type Options struct {
	Version        string
	Commit         string
	BuildDate      string
	ChaosEnabled   bool
	StatusPageHTML []byte
}

// Server owns the forge-api HTTP handler, metrics registry, and chaos state.
type Server struct {
	version    VersionInfo
	chaos      *chaosState
	ready      atomic.Bool
	handler    http.Handler
	metrics    *metrics
	statusPage *template.Template
}

// New builds a Server from opts. It fails when the status page template is
// invalid so a broken build cannot start.
func New(opts Options) (*Server, error) {
	if len(opts.StatusPageHTML) == 0 {
		opts.StatusPageHTML = forgeapi.StatusPageHTML
	}
	if opts.Version == "" {
		opts.Version = "0.1.0"
	}
	if opts.Commit == "" {
		opts.Commit = "unknown"
	}
	if opts.BuildDate == "" {
		opts.BuildDate = "unknown"
	}

	page, err := template.New("status").Parse(string(opts.StatusPageHTML))
	if err != nil {
		return nil, fmt.Errorf("parse status page template: %w", err)
	}

	registry := prometheus.NewRegistry()
	m := newMetrics(registry, opts.Version, opts.Commit)

	s := &Server{
		version: VersionInfo{
			Version:   opts.Version,
			Commit:    opts.Commit,
			BuildDate: opts.BuildDate,
			GoVersion: runtime.Version(),
		},
		chaos:      &chaosState{},
		metrics:    m,
		statusPage: page,
	}
	s.ready.Store(true)

	mux := http.NewServeMux()
	mux.Handle("GET /{$}", s.instrument("/", s.handleIndex))
	mux.Handle("GET /version", s.instrument("/version", s.handleVersion))
	mux.Handle("GET /healthz", s.instrument("/healthz", s.handleHealthz))
	mux.Handle("GET /readyz", s.instrument("/readyz", s.handleReadyz))
	mux.Handle("GET /metrics", promhttp.HandlerFor(registry, promhttp.HandlerOpts{}))
	if opts.ChaosEnabled {
		mux.Handle("POST /chaos", s.instrument("/chaos", s.handleChaos))
	}
	s.handler = mux

	return s, nil
}

// Handler returns the root HTTP handler.
func (s *Server) Handler() http.Handler {
	return s.handler
}

// SetReady flips the readiness state. main sets it false during shutdown.
func (s *Server) SetReady(ready bool) {
	s.ready.Store(ready)
}

func (s *Server) handleIndex(w http.ResponseWriter, r *http.Request) {
	if s.applyChaos(w, r) {
		return
	}

	var buf bytes.Buffer
	if err := s.statusPage.Execute(&buf, s.version); err != nil {
		http.Error(w, "internal server error", http.StatusInternalServerError)
		return
	}

	w.Header().Set("Content-Type", "text/html; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	_, _ = w.Write(buf.Bytes())
}

func (s *Server) handleVersion(w http.ResponseWriter, _ *http.Request) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	_ = json.NewEncoder(w).Encode(s.version)
}

func (s *Server) handleHealthz(w http.ResponseWriter, _ *http.Request) {
	writeText(w, http.StatusOK, "ok\n")
}

func (s *Server) handleReadyz(w http.ResponseWriter, _ *http.Request) {
	if !s.ready.Load() {
		writeText(w, http.StatusServiceUnavailable, "not ready\n")
		return
	}
	writeText(w, http.StatusOK, "ok\n")
}

func writeText(w http.ResponseWriter, status int, body string) {
	w.Header().Set("Content-Type", "text/plain; charset=utf-8")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_, _ = w.Write([]byte(body))
}
