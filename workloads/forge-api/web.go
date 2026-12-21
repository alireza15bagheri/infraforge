// Package forgeapi exposes embedded assets for the forge-api reference workload.
package forgeapi

import _ "embed"

// StatusPageHTML is the dependency-free status page served at GET /.
//
//go:embed web/index.html
var StatusPageHTML []byte
