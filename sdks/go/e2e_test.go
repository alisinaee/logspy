package logspy

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/coder/websocket"
)

// fakeServer is the part of a LOGSPY server a device talks to.
type fakeServer struct {
	*httptest.Server
	mu      sync.Mutex
	frames  []map[string]any
	creates int
	conns   chan *websocket.Conn
	query   string
}

func newFakeServer(t *testing.T) *fakeServer {
	f := &fakeServer{conns: make(chan *websocket.Conn, 4)}
	mux := http.NewServeMux()
	mux.HandleFunc("/api/v1/room/create", func(w http.ResponseWriter, r *http.Request) {
		f.mu.Lock()
		f.creates++
		f.query = r.URL.RawQuery
		f.mu.Unlock()
		body, _ := io.ReadAll(r.Body)
		if r.Method != http.MethodPost || !strings.Contains(string(body), `"useSecret":false`) {
			http.Error(w, "bad", 400)
			return
		}
		_, _ = w.Write([]byte(`{"data":{"address":"room-1","name":"n"}}`))
	})
	mux.HandleFunc("/api/v1/settings", func(w http.ResponseWriter, r *http.Request) {
		_, _ = w.Write([]byte(`{"data":{"version":1,"settings":{"privacy":{"headers":["x-team"],"keys":["ssn"]}}}}`))
	})
	mux.HandleFunc("/api/v1/ws/room/join", func(w http.ResponseWriter, r *http.Request) {
		ws, err := websocket.Accept(w, r, nil)
		if err != nil {
			return
		}
		f.conns <- ws
		_ = ws.Write(r.Context(), websocket.MessageText, []byte(`{"type":"connect","content":{"selfConnection":{"address":"self","userId":"Client"},"roomConnections":[]}}`))
		for {
			_, data, err := ws.Read(context.Background())
			if err != nil {
				return
			}
			var m map[string]any
			if json.Unmarshal(data, &m) == nil {
				f.mu.Lock()
				f.frames = append(f.frames, m)
				f.mu.Unlock()
			}
		}
	})
	f.Server = httptest.NewServer(mux)
	t.Cleanup(f.Close)
	return f
}

func (f *fakeServer) config() Config {
	return Config{Enabled: true, Server: strings.TrimPrefix(f.URL, "http://"), Project: "shop", OS: "linux", OSVersion: "6.1"}
}

// wait returns the first frame that fits, or fails.
func (f *fakeServer) wait(t *testing.T, what string, fits func(map[string]any) bool) map[string]any {
	t.Helper()
	deadline := time.Now().Add(8 * time.Second)
	for time.Now().Before(deadline) {
		f.mu.Lock()
		for _, m := range f.frames {
			if fits(m) {
				f.mu.Unlock()
				return m
			}
		}
		f.mu.Unlock()
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("no frame: %s\nframes: %v", what, f.frames)
	return nil
}

func broadcastOf(m map[string]any, typ string) map[string]any {
	if m["type"] != "broadcast" {
		return nil
	}
	content, _ := m["content"].(map[string]any)
	data, _ := content["data"].(map[string]any)
	if data["type"] != typ {
		return nil
	}
	return data
}

func consoleText(m map[string]any, contains string) bool {
	data := broadcastOf(m, "console")
	if data == nil {
		return false
	}
	d, _ := data["data"].(map[string]any)
	logs, _ := d["logs"].([]any)
	for _, l := range logs {
		if a, _ := l.(map[string]any); strings.Contains(a["value"].(string), contains) {
			return true
		}
	}
	return false
}

func (f *fakeServer) send(t *testing.T, ws *websocket.Conn, frame string) {
	t.Helper()
	if err := ws.Write(context.Background(), websocket.MessageText, []byte(frame)); err != nil {
		t.Fatal(err)
	}
}

func TestConnectLogReplayAndRedaction(t *testing.T) {
	f := newFakeServer(t)
	c := New(f.config())
	c.Start()
	defer c.Stop()
	ws := <-f.conns

	// Before the panel joins: kept in the history.
	c.Log(LevelWarn, "login token: ", "abc123xyz")
	c.Logf(LevelInfo, "visit https://u:pw@h.test/p?password=hunter2")
	c.Route("push", "page", "Home", "/reset?token=t0k3n")

	info := f.wait(t, "updateRoomInfo", func(m map[string]any) bool { return m["type"] == "updateRoomInfo" })
	tags := info["content"].(map[string]any)["info"].(map[string]any)["tags"].(map[string]any)
	if tags["tracking"] != "on" || tags["group"] != "shop" || tags["name"] != "linux/6.1 logspy-go/0.1.0" {
		t.Errorf("tags %v", tags)
	}
	if !strings.Contains(f.query, "group=shop") || !strings.Contains(f.query, "name=linux%2F6.1+logspy-go%2F0.1.0") {
		t.Errorf("room create query %q", f.query)
	}

	f.send(t, ws, `{"type":"join","content":{"connection":{"address":"dbg","userId":"Debugger"}}}`)
	ci := f.wait(t, "client-info", func(m map[string]any) bool { return broadcastOf(m, "client-info") != nil })
	cd := broadcastOf(ci, "client-info")["data"].(map[string]any)
	if cd["sdk"] != "logspy-go" || cd["isDevTools"] != false || cd["ua"] != "linux/6.1 logspy-go/0.1.0" {
		t.Errorf("client-info %v", cd)
	}
	if c.HistoryCount() != 3 {
		t.Errorf("client-info must not be kept: history %d", c.HistoryCount())
	}

	f.send(t, ws, `{"type":"message","content":{"from":{"address":"dbg","userId":"Debugger"},"to":{"address":"self"},"data":{"type":"debugger-online","data":{"latestId":""}}}}`)
	f.wait(t, "replay", func(m map[string]any) bool {
		if m["type"] != "message" {
			return false
		}
		content := m["content"].(map[string]any)
		to := content["to"].(map[string]any)
		data := content["data"].(map[string]any)
		return to["address"] == "dbg" && data["type"] == "console" && strings.Contains(toJSON(data), "[ROUTE]")
	})
	f.mu.Lock()
	all := toJSON(f.frames)
	f.mu.Unlock()
	for _, secret := range []string{"abc123xyz", "hunter2", "pw@", "t0k3n"} {
		if strings.Contains(all, secret) {
			t.Errorf("%q leaked: %s", secret, all)
		}
	}
	if !strings.Contains(all, "<redacted>") {
		t.Error("nothing was redacted")
	}

	// A later debugger asks from the last id it has: only the newer ones.
	last := c.hist.since("")
	c.Log(LevelError, "newer")
	f.send(t, ws, `{"type":"message","content":{"from":{"address":"dbg2"},"to":{"address":"self"},"data":{"type":"debugger-online","data":{"latestId":"`+last[len(last)-1].id+`"}}}}`)
	f.wait(t, "partial replay", func(m map[string]any) bool {
		return m["type"] == "message" && m["content"].(map[string]any)["to"].(map[string]any)["address"] == "dbg2" &&
			strings.Contains(toJSON(m), "newer")
	})
}

func toJSON(v any) string {
	var b strings.Builder
	enc := json.NewEncoder(&b)
	enc.SetEscapeHTML(false)
	_ = enc.Encode(v)
	return b.String()
}

func TestAtomDetailSystemAndDebug(t *testing.T) {
	f := newFakeServer(t)
	c := New(f.config())
	c.Start()
	defer c.Stop()
	ws := <-f.conns
	f.wait(t, "room info", func(m map[string]any) bool { return m["type"] == "updateRoomInfo" })

	c.Log(LevelLog, map[string]any{"name": "ali", "password": "p1", "tags": []string{"a", "b"}})
	m := f.wait(t, "atom", func(m map[string]any) bool { return strings.Contains(toJSON(m), "__atomId") })
	logs := broadcastOf(m, "console")["data"].(map[string]any)["logs"].([]any)
	a := logs[0].(map[string]any)
	preview := a["value"].(string)
	if a["type"] != "atom" || !strings.Contains(preview, "name: \"ali\"") || strings.Contains(preview, "p1") {
		t.Errorf("preview %q", preview)
	}
	atomID := a["__atomId"].(string)
	from := `"from":{"address":"dbg","userId":"Debugger"},"to":{"address":"self"}`
	f.send(t, ws, `{"type":"message","content":{`+from+`,"data":{"type":"atom-detail","data":{"id":"`+atomID+`"}}}}`)
	d := f.wait(t, "atom-detail", func(m map[string]any) bool { return strings.Contains(toJSON(m), "atom-detail-"+atomID) })
	detail := toJSON(d)
	if !strings.Contains(detail, `"name":{"id"`) || strings.Contains(detail, "p1") || !strings.Contains(detail, "<redacted>") {
		t.Errorf("detail %s", detail)
	}

	f.send(t, ws, `{"type":"message","content":{`+from+`,"data":{"type":"refresh","data":"system"}}}`)
	s := f.wait(t, "system", func(m map[string]any) bool {
		return strings.Contains(toJSON(m), `"features"`) && m["type"] == "message"
	})
	if !strings.Contains(toJSON(s), `"platform":"linux"`) {
		t.Errorf("system %s", toJSON(s))
	}

	f.send(t, ws, `{"type":"message","content":{`+from+`,"data":{"type":"debug","data":"/help"}}}`)
	f.wait(t, "command reply", func(m map[string]any) bool { return m["type"] == "message" && strings.Contains(toJSON(m), "Commands:") })
	f.send(t, ws, `{"type":"message","content":{`+from+`,"data":{"type":"debug","data":"/nope"}}}`)
	f.wait(t, "error reply", func(m map[string]any) bool {
		return strings.Contains(toJSON(m), "Unknown command") && strings.Contains(toJSON(m), `"error"`)
	})
	// Not addressed to this device: ignored.
	f.send(t, ws, `{"type":"message","content":{"from":{"address":"dbg"},"to":{"address":"other"},"data":{"type":"debug","data":"/info"}}}`)
	f.send(t, ws, `{"type":"message","content":{`+from+`,"data":{"type":"debug","data":"console.clear()"}}}`)
	time.Sleep(100 * time.Millisecond)
	if strings.Contains(f.framesJSON(), "macos") || strings.Contains(f.framesJSON(), "project shop") {
		t.Error("answered a message for another device")
	}
}

func (f *fakeServer) framesJSON() string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return toJSON(f.frames)
}

func TestPauseAndRemoteControlTags(t *testing.T) {
	f := newFakeServer(t)
	cfg := f.config()
	cfg.Tracking = TrackingOnDemand
	c := New(cfg)
	c.Start()
	defer c.Stop()
	<-f.conns
	m := f.wait(t, "room info", func(m map[string]any) bool { return m["type"] == "updateRoomInfo" })
	if tags := m["content"].(map[string]any)["info"].(map[string]any)["tags"].(map[string]any); tags["tracking"] != "off" {
		t.Errorf("tags %v", tags)
	}
	c.Log(LevelInfo, "dropped")
	if c.HistoryCount() != 0 {
		t.Error("recorded while paused")
	}
	c.Resume()
	c.Log(LevelInfo, "kept")
	if c.HistoryCount() != 1 {
		t.Error("not recorded after resume")
	}

	cfg.DisableRemoteControl = true
	c2 := New(cfg)
	if _, ok := c2.tags()["tracking"]; ok {
		t.Error("tracking must be left out without remote control")
	}
	c2.Identify("ali", map[string]string{"plan": "pro", "token": "abc"})
	tags := c2.tags()
	if tags["user"] != "ali" || strings.Contains(tags["traits"], "abc") {
		t.Errorf("tags %v", tags)
	}
}

func TestSettingsAddSecretNames(t *testing.T) {
	f := newFakeServer(t)
	c := New(f.config())
	c.Start()
	defer c.Stop()
	deadline := time.Now().Add(3 * time.Second)
	for time.Now().Before(deadline) {
		if got := c.scrubber().body(`{"ssn":"1"}`, "application/json"); strings.Contains(got, "<redacted>") {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Error("server privacy keys were not applied")
}

func TestReconnectKeepsRoomAfterSocketFailure(t *testing.T) {
	f := newFakeServer(t)
	cfg := f.config()
	c := New(cfg)
	c.Start()
	defer c.Stop()
	ws := <-f.conns
	f.wait(t, "room info", func(m map[string]any) bool { return m["type"] == "updateRoomInfo" })
	_ = ws.Close(websocket.StatusInternalError, "boom")
	select {
	case <-f.conns:
	case <-time.After(6 * time.Second):
		t.Fatal("no reconnect")
	}
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.creates != 1 {
		t.Errorf("a socket failure must keep the room: %d rooms created", f.creates)
	}
}

func TestSlogWriterAndRecover(t *testing.T) {
	f := newFakeServer(t)
	c := New(f.config())
	c.Start()
	defer c.Stop()
	<-f.conns
	f.wait(t, "room info", func(m map[string]any) bool { return m["type"] == "updateRoomInfo" })

	var buf strings.Builder
	logger := slog.New(c.Handler(slog.NewTextHandler(&buf, nil))).With("svc", "api").WithGroup("req")
	logger.Warn("slow call", "ms", 812, "api_key", "k-123", slog.Group("user", "id", 7))
	if !strings.Contains(buf.String(), "slow call") {
		t.Errorf("not passed on: %q", buf.String())
	}
	m := f.wait(t, "slog", func(m map[string]any) bool { return consoleText(m, "slow call") })
	data := broadcastOf(m, "console")["data"].(map[string]any)
	if data["logType"] != "warn" {
		t.Errorf("level %v", data["logType"])
	}
	logs := data["logs"].([]any)
	if len(logs) != 2 || !strings.Contains(logs[1].(map[string]any)["value"].(string), "svc: \"api\"") {
		t.Errorf("logs %v", logs)
	}
	if strings.Contains(toJSON(data), "k-123") {
		t.Error("api key leaked")
	}

	logger2 := log.New(io.MultiWriter(io.Discard, c.Writer(LevelError)), "", 0)
	logger2.Printf("boom password=letmein\nsecond")
	f.wait(t, "writer", func(m map[string]any) bool { return consoleText(m, "boom password=<redacted>") })
	f.wait(t, "writer line 2", func(m map[string]any) bool { return consoleText(m, "second") })
	n, err := c.Writer(LevelLog).Write([]byte("x"))
	if n != 1 || err != nil {
		t.Errorf("writer %d %v", n, err)
	}

	func() {
		defer c.Recover()
		panic(errors.New("kaput secret=zzz"))
	}()
	m = f.wait(t, "panic", func(m map[string]any) bool { return consoleText(m, "kaput") })
	if strings.Contains(toJSON(m), "zzz") || !strings.Contains(toJSON(m), `"type":"error"`) {
		t.Errorf("panic frame %s", toJSON(m))
	}

	std.Store(c)
	defer std.Store(nil)
	done := make(chan struct{})
	Go(func() {
		defer close(done)
		panic("in goroutine")
	})
	<-done
	f.wait(t, "go panic", func(m map[string]any) bool { return consoleText(m, "in goroutine") })
	func() {
		defer func() {
			if recover() != "again" {
				t.Error("RecoverAndRepanic must panic with the same value")
			}
		}()
		func() {
			defer RecoverAndRepanic()
			panic("again")
		}()
	}()
}

func TestTransportNeverAltersTheCall(t *testing.T) {
	f := newFakeServer(t)
	c := New(f.config())
	c.Start()
	defer c.Stop()
	<-f.conns
	f.wait(t, "room info", func(m map[string]any) bool { return m["type"] == "updateRoomInfo" })

	var gotBody, gotAuth, gotURL string
	app := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		gotBody, gotAuth, gotURL = string(b), r.Header.Get("Authorization"), r.URL.String()
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("Set-Cookie", "sid=1")
		_, _ = w.Write([]byte(`{"ok":true,"access_token":"zzz-secret"}`))
	}))
	defer app.Close()

	client := &http.Client{Transport: c.Transport(nil)}
	body := `{"user":"ali","password":"hunter2"}`
	req, _ := http.NewRequest("POST", app.URL+"/login?token=abc&x=1", strings.NewReader(body))
	req.Header.Set("Authorization", "Bearer abcdef123456")
	req.Header.Set("Content-Type", "application/json")
	res, err := client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	got, _ := io.ReadAll(res.Body)
	res.Body.Close()
	if gotBody != body || gotAuth != "Bearer abcdef123456" || gotURL != "/login?token=abc&x=1" {
		t.Errorf("the server saw a changed request: %q %q %q", gotBody, gotAuth, gotURL)
	}
	if string(got) != `{"ok":true,"access_token":"zzz-secret"}` {
		t.Errorf("the app saw a changed response: %q", got)
	}

	f.wait(t, "done row", func(m map[string]any) bool {
		d := broadcastOf(m, "network")
		return d != nil && d["data"].(map[string]any)["readyState"] == float64(4)
	})
	f.mu.Lock()
	var states []float64
	var id string
	for _, m := range f.frames {
		if d := broadcastOf(m, "network"); d != nil {
			row := d["data"].(map[string]any)
			states = append(states, row["readyState"].(float64))
			if id == "" {
				id = row["id"].(string)
			} else if row["id"] != id {
				t.Error("rows of one call must share the id")
			}
		}
	}
	f.mu.Unlock()
	if len(states) != 3 || states[0] != 1 || states[1] != 2 || states[2] != 4 {
		t.Errorf("states %v", states)
	}
	all := f.framesJSON()
	for _, secret := range []string{"hunter2", "abcdef123456", "zzz-secret", "token=abc", "sid=1"} {
		if strings.Contains(all, secret) {
			t.Errorf("%q leaked", secret)
		}
	}
	if !strings.Contains(all, `"url":"`+app.URL+`/login?token=%3Credacted%3E&x=1"`) {
		t.Errorf("url row: %s", all)
	}

	// A failed call is a row with status 0, and the error is still returned.
	app.Close()
	if _, err := client.Get(app.URL + "/down"); err == nil {
		t.Fatal("expected an error")
	}
	f.wait(t, "failed row", func(m map[string]any) bool {
		d := broadcastOf(m, "network")
		if d == nil {
			return false
		}
		row := d["data"].(map[string]any)
		return row["status"] == float64(0) && row["readyState"] == float64(4) && row["responseReason"] != nil
	})
}

func TestTransportDisabledIsPlain(t *testing.T) {
	app := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { _, _ = w.Write([]byte("hi")) }))
	defer app.Close()
	client := &http.Client{Transport: NewTransport(nil)}
	res, err := client.Get(app.URL)
	if err != nil {
		t.Fatal(err)
	}
	b, _ := io.ReadAll(res.Body)
	res.Body.Close()
	if string(b) != "hi" {
		t.Errorf("%q", b)
	}
	if _, ok := res.Body.(*watchedBody); ok {
		t.Error("a disabled transport must not wrap the body")
	}
}

func TestBigAndBinaryBodies(t *testing.T) {
	f := newFakeServer(t)
	cfg := f.config()
	cfg.MaxBodyBytes = 1000
	c := New(cfg)
	c.Start()
	defer c.Stop()
	<-f.conns
	f.wait(t, "room info", func(m map[string]any) bool { return m["type"] == "updateRoomInfo" })
	app := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/bin" {
			w.Header().Set("Content-Type", "image/png")
			_, _ = w.Write([]byte{0x89, 'P', 'N', 'G', 0, 1, 2})
			return
		}
		w.Header().Set("Content-Type", "text/plain")
		_, _ = w.Write([]byte(strings.Repeat("a", 5000)))
	}))
	defer app.Close()
	client := &http.Client{Transport: c.Transport(nil)}
	for _, p := range []string{"/big", "/bin"} {
		res, err := client.Get(app.URL + p)
		if err != nil {
			t.Fatal(err)
		}
		b, _ := io.ReadAll(res.Body)
		res.Body.Close()
		if p == "/big" && len(b) != 5000 {
			t.Errorf("the app got %d bytes", len(b))
		}
	}
	f.wait(t, "binary row", func(m map[string]any) bool { return strings.Contains(toJSON(m), "(binary, 7 B)") })
	row := f.wait(t, "cut row", func(m map[string]any) bool { return strings.Contains(toJSON(m), "responseTruncated\":{") })
	if !strings.Contains(toJSON(row), `"kept":1000`) || !strings.Contains(toJSON(row), `"total":5000`) {
		t.Errorf("cut %s", toJSON(row))
	}
}

func TestHeartbeatPingAfterSilence(t *testing.T) {
	if testing.Short() {
		t.Skip("waits 5 s")
	}
	f := newFakeServer(t)
	c := New(f.config())
	c.Start()
	defer c.Stop()
	<-f.conns
	f.wait(t, "room info", func(m map[string]any) bool { return m["type"] == "updateRoomInfo" })
	start := time.Now()
	m := f.wait(t, "ping", func(m map[string]any) bool { return m["type"] == "ping" })
	if m["content"] != nil {
		t.Errorf("ping content %v", m["content"])
	}
	if d := time.Since(start); d < 3*time.Second {
		t.Errorf("ping after only %v", d)
	}
}
