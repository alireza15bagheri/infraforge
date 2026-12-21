package api

import (
	"encoding/json"
	"net/http"
	"strings"
	"sync"
	"time"
)

const maxChaosDelay = 5 * time.Second

type faultMode string

const (
	faultOff     faultMode = "off"
	faultError   faultMode = "error"
	faultLatency faultMode = "latency"
)

type chaosState struct {
	mu    sync.RWMutex
	mode  faultMode
	delay time.Duration
}

func (c *chaosState) snapshot() (faultMode, time.Duration) {
	c.mu.RLock()
	defer c.mu.RUnlock()
	return c.mode, c.delay
}

func (c *chaosState) set(mode faultMode, delay time.Duration) {
	c.mu.Lock()
	defer c.mu.Unlock()
	c.mode = mode
	c.delay = delay
}

func (c *chaosState) clear() {
	c.set(faultOff, 0)
}

// applyChaos applies the active fault to GET / only. Health, readiness,
// version, metrics, and chaos requests are never faulted.
func (s *Server) applyChaos(w http.ResponseWriter, r *http.Request) bool {
	mode, delay := s.chaos.snapshot()
	switch mode {
	case faultError:
		http.Error(w, "chaos: injected error", http.StatusInternalServerError)
		return true
	case faultLatency:
		timer := time.NewTimer(delay)
		defer timer.Stop()
		select {
		case <-timer.C:
			return false
		case <-r.Context().Done():
			return true
		}
	default:
		return false
	}
}

type chaosResponse struct {
	Mode  string `json:"mode"`
	Delay string `json:"delay,omitempty"`
}

func (s *Server) handleChaos(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query()
	mode := faultMode(strings.ToLower(strings.TrimSpace(query.Get("mode"))))

	switch mode {
	case faultOff:
		s.chaos.clear()
		writeJSON(w, http.StatusOK, chaosResponse{Mode: string(faultOff)})
	case faultError:
		s.chaos.set(faultError, 0)
		writeJSON(w, http.StatusOK, chaosResponse{Mode: string(faultError)})
	case faultLatency:
		rawDelay := strings.TrimSpace(query.Get("delay"))
		if rawDelay == "" {
			rawDelay = "500ms"
		}
		delay, err := time.ParseDuration(rawDelay)
		if err != nil || delay <= 0 || delay > maxChaosDelay {
			writeJSON(w, http.StatusBadRequest, map[string]string{
				"error": "delay must be a positive Go duration no greater than 5s",
			})
			return
		}
		s.chaos.set(faultLatency, delay)
		writeJSON(w, http.StatusOK, chaosResponse{Mode: string(faultLatency), Delay: delay.String()})
	default:
		writeJSON(w, http.StatusBadRequest, map[string]string{
			"error": "mode must be one of off, error, latency",
		})
	}
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json")
	w.Header().Set("Cache-Control", "no-store")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}
