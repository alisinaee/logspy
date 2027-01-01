// Package logspy sends the logs and HTTP calls of a Go program to a LOGSPY
// server, so they show in the LOGSPY panel while the program runs.
//
// LOGSPY is disabled by default. Until Start is called with Enabled set and a
// Server, it installs no hook, opens no socket and allocates no buffer.
//
//	logspy.Start(logspy.Config{Enabled: true, Server: "192.168.1.20:6752"})
//	defer logspy.Stop()
//
//	slog.SetDefault(slog.New(logspy.NewHandler(slog.Default().Handler())))
//	http.DefaultClient.Transport = logspy.NewTransport(nil)
//
// Secrets are hidden on the device, before a message is kept or sent. Nothing
// here panics or returns an error into the host program.
package logspy

import "sync/atomic"

var std atomic.Pointer[Client]

// Default is the client of the package functions, nil before Start.
func Default() *Client { return std.Load() }

// Start makes the default client from cfg and connects in the background. With
// a disabled config it does nothing and returns nil.
func Start(cfg Config) *Client {
	defer func() { _ = recover() }()
	if !cfg.isEnabled() {
		return nil
	}
	c := New(cfg)
	if old := std.Swap(c); old != nil {
		old.Stop()
	}
	c.Start()
	return c
}

// Stop stops the default client.
func Stop() { Default().Stop() }

// Pause stops recording, until Resume.
func Pause() { Default().Pause() }

// Resume starts recording again.
func Resume() { Default().Resume() }

// Identify sets the user, and traits that show in the panel.
func Identify(user string, traits map[string]string) { Default().Identify(user, traits) }

// Log records one console line; each argument is one value of the line.
func Log(level Level, args ...any) { Default().Log(level, args...) }

// Logf records one console line made with fmt.Sprintf.
func Logf(level Level, format string, args ...any) { Default().Logf(level, format, args...) }

// Route records a page change. See Client.Route.
func Route(operation, kind, name, address string) { Default().Route(operation, kind, name, address) }

// IsEnabled tells whether the default client records anything.
func IsEnabled() bool { return Default().IsEnabled() }

// DeviceName is the room name of the default client.
func DeviceName() string { return Default().DeviceName() }
