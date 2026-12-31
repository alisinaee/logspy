package logspy

import "strings"

// Tracking tells whether the SDK records from the start or waits for the panel.
type Tracking string

const (
	// TrackingAlways records from the start. This is the default.
	TrackingAlways Tracking = "always"
	// TrackingOnDemand records nothing until Resume is called.
	TrackingOnDemand Tracking = "onDemand"
)

// Config configures LOGSPY. The zero value is disabled: nothing is hooked,
// no socket is opened and no buffer is allocated.
type Config struct {
	// Enabled must be true, and Server not empty, or LOGSPY does nothing.
	Enabled bool
	// Server is the address of the LOGSPY server, such as "192.168.1.20:6752".
	// An "https://" or "http://" prefix is read as the scheme.
	Server string
	// Project is the group of the room. Default "default".
	Project string
	// SSL forces https/wss (true) or http/ws (false). Nil takes it from the
	// scheme in Server, and plain http otherwise.
	SSL *bool
	// Secret is the room password, when the server asks for one.
	Secret string
	// IngestKey is sent as `X-LogSpy-Key` to the settings endpoint.
	IngestKey string
	// Title is the label of the room. Default: the device name.
	Title string
	// Tracking is TrackingAlways by default.
	Tracking Tracking
	// DisableRemoteControl leaves `tracking`, `recording` and `actions` out of
	// the room tags.
	DisableRemoteControl bool

	// RedactHeaders replaces the default header names (case-insensitive).
	RedactHeaders []string
	// RedactBodyKeys replaces the default body keys.
	RedactBodyKeys []string
	// RedactQueryParams replaces the default query parameters.
	RedactQueryParams []string
	// RedactPatterns replaces the default patterns found by shape in any text.
	RedactPatterns []Pattern
	// MaxBodyBytes is the largest body kept whole. Default 2 MB.
	MaxBodyBytes int

	// OS and OSVersion override the detected platform in the room name.
	OS        string
	OSVersion string
}

// Bool returns a pointer to b, for Config.SSL.
func Bool(b bool) *bool { return &b }

const defaultMaxBody = 2 * 1024 * 1024

func (c Config) isEnabled() bool {
	return c.Enabled && strings.TrimSpace(c.Server) != ""
}

func (c Config) project() string {
	if strings.TrimSpace(c.Project) == "" {
		return "default"
	}
	return c.Project
}

func (c Config) maxBody() int {
	if c.MaxBodyBytes == 0 {
		return defaultMaxBody
	}
	if c.MaxBodyBytes < 0 {
		return 0
	}
	return c.MaxBodyBytes
}
