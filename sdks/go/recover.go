package logspy

import (
	"fmt"
	"runtime/debug"
)

func (c *Client) logPanic(v any) {
	defer func() { _ = recover() }()
	if !c.recording() {
		return
	}
	c.Log(LevelError, fmt.Errorf("panic: %v\n%s", v, debug.Stack()))
}

// Recover records a panic with its stack, and stops it. Defer it directly:
//
//	defer logspy.Recover()
func Recover() {
	if v := recover(); v != nil {
		Default().logPanic(v)
	}
}

// RecoverAndRepanic records a panic with its stack, then panics again with the
// same value, so the program still stops. Defer it directly:
//
//	defer logspy.RecoverAndRepanic()
func RecoverAndRepanic() {
	if v := recover(); v != nil {
		Default().logPanic(v)
		panic(v)
	}
}

// Recover is like the package function, for this client.
func (c *Client) Recover() {
	if v := recover(); v != nil {
		c.logPanic(v)
	}
}

// Go runs fn in a new goroutine and records a panic in it instead of letting
// it stop the program.
func Go(fn func()) {
	go func() {
		defer Recover()
		fn()
	}()
}
