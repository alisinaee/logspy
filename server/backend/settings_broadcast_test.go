package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/HuolalaTech/page-spy-api/api/event"
	"github.com/HuolalaTech/page-spy-api/api/room"
	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/HuolalaTech/page-spy-api/rpc"
	"github.com/HuolalaTech/page-spy-api/serve/socket"
	"github.com/gorilla/websocket"
	"github.com/labstack/echo/v4"
)

type fakeHub struct {
	groups []string
	sent   chan string
	fault  func(group string)
}

func (h *fakeHub) Rooms(context.Context) ([]*room.Info, error) {
	var out []*room.Info
	for _, g := range h.groups {
		out = append(out, &room.Info{
			BasicInfo: room.BasicInfo{Group: g},
			Address:   &event.Address{ID: g + ".local", MachineID: "local"},
		})
	}
	return out, nil
}

func (h *fakeHub) Send(_ context.Context, info *room.Info, data json.RawMessage) error {
	if h.fault != nil {
		h.fault(info.Group)
	}
	h.sent <- info.Group + " " + string(data)
	return nil
}

func (h *fakeHub) take(t *testing.T, n int) string {
	t.Helper()
	got := []string{}
	for len(got) < n {
		select {
		case s := <-h.sent:
			got = append(got, s)
		case <-time.After(2 * time.Second):
			t.Fatalf("waited for %d messages, got %v", n, got)
		}
	}
	select {
	case s := <-h.sent:
		t.Fatalf("one message too many: %s after %v", s, got)
	case <-time.After(50 * time.Millisecond):
	}
	sort.Strings(got)
	return strings.Join(got, "\n")
}

func TestSettingsSavesAreBroadcast(t *testing.T) {
	useStringKeys(t, nil)
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	p := tempSettingsPaths(t)
	store := newSettingsStore(p.settings, p.history, p.privacy)
	hub := &fakeHub{groups: []string{"a", "b"}, sent: make(chan string, 20)}
	store.hub = hub
	e := echo.New()
	registerSettings(e, cfg, store)
	registerPrivacyPolicyWithStore(e, cfg, store)

	save := func(body string) {
		t.Helper()
		status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(body))
		if status != 200 {
			t.Fatalf("save: %d %+v", status, out)
		}
	}
	msg := func(group string, version string) string {
		return group + ` {"type":"settings","data":{"version":` + version + `}}`
	}
	expect := func(want ...string) {
		t.Helper()
		if got := hub.take(t, len(want)); got != strings.Join(want, "\n") {
			t.Errorf("sent:\n%s\nwant:\n%s", got, strings.Join(want, "\n"))
		}
	}

	save(`{"version":0,"settings":{"capture":{"print":false}}}`)
	expect(msg("a", "1"), msg("b", "1"))
	save(`{"version":1,"settings":{"capture":{"print":false}},"projects":{"b":{"capture":{"routes":false}}}}`)
	expect(msg("b", "2"))
	save(`{"version":2,"settings":{"capture":{"print":false}}}`) // b's override removed
	expect(msg("b", "3"))

	if status, _, _ := callSettings(t, e, http.MethodPost, settingsRollbackRoute, auth, `{"version":3,"targetVersion":2}`); status != 200 {
		t.Fatalf("rollback: %d", status)
	}
	expect(msg("b", "4"))
	if status, _ := call(t, e, http.MethodPut, auth, `{"version":4,"headers":["x-a"],"keys":[],"patterns":[]}`); status != 200 {
		t.Fatalf("privacy PUT: %d", status)
	}
	expect(msg("a", "5"), msg("b", "5"))

	// A refused save tells nobody.
	callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(`{"version":1,"settings":{}}`))
	expect()

	// A room that panics does not stop the others, and a stuck one never holds
	// back the save.
	release := make(chan struct{})
	defer close(release)
	hub.fault = func(group string) {
		if group == "a" {
			panic("broken room")
		}
	}
	save(`{"version":5,"settings":{}}`)
	expect(msg("b", "6"))
	hub.fault = func(string) { <-release }
	done := make(chan struct{})
	go func() {
		defer close(done)
		callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(`{"version":6,"settings":{"capture":{"print":true}}}`))
	}()
	select {
	case <-done:
	case <-time.After(2 * time.Second):
		t.Fatal("the save waited for the broadcast")
	}
}

// The real room server: a device in a room receives the frame.
func TestSettingsBroadcastReachesADevice(t *testing.T) {
	cfg := &config.Config{}
	addresses, err := rpc.NewAddressManager(cfg)
	if err != nil {
		t.Fatal(err)
	}
	rpcs := rpc.NewRpcManager(addresses)
	rooms, err := socket.NewManager(cfg, rpcs, addresses)
	if err != nil {
		t.Fatal(err)
	}
	ws := socket.NewWebSocket(rooms)
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/create" {
			ws.CreateRoom(w, r)
			return
		}
		ws.JoinRoom(w, r)
	}))
	defer server.Close()
	time.Sleep(200 * time.Millisecond) // the RPC server starts in the background

	res, err := http.Post(server.URL+"/create?name=device&group=a", "application/json", nil)
	if err != nil {
		t.Fatal(err)
	}
	var created struct {
		Data struct {
			Address string `json:"address"`
		} `json:"data"`
	}
	if err := json.NewDecoder(res.Body).Decode(&created); err != nil || created.Data.Address == "" {
		t.Fatalf("create room: %v", err)
	}
	res.Body.Close()
	conn, _, err := websocket.DefaultDialer.Dial(
		"ws"+strings.TrimPrefix(server.URL, "http")+"/join?userId=Client&address="+created.Data.Address, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
	next := func(kind string) string {
		t.Helper()
		for {
			_, raw, err := conn.ReadMessage()
			if err != nil {
				t.Fatalf("waiting for %s: %v", kind, err)
			}
			if strings.Contains(string(raw), `"type":"`+kind+`"`) {
				return string(raw)
			}
		}
	}
	next("connect")

	broadcastSettings(roomHub{rooms, rpcs}, 7, nil)
	frame := next("broadcast")
	t.Logf("FRAME %s", frame)
	if !strings.Contains(frame, `"data":{"type":"settings","data":{"version":7}}`) {
		t.Errorf("frame %s", frame)
	}
}
