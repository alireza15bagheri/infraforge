// Package config loads forge-api runtime configuration from the environment.
package config

import (
	"fmt"
	"strconv"
	"strings"
)

const (
	// DefaultPort is the HTTP port used when PORT is not set.
	DefaultPort = 8080
	// DefaultChaosEnabled keeps the test-only /chaos endpoint disabled.
	DefaultChaosEnabled = false
)

// Config is the runtime configuration for forge-api.
type Config struct {
	Port         int
	ChaosEnabled bool
}

// Load reads configuration from getenv. Invalid values fail closed instead of
// silently falling back to a default.
func Load(getenv func(string) string) (Config, error) {
	cfg := Config{
		Port:         DefaultPort,
		ChaosEnabled: DefaultChaosEnabled,
	}

	if raw := strings.TrimSpace(getenv("PORT")); raw != "" {
		port, err := strconv.Atoi(raw)
		if err != nil || port < 1 || port > 65535 {
			return Config{}, fmt.Errorf("PORT must be an integer between 1 and 65535, got %q", raw)
		}
		cfg.Port = port
	}

	if raw := strings.TrimSpace(getenv("CHAOS_ENABLED")); raw != "" {
		enabled, err := strconv.ParseBool(raw)
		if err != nil {
			return Config{}, fmt.Errorf("CHAOS_ENABLED must be true or false, got %q", raw)
		}
		cfg.ChaosEnabled = enabled
	}

	return cfg, nil
}
