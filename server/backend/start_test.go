package main

import (
	"errors"
	"fmt"
	"math/rand"
	"net"
	"testing"
	"time"

	"github.com/HuolalaTech/page-spy-api/container"
	"github.com/HuolalaTech/page-spy-api/rpc"
)

// Holds the port page-spy-api picks in this second, as another program would.
func TestServerStartsWhenTheInternalPortIsBusy(t *testing.T) {
	c, err := container.InitContainer()
	if err != nil {
		t.Fatal(err)
	}
	// Start early in a second, so the first try is in the same one.
	time.Sleep(time.Until(time.Now().Truncate(time.Second).Add(time.Second + 20*time.Millisecond)))
	port := rand.New(rand.NewSource(time.Now().Unix())).Intn(65535-1024) + 1024
	if busy, err := net.Listen("tcp", fmt.Sprintf(":%d", port)); err == nil {
		defer busy.Close()
	}

	tries := 0
	err = startWithFreePort(func() error {
		tries++
		err := c.Invoke(func(*rpc.AddressManager) {})
		if tries == 1 && err == nil {
			t.Fatal("the busy port did not stop the first try")
		}
		return err
	}, startRetryWait)
	if err != nil {
		t.Fatalf("still failed after %d tries: %v", tries, err)
	}
}

func TestStartRetriesOnlyABusyPort(t *testing.T) {
	for _, c := range []struct {
		err   error
		tries int
	}{
		{nil, 1},
		{errors.New("bad config"), 1},
		{errors.New("get available port try times than limit"), startTries},
	} {
		tries := 0
		if err := startWithFreePort(func() error { tries++; return c.err }, 0); err != c.err || tries != c.tries {
			t.Errorf("%v: got %v after %d tries, want %d", c.err, err, tries, c.tries)
		}
	}
}
