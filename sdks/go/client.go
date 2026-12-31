package logspy

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"runtime"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/coder/websocket"
)

const (
	heartbeatAfter   = 5 * time.Second
	heartbeatTimeout = 10 * time.Second
	initialRetry     = 2 * time.Second
	maxRetry         = 30 * time.Second
	retryFactor      = 1.5
	outQueue         = 2048
)

type wireMessage struct {
	Role string `json:"role"`
	Type string `json:"type"`
	Data any    `json:"data"`
}

type consoleData struct {
	ID      string `json:"id"`
	LogType Level  `json:"logType"`
	Logs    []atom `json:"logs"`
	Time    int64  `json:"time"`
	URL     string `json:"url"`
}

type envelope struct {
	Type    string `json:"type"`
	Content any    `json:"content"`
}

// Client is one LOGSPY connection. A client that is disabled, or nil, does
// nothing and every method is safe to call.
type Client struct {
	cfg     Config
	enabled bool

	mu       sync.Mutex
	scrub    *scrubber
	atoms    *atomRegistry
	hist     *ringBuffer
	device   string
	clientID string
	osName   string

	running  bool
	cancel   context.CancelFunc
	conn     *session
	room     string
	paused   bool
	user     string
	traits   map[string]string
	delay    time.Duration
	out      chan []byte
	settings *http.Client
}

// session is one open socket.
type session struct {
	ws       *websocket.Conn
	ctx      context.Context
	selfConn map[string]any
	debugger map[string]any
	lastRx   atomic.Int64
	lastTx   atomic.Int64
}

// New returns a client for cfg. Nothing runs until Start, and a disabled
// config allocates nothing.
func New(cfg Config) *Client {
	c := &Client{cfg: cfg, enabled: cfg.isEnabled()}
	if !c.enabled {
		return c
	}
	osName, osVersion := platform()
	if cfg.OS != "" {
		osName = cfg.OS
	}
	if cfg.OSVersion != "" {
		osVersion = cfg.OSVersion
	}
	c.osName = osName
	c.device = deviceName(osName, osVersion)
	c.clientID = randomID()
	c.scrub = newScrubber(cfg, nil, nil)
	c.atoms = newAtomRegistry(c.scrubber)
	c.hist = newRingBuffer(historyMaxItems, historyMaxBytes)
	c.paused = cfg.Tracking == TrackingOnDemand
	c.delay = initialRetry
	return c
}

func (c *Client) scrubber() *scrubber {
	c.mu.Lock()
	defer c.mu.Unlock()
	return c.scrub
}

// IsEnabled tells whether the client records anything.
func (c *Client) IsEnabled() bool { return c != nil && c.enabled }

// DeviceName is the room name, such as `macos/15.2 logspy-go/0.1.0`.
func (c *Client) DeviceName() string {
	if !c.IsEnabled() {
		return ""
	}
	return c.device
}

// HistoryCount is the number of messages kept for a debugger that joins later.
func (c *Client) HistoryCount() int {
	if !c.IsEnabled() {
		return 0
	}
	return c.hist.count()
}

// recording is true while messages are kept: enabled and not paused.
func (c *Client) recording() bool {
	if !c.IsEnabled() {
		return false
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	return !c.paused
}

// Start connects in the background. It returns at once, and never fails: a
// server that is down is retried.
func (c *Client) Start() {
	if !c.IsEnabled() {
		return
	}
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.running {
		return
	}
	ctx, cancel := context.WithCancel(context.Background())
	c.running, c.cancel = true, cancel
	c.delay = initialRetry
	c.out = make(chan []byte, outQueue)
	c.settings = &http.Client{Timeout: 10 * time.Second}
	go c.run(ctx)
}

// Stop closes the socket and stops the retries. The history is kept.
func (c *Client) Stop() {
	if !c.IsEnabled() {
		return
	}
	c.mu.Lock()
	cancel, s := c.cancel, c.conn
	c.running, c.cancel = false, nil
	c.mu.Unlock()
	if cancel != nil {
		cancel()
	}
	if s != nil {
		_ = s.ws.Close(websocket.StatusNormalClosure, "")
	}
}

// Pause stops recording. The panel sees `tracking: off`.
func (c *Client) Pause() { c.setPaused(true) }

// Resume starts recording again.
func (c *Client) Resume() { c.setPaused(false) }

func (c *Client) setPaused(p bool) {
	if !c.IsEnabled() {
		return
	}
	c.mu.Lock()
	changed := c.paused != p
	c.paused = p
	c.mu.Unlock()
	if changed {
		c.sendRoomInfo()
	}
}

// Identify sets the user, and traits that show in the panel.
func (c *Client) Identify(user string, traits map[string]string) {
	if !c.IsEnabled() {
		return
	}
	copied := make(map[string]string, len(traits))
	for k, v := range traits {
		copied[k] = v
	}
	c.mu.Lock()
	c.user, c.traits = user, copied
	c.mu.Unlock()
	c.sendRoomInfo()
}

// Log records one console line. Each argument is one value of the line.
func (c *Client) Log(level Level, args ...any) {
	if !c.recording() {
		return
	}
	defer func() { _ = recover() }()
	parts := c.scrubber().parts(args)
	logs := make([]atom, len(parts))
	for i, p := range parts {
		logs[i] = c.atoms.toAtom(p)
	}
	c.console(level, logs, "", time.Now())
}

// Logf records one console line made with fmt.Sprintf.
func (c *Client) Logf(level Level, format string, args ...any) {
	if !c.recording() {
		return
	}
	defer func() { _ = recover() }()
	c.Log(level, fmt.Sprintf(format, args...))
}

// Route records a page change: operation is push, pop, replace or remove, and
// kind is page, dialog or sheet.
func (c *Client) Route(operation, kind, name, address string) {
	if !c.recording() {
		return
	}
	defer func() { _ = recover() }()
	s := c.scrubber()
	// Each part on its own: read as one text, a secret at the end of the
	// address would take the separators after it along.
	safe := s.text(address)
	marker := routeMarker(operation, kind, s.text(name), safe, time.Now().UnixMilli())
	c.console(LevelDebug, []atom{{ID: randomID(), Type: "string", Value: marker}}, safe, time.Now())
}

func (c *Client) console(level Level, logs []atom, route string, at time.Time) {
	defer func() { _ = recover() }()
	id := randomID()
	c.broadcast(id, wireMessage{Role: "client", Type: "console", Data: consoleData{
		ID: id, LogType: level, Logs: logs, Time: at.UnixMilli(), URL: c.scrubber().text(route),
	}})
}

// broadcast keeps a message in the history and sends it when connected.
func (c *Client) broadcast(id string, msg wireMessage) {
	defer func() { _ = recover() }()
	raw, err := json.Marshal(msg)
	if err != nil {
		return
	}
	c.hist.add(id, raw)
	c.enqueue(envelope{Type: "broadcast", Content: map[string]any{"data": json.RawMessage(raw)}})
}

// enqueue hands a frame to the writer without ever blocking the app.
func (c *Client) enqueue(frame any) {
	c.mu.Lock()
	out, connected := c.out, c.conn != nil
	c.mu.Unlock()
	if out == nil || !connected {
		return
	}
	b, err := json.Marshal(frame)
	if err != nil {
		return
	}
	select {
	case out <- b:
	default: // The history still has it.
	}
}

func (c *Client) tags() map[string]string {
	c.mu.Lock()
	defer c.mu.Unlock()
	title := c.cfg.Title
	if title == "" {
		title = c.device
	}
	tags := map[string]string{"title": title, "name": c.device, "group": c.cfg.project()}
	if !c.cfg.DisableRemoteControl {
		if c.paused {
			tags["tracking"] = "off"
		} else {
			tags["tracking"] = "on"
		}
	}
	if c.user != "" {
		tags["user"] = c.scrub.text(c.user)
	}
	if len(c.traits) > 0 {
		if b, err := json.Marshal(c.scrub.fields(c.traits)); err == nil {
			tags["traits"] = string(b)
		}
	}
	return tags
}

func (c *Client) roomInfo() envelope {
	return envelope{Type: "updateRoomInfo", Content: map[string]any{"info": map[string]any{
		"name": c.device, "group": c.cfg.project(), "tags": c.tags(),
	}}}
}

func (c *Client) sendRoomInfo() {
	defer func() { _ = recover() }()
	c.mu.Lock()
	s := c.conn
	c.mu.Unlock()
	if s != nil {
		c.write(s, c.roomInfo())
	}
}

// nextDelay is the wait after a failure: 1.5 times the last, up to 30 s.
func nextDelay(d time.Duration) time.Duration {
	next := time.Duration(float64(d) * retryFactor)
	if next > maxRetry {
		return maxRetry
	}
	return next
}

func (c *Client) run(ctx context.Context) {
	go c.refreshSettings(ctx)
	for ctx.Err() == nil {
		c.attempt(ctx)
		c.mu.Lock()
		wait := c.delay
		c.delay = nextDelay(c.delay)
		c.mu.Unlock()
		select {
		case <-ctx.Done():
			return
		case <-time.After(wait):
		}
	}
}

// attempt makes a room when there is none, and holds one socket until it ends.
func (c *Client) attempt(ctx context.Context) {
	defer func() { _ = recover() }()
	c.mu.Lock()
	room := c.room
	c.mu.Unlock()
	if room == "" {
		var err error
		if room, err = c.createRoom(ctx); err != nil || room == "" {
			return
		}
		c.mu.Lock()
		c.room = room
		c.mu.Unlock()
	}
	dialCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
	ws, _, err := websocket.Dial(dialCtx, roomJoinURL(c.cfg, room, c.clientID), nil)
	cancel()
	if err != nil {
		return // Only the socket failed: the room stays.
	}
	ws.SetReadLimit(16 << 20)
	c.serve(ctx, ws)
}

func (c *Client) createRoom(ctx context.Context) (string, error) {
	body, _ := json.Marshal(map[string]any{"useSecret": c.cfg.Secret != "", "secret": c.cfg.Secret})
	reqCtx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(reqCtx, http.MethodPost, roomCreateURL(c.cfg, c.device), bytes.NewReader(body))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")
	if c.cfg.IngestKey != "" {
		req.Header.Set("X-LogSpy-Key", c.cfg.IngestKey)
	}
	res, err := c.settings.Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	var out struct {
		Data struct {
			Address string `json:"address"`
		} `json:"data"`
	}
	if err := json.NewDecoder(io.LimitReader(res.Body, 1<<20)).Decode(&out); err != nil {
		return "", err
	}
	return out.Data.Address, nil
}

// serve reads frames until the socket ends, with the heartbeat beside it.
func (c *Client) serve(ctx context.Context, ws *websocket.Conn) {
	sctx, cancel := context.WithCancel(ctx)
	s := &session{ws: ws, ctx: sctx}
	now := time.Now().UnixNano()
	s.lastRx.Store(now)
	s.lastTx.Store(now)
	// What was queued while offline is in the history, which is flushed on request.
	for drained := false; !drained; {
		select {
		case <-c.out:
		default:
			drained = true
		}
	}
	c.mu.Lock()
	c.conn = s
	c.mu.Unlock()
	defer func() {
		cancel()
		c.mu.Lock()
		if c.conn == s {
			c.conn = nil
		}
		c.mu.Unlock()
		_ = ws.CloseNow()
	}()

	go func() { // writer
		defer func() { _ = recover() }()
		for {
			select {
			case <-sctx.Done():
				return
			case b := <-c.out:
				c.writeRaw(s, b)
			}
		}
	}()
	go func() { // heartbeat
		defer func() { _ = recover() }()
		tick := time.NewTicker(time.Second)
		defer tick.Stop()
		for {
			select {
			case <-sctx.Done():
				return
			case <-tick.C:
			}
			now := time.Now().UnixNano()
			if time.Duration(now-s.lastRx.Load()) >= heartbeatTimeout {
				_ = ws.Close(websocket.StatusGoingAway, "no frames")
				return
			}
			if time.Duration(now-max(s.lastRx.Load(), s.lastTx.Load())) >= heartbeatAfter {
				c.write(s, envelope{Type: "ping", Content: nil})
			}
		}
	}()

	for {
		_, data, err := ws.Read(sctx)
		if err != nil {
			return
		}
		s.lastRx.Store(time.Now().UnixNano())
		c.handleFrame(s, data)
	}
}

func (c *Client) write(s *session, frame any) {
	b, err := json.Marshal(frame)
	if err != nil {
		return
	}
	c.writeRaw(s, b)
}

func (c *Client) writeRaw(s *session, b []byte) {
	ctx, cancel := context.WithTimeout(s.ctx, 5*time.Second)
	defer cancel()
	if s.ws.Write(ctx, websocket.MessageText, b) == nil {
		s.lastTx.Store(time.Now().UnixNano())
	}
}

type frameIn struct {
	Type    string         `json:"type"`
	Content map[string]any `json:"content"`
}

func (c *Client) handleFrame(s *session, raw []byte) {
	defer func() { _ = recover() }()
	var f frameIn
	if json.Unmarshal(raw, &f) != nil || f.Type == "" {
		return
	}
	str := func(m map[string]any, k string) string {
		v, _ := m[k].(string)
		return v
	}
	switch f.Type {
	case "connect":
		s.selfConn, _ = f.Content["selfConnection"].(map[string]any)
		s.debugger = nil
		if list, ok := f.Content["roomConnections"].([]any); ok {
			for _, item := range list {
				if m, ok := item.(map[string]any); ok && str(m, "userId") == "Debugger" {
					s.debugger = m
				}
			}
		}
		c.mu.Lock()
		c.delay = initialRetry
		c.mu.Unlock()
		c.write(s, c.roomInfo())
		if s.debugger != nil {
			c.sendClientInfo(s)
		}
	case "join":
		if m, ok := f.Content["connection"].(map[string]any); ok && str(m, "userId") == "Debugger" {
			s.debugger = m
			c.sendClientInfo(s)
		}
	case "leave":
		if m, ok := f.Content["connection"].(map[string]any); ok && str(m, "userId") == "Debugger" {
			s.debugger = nil
		}
	case "message":
		to, _ := f.Content["to"].(map[string]any)
		if s.selfConn != nil && to != nil && str(to, "address") != "" && str(to, "address") != str(s.selfConn, "address") {
			return
		}
		from, _ := f.Content["from"].(map[string]any)
		data, _ := f.Content["data"].(map[string]any)
		if from != nil && data != nil {
			c.handleRequest(s, from, data)
		}
	case "close", "error":
		_ = s.ws.Close(websocket.StatusGoingAway, "")
	}
}

func (c *Client) sendClientInfo(s *session) {
	c.write(s, envelope{Type: "broadcast", Content: map[string]any{"data": wireMessage{
		Role: "client", Type: "client-info", Data: map[string]any{
			"sdk": SDKID, "isDevTools": false, "ua": c.device,
			"plugins": []string{"ConsolePlugin", "NetworkPlugin", "SystemPlugin"},
		},
	}}})
}

// reply sends a message to the one connection that asked.
func (c *Client) reply(s *session, to map[string]any, msg wireMessage) {
	if s.selfConn == nil {
		return
	}
	c.write(s, envelope{Type: "message", Content: map[string]any{"data": msg, "from": s.selfConn, "to": to}})
}

func (c *Client) handleRequest(s *session, from, req map[string]any) {
	kind, _ := req["type"].(string)
	data := req["data"]
	switch {
	case kind == "debugger-online":
		latest := ""
		if m, ok := data.(map[string]any); ok {
			latest, _ = m["latestId"].(string)
		}
		for _, e := range c.hist.since(latest) {
			if s.selfConn == nil {
				return
			}
			c.write(s, envelope{Type: "message", Content: map[string]any{
				"data": json.RawMessage(e.json), "from": s.selfConn, "to": from,
			}})
		}
	case kind == "refresh":
		if target, _ := data.(string); target == "system" {
			c.reply(s, from, wireMessage{Role: "client", Type: "system", Data: c.systemInfo()})
		}
	case kind == "atom-detail":
		id := ""
		switch d := data.(type) {
		case string:
			id = d
		case map[string]any:
			id, _ = d["id"].(string)
		}
		if id != "" {
			c.reply(s, from, wireMessage{Role: "client", Type: "atom-detail-" + id, Data: c.atoms.resolveDetail(id)})
		}
	case kind == "atom-getter":
		if m, ok := data.(map[string]any); ok {
			if id, _ := m["id"].(string); id != "" {
				c.reply(s, from, wireMessage{Role: "client", Type: "atom-getter-" + id, Data: atom{ID: randomID(), Type: "null"}})
			}
		}
	case kind == "debug":
		c.handleDebug(s, from, data)
	case strings.HasPrefix(kind, "atom-detail-"), strings.HasPrefix(kind, "atom-getter-"):
	}
}

func (c *Client) handleDebug(s *session, from map[string]any, data any) {
	text, _ := data.(string)
	text = strings.TrimSpace(text)
	say := func(level Level, msg string) {
		id := randomID()
		c.reply(s, from, wireMessage{Role: "client", Type: "console", Data: consoleData{
			ID: id, LogType: level, Time: time.Now().UnixMilli(),
			Logs: []atom{{ID: randomID(), Type: "string", Value: msg}},
		}})
	}
	switch {
	case text == "console.clear()" || text == "":
	case strings.HasPrefix(text, "/"):
		switch strings.Fields(text)[0] {
		case "/help":
			say(LevelInfo, "Commands: /help, /info")
		case "/info":
			say(LevelInfo, fmt.Sprintf("%s, %s, project %s", c.device, runtime.Version(), c.cfg.project()))
		default:
			say(LevelError, "Unknown command: "+c.scrubber().text(strings.Fields(text)[0]))
		}
	default:
		say(LevelWarn, "Go cannot run code sent from the panel.")
	}
}

func (c *Client) systemInfo() map[string]any {
	host := c.device
	return map[string]any{
		"system": map[string]any{
			"ua": host, "platform": c.osName,
			"details": map[string]any{
				"os":       map[string]any{"name": c.osName, "arch": runtime.GOARCH},
				"runtime":  map[string]any{"go": runtime.Version(), "cpus": runtime.NumCPU()},
				"app":      map[string]any{"project": c.cfg.project(), "sdk": SDKID, "version": Version},
				"device":   map[string]any{"name": host},
				"screen":   map[string]any{},
				"features": map[string]any{},
			},
		},
		"features": map[string]any{},
	}
}

// refreshSettings reads extra secret names from the server, when it has them.
func (c *Client) refreshSettings(ctx context.Context) {
	defer func() { _ = recover() }()
	reqCtx, cancel := context.WithTimeout(ctx, 8*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, settingsURL(c.cfg), nil)
	if err != nil {
		return
	}
	if c.cfg.IngestKey != "" {
		req.Header.Set("X-LogSpy-Key", c.cfg.IngestKey)
	}
	res, err := c.settings.Do(req)
	if err != nil {
		return
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return
	}
	var out struct {
		Data struct {
			Settings struct {
				Privacy struct {
					Headers []string `json:"headers"`
					Keys    []string `json:"keys"`
				} `json:"privacy"`
			} `json:"settings"`
		} `json:"data"`
	}
	if json.NewDecoder(io.LimitReader(res.Body, 1<<20)).Decode(&out) != nil {
		return
	}
	p := out.Data.Settings.Privacy
	if len(p.Headers) == 0 && len(p.Keys) == 0 {
		return
	}
	next := newScrubber(c.cfg, p.Headers, p.Keys)
	c.mu.Lock()
	c.scrub = next
	c.mu.Unlock()
}
