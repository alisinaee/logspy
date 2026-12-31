package logspy

import (
	"fmt"
	"regexp"
	"strconv"
	"testing"
	"time"
)

func TestRingBuffer(t *testing.T) {
	r := newRingBuffer(3, 1<<20)
	for i := 1; i <= 5; i++ {
		r.add(strconv.Itoa(i), []byte(fmt.Sprint(i)))
	}
	if r.count() != 3 {
		t.Fatalf("count %d", r.count())
	}
	ids := func(list []historyEntry) string {
		s := ""
		for _, e := range list {
			s += e.id
		}
		return s
	}
	if got := ids(r.since("")); got != "345" {
		t.Errorf("all: %s", got)
	}
	if got := ids(r.since("4")); got != "5" {
		t.Errorf("after 4: %s", got)
	}
	if got := ids(r.since("5")); got != "" {
		t.Errorf("after last: %s", got)
	}
	if got := ids(r.since("nope")); got != "345" {
		t.Errorf("unknown id flushes everything: %s", got)
	}
	small := newRingBuffer(100, 10)
	for i := 0; i < 5; i++ {
		small.add(strconv.Itoa(i), []byte("123456"))
	}
	if small.count() != 1 {
		t.Errorf("byte cap kept %d", small.count())
	}
}

func TestBackoff(t *testing.T) {
	d := initialRetry
	var got []time.Duration
	for i := 0; i < 8; i++ {
		got = append(got, d)
		d = nextDelay(d)
	}
	want := []time.Duration{2 * time.Second, 3 * time.Second, 4500 * time.Millisecond, 6750 * time.Millisecond}
	for i, w := range want {
		if got[i] != w {
			t.Errorf("step %d: %v, want %v", i, got[i], w)
		}
	}
	if got[7] != maxRetry {
		t.Errorf("cap: %v", got[7])
	}
}

func TestDeviceNameAndServer(t *testing.T) {
	re := regexp.MustCompile(`^(android|ios|ipados|macos|windows|linux|web)/\S+ logspy-go/0\.1\.0$`)
	os, v := platform()
	if name := deviceName(os, v); !re.MatchString(name) {
		t.Errorf("device name %q", name)
	}
	if got := deviceName("Linux", ""); got != "linux/0 logspy-go/0.1.0" {
		t.Errorf("got %q", got)
	}
	api, secure := normalizeServer(" https://h.test:1/logspy/ ", nil)
	if api != "h.test:1/logspy" || !secure {
		t.Errorf("%q %v", api, secure)
	}
	if api, secure = normalizeServer("http://h", Bool(true)); api != "h" || !secure {
		t.Errorf("ssl override: %q %v", api, secure)
	}
	if got := routeMarker("push", "page", "Home", "/home", 5); got != "[ROUTE]\x1fpush\x1fpage\x1fHome\x1f/home\x1f\x1f5" {
		t.Errorf("marker %q", got)
	}
	if id := randomID(); len(id) != 11 {
		t.Errorf("id %q", id)
	}
}

func TestDisabledByDefault(t *testing.T) {
	for _, cfg := range []Config{{}, {Enabled: true}, {Server: "x:1"}, {Enabled: true, Server: "  "}} {
		if c := Start(cfg); c != nil {
			t.Fatalf("started with %+v", cfg)
		}
		c := New(cfg)
		if c.IsEnabled() || c.hist != nil || c.atoms != nil || c.out != nil {
			t.Fatalf("allocated with %+v", cfg)
		}
		c.Start()
		c.Log(LevelError, "x")
		c.Route("push", "page", "a", "b")
		c.Identify("u", nil)
		if c.running || c.HistoryCount() != 0 {
			t.Fatal("a disabled client ran")
		}
	}
	// The package functions work before Start.
	Log(LevelInfo, "nothing")
	Logf(LevelInfo, "%d", 1)
	Pause()
	Resume()
	Stop()
	var nilClient *Client
	nilClient.Log(LevelLog, "x")
	nilClient.Stop()
	if IsEnabled() || DeviceName() != "" {
		t.Fatal("default client should be disabled")
	}
}
