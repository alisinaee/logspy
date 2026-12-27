package main

import (
	"log"
	"strings"
	"time"
)

const (
	startTries = 5
	// page-spy-api seeds its random port with the current second, so all of
	// its own tries in one second use the same port. Wait for the next one.
	startRetryWait = 1100 * time.Millisecond
)

// startWithFreePort runs invoke again when page-spy-api found no free port for
// its internal connection. Any other error is returned at once.
func startWithFreePort(invoke func() error, wait time.Duration) error {
	for try := 1; ; try++ {
		err := invoke()
		if err == nil || try == startTries || !strings.Contains(err.Error(), "get available port") {
			return err
		}
		log.Printf("the internal port was busy, trying another one (%d of %d)", try, startTries-1)
		time.Sleep(wait)
	}
}
