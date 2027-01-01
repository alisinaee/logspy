package logspy

import (
	"io"
	"strings"
)

type lineWriter struct {
	client *Client // nil: the default client
	level  Level
}

func (w lineWriter) Write(p []byte) (n int, err error) {
	defer func() { _ = recover() }()
	c := w.client
	if c == nil {
		c = Default()
	}
	if !c.recording() {
		return len(p), nil
	}
	for _, line := range strings.Split(string(p), "\n") {
		if line = strings.TrimRight(line, "\r"); line != "" {
			c.Log(w.level, line)
		}
	}
	return len(p), nil
}

// Writer is an io.Writer that records each line written to it. It always
// reports success, so it is safe in an io.MultiWriter:
//
//	log.SetOutput(io.MultiWriter(os.Stderr, logspy.Writer(logspy.LevelLog)))
//
// It writes to the default client, so it can be made before Start.
func Writer(level Level) io.Writer { return lineWriter{level: level} }

// Writer is like the package function, for this client.
func (c *Client) Writer(level Level) io.Writer { return lineWriter{client: c, level: level} }
