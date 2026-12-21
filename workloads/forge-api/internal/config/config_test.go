package config

import "testing"

func env(values map[string]string) func(string) string {
	return func(key string) string {
		return values[key]
	}
}

func TestLoadDefaults(t *testing.T) {
	cfg, err := Load(env(nil))
	if err != nil {
		t.Fatalf("Load() error = %v", err)
	}
	if cfg.Port != DefaultPort {
		t.Fatalf("Port = %d, want %d", cfg.Port, DefaultPort)
	}
	if cfg.ChaosEnabled {
		t.Fatal("ChaosEnabled = true, want false")
	}
}

func TestLoadValues(t *testing.T) {
	cfg, err := Load(env(map[string]string{
		"PORT":          " 9090 ",
		"CHAOS_ENABLED": "true",
	}))
	if err != nil {
		t.Fatalf("Load() error = %v", err)
	}
	if cfg.Port != 9090 {
		t.Fatalf("Port = %d, want 9090", cfg.Port)
	}
	if !cfg.ChaosEnabled {
		t.Fatal("ChaosEnabled = false, want true")
	}
}

func TestLoadRejectsInvalidValues(t *testing.T) {
	tests := []struct {
		name string
		env  map[string]string
	}{
		{name: "port not a number", env: map[string]string{"PORT": "http"}},
		{name: "port zero", env: map[string]string{"PORT": "0"}},
		{name: "port too large", env: map[string]string{"PORT": "65536"}},
		{name: "chaos invalid", env: map[string]string{"CHAOS_ENABLED": "sometimes"}},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := Load(env(tc.env)); err == nil {
				t.Fatal("Load() error = nil, want error")
			}
		})
	}
}
