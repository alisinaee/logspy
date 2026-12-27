package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/HuolalaTech/page-spy-api/container"
	"github.com/HuolalaTech/page-spy-api/proxy"
	"github.com/HuolalaTech/page-spy-api/room"
	"github.com/HuolalaTech/page-spy-api/rpc"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/HuolalaTech/page-spy-api/serve/route"
	"github.com/HuolalaTech/page-spy-api/serve/socket"
	"github.com/labstack/echo/v4"
)

// upstreamDeps holds the parts of the upstream server. They are built once,
// because building them takes a network port for the life of the process.
var upstreamDeps struct {
	once    sync.Once
	err     error
	socket  *socket.WebSocket
	core    *route.CoreApi
	proxies *proxy.ProxyManager
	rooms   *room.RemoteRpcRoomManager
	rpcs    *rpc.RpcManager
}

// newTokenTestServer builds the server the way main does, in an empty folder.
func newTokenTestServer(t *testing.T, password string) (*echo.Echo, *config.Config) {
	t.Helper()
	old, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	if err := os.Chdir(t.TempDir()); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chdir(old) })

	d := &upstreamDeps
	d.once.Do(func() {
		ctn, err := container.InitContainer()
		if err == nil {
			err = ctn.Invoke(func(s *socket.WebSocket, c *route.CoreApi, p *proxy.ProxyManager,
				r *room.RemoteRpcRoomManager, m *rpc.RpcManager) {
				d.socket, d.core, d.proxies, d.rooms, d.rpcs = s, c, p, r, m
			})
		}
		d.err = err
	})
	if d.err != nil {
		t.Fatal(d.err)
	}

	cfg := &config.Config{AuthConfig: &config.AuthConfig{Password: password, TokenExpiration: 1}}
	e := route.NewEcho(d.socket, d.core, cfg, d.proxies, &config.StaticConfig{DirName: "dist", Files: publicContent})
	setupServer(e, cfg, d.rooms, d.rpcs)
	return e, cfg
}

func send(e *echo.Echo, method, path, bearer, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if bearer != "" {
		req.Header.Set("Authorization", "Bearer "+bearer)
	}
	rec := httptest.NewRecorder()
	e.ServeHTTP(rec, req)
	return rec
}

func login(t *testing.T, cfg *config.Config) string {
	t.Helper()
	jwt, _, err := selfMiddleware.GenerateToken(cfg)
	if err != nil {
		t.Fatal(err)
	}
	return jwt
}

func makeToken(t *testing.T, e *echo.Echo, jwt, role string, scopes ...string) (string, string) {
	t.Helper()
	body, _ := json.Marshal(map[string]any{"name": role, "role": role, "scopes": scopes})
	res := send(e, http.MethodPost, tokensRoute, jwt, string(body))
	var out struct {
		Data struct {
			Token string `json:"token"`
			Meta  struct {
				ID string `json:"id"`
			} `json:"meta"`
		} `json:"data"`
	}
	if res.Code != 200 || json.Unmarshal(res.Body.Bytes(), &out) != nil || out.Data.Token == "" {
		t.Fatalf("create token: %d %s", res.Code, res.Body)
	}
	return out.Data.Token, out.Data.Meta.ID
}

// expect checks the status. "ok" means the request got past both auth layers.
func expect(t *testing.T, e *echo.Echo, method, path, bearer string, want int) {
	t.Helper()
	res := send(e, method, path, bearer, "{}")
	got := res.Code
	if want == 0 {
		if got == 401 || got == 403 {
			t.Errorf("%s %s: refused with %d %s", method, path, got, res.Body)
		}
		return
	}
	if got != want {
		t.Errorf("%s %s: got %d, want %d: %s", method, path, got, want, res.Body)
	}
}

const ok = 0

func TestTokenScopes(t *testing.T) {
	e, cfg := newTokenTestServer(t, "pw")
	// Before anyone logged in: the made JWT must already pass the upstream Auth.
	jwtless := newRBACStore(tokensFile, auditFile)
	_, early, err := jwtless.createToken("early", "viewer", nil, 0)
	if err != nil {
		t.Fatal(err)
	}
	expect(t, e, "GET", "/api/v1/room/list", early, 200)

	// The server's store is already loaded, so make the others over HTTP.
	jwt := login(t, cfg)
	read, _ := makeToken(t, e, jwt, "developer", "read")
	symbols, _ := makeToken(t, e, jwt, "developer", "symbols")
	control, _ := makeToken(t, e, jwt, "developer", "control")
	admin, _ := makeToken(t, e, jwt, "admin", "admin")
	viewer, _ := makeToken(t, e, jwt, "viewer", "read", "control", "symbols", "admin")
	devAdmin, _ := makeToken(t, e, jwt, "developer", "admin")

	for _, p := range []string{"/api/v1/room/list", "/api/v1/auth/status", "/api/v1/reports/issues", "/api/v1/settings", "/api/v1/symbols"} {
		expect(t, e, "GET", p, read, 200)
		expect(t, e, "GET", p, admin, 200)
		expect(t, e, "GET", p, viewer, 200)
		expect(t, e, "GET", p, devAdmin, 403)
	}
	expect(t, e, "GET", "/api/v1/symbols", symbols, 200)
	expect(t, e, "GET", "/api/v1/room/list", symbols, 403)

	writes := []struct {
		method, path string
		allowed      string
	}{
		{"POST", "/api/v1/symbols", "symbols"},
		{"DELETE", "/api/v1/symbols/p/1/web", "symbols"},
		{"POST", "/api/v1/reports/issues/status", "control"},
		{"POST", "/api/v1/reports/issues/merge", "control"},
		{"POST", "/api/v1/reports/issues/x/notes", "control"},
		{"PUT", "/api/v1/reports/issues/x/meta", "control"},
		{"POST", "/api/v1/reports/issues/x/screenshots", "control"},
		{"DELETE", "/api/v1/reports/issues", "admin"},
		{"DELETE", "/api/v1/log/delete", "admin"},
		{"DELETE", "/api/v1/logGroup/delete", "admin"},
		{"POST", "/api/v1/recordings/prune", "admin"},
		{"PUT", "/api/v1/settings", "admin"},
		{"POST", "/api/v1/settings/rollback", "admin"},
		{"PUT", "/api/v1/privacy-policy", "admin"},
		{"GET", "/api/v1/webhooks", "admin"},
		{"GET", "/api/v1/webhooks/deliveries", "admin"},
		{"POST", "/api/v1/webhooks", "admin"},
		{"POST", "/api/v1/webhooks/x/test", "admin"},
		{"GET", "/api/v1/audit", "admin"},
		{"GET", "/api/v1/tokens", "admin"},
	}
	tokens := map[string]string{"read": read, "symbols": symbols, "control": control}
	for _, w := range writes {
		for scope, token := range tokens {
			want := 403
			if scope == w.allowed {
				want = ok
			}
			expect(t, e, w.method, w.path, token, want)
		}
		expect(t, e, w.method, w.path, admin, ok)
		expect(t, e, w.method, w.path, viewer, 403)
		expect(t, e, w.method, w.path, devAdmin, 403)
	}

	// Tokens cannot manage tokens, and unknown paths are refused.
	expect(t, e, "POST", tokensRoute, admin, 403)
	expect(t, e, "DELETE", tokensRoute+"/x", admin, 403)
	expect(t, e, "GET", "/api/v1/nothing", admin, 403)
	expect(t, e, "GET", "/api/v1/room/list", "lspy_unknown", 401)
	expect(t, e, "GET", "/api/v1/room/list", jwt, 200)
	expect(t, e, "GET", "/api/v1/room/list", "", 401)

	// Public routes ignore a bad token.
	for _, r := range [][2]string{
		{"POST", "/api/v1/reports/events"}, {"GET", "/api/v1/privacy-policy"},
		{"GET", "/api/v1/room/check"}, {"POST", "/api/v1/auth/verify"},
		{"POST", "/api/v1/jsonLog/upload"}, {"GET", "/index.html"},
	} {
		expect(t, e, r[0], r[1], "lspy_bad", ok)
	}

	res := send(e, "GET", authWhoamiRoute, viewer, "")
	if !strings.Contains(res.Body.String(), `"actor":"viewer","multiUserEnabled":false,"role":"viewer"`) {
		t.Errorf("whoami: %s", res.Body)
	}

	// Only successful writes are audited, and the JWT is never stored.
	if res := send(e, "POST", "/api/v1/symbols", symbols, "not json"); res.Code != 400 {
		t.Fatalf("bad symbols: %d", res.Code)
	}
	send(e, "POST", "/api/v1/recordings/prune", admin, "")
	audit := send(e, "GET", auditRoute, jwt, "").Body.String()
	if !strings.Contains(audit, "token:admin") || !strings.Contains(audit, "POST /api/v1/recordings/prune") {
		t.Errorf("audit is missing the token write: %s", audit)
	}
	if strings.Contains(audit, "token:read") || strings.Contains(audit, "eyJ") {
		t.Errorf("unexpected audit content: %s", audit)
	}
}

func TestTokenRevokedAndExpired(t *testing.T) {
	e, cfg := newTokenTestServer(t, "pw")
	jwt := login(t, cfg)
	token, id := makeToken(t, e, jwt, "admin", "admin")
	expect(t, e, "GET", "/api/v1/room/list", token, 200)
	expect(t, e, "DELETE", tokensRoute+"/"+id, jwt, 200)
	expect(t, e, "GET", "/api/v1/room/list", token, 401)

	store := newRBACStore(filepath.Join(t.TempDir(), "t.json"), filepath.Join(t.TempDir(), "a.json"))
	_, old, err := store.createToken("old", "admin", []string{"read"}, 1)
	if err != nil {
		t.Fatal(err)
	}
	store.now = func() time.Time { return time.Now().Add(48 * time.Hour) }
	stub := echo.New()
	stub.Use(tokenAuth(cfg, store))
	stub.GET("/api/v1/room/list", func(c echo.Context) error { return c.NoContent(200) }, selfMiddleware.Auth(cfg))
	res := send(stub, "GET", "/api/v1/room/list", old, "")
	if res.Code != 401 || !strings.Contains(res.Body.String(), "API_TOKEN_EXPIRED") {
		t.Errorf("expired: %d %s", res.Code, res.Body)
	}
}

func TestTokenNoPasswordUnchanged(t *testing.T) {
	e, _ := newTokenTestServer(t, "")
	expect(t, e, "GET", "/api/v1/room/list", "lspy_anything", 200)
	expect(t, e, "GET", "/api/v1/room/list", "", 200)
	expect(t, e, "POST", tokensRoute, "lspy_anything", 403)
}

func TestTokenRevokeWriteFails(t *testing.T) {
	e, cfg := newTokenTestServer(t, "pw")
	jwt := login(t, cfg)
	token, id := makeToken(t, e, jwt, "developer", "read")
	// A folder where the temp file goes makes the write fail, even as root.
	if err := os.Mkdir(tokensFile+".tmp", 0o755); err != nil {
		t.Fatal(err)
	}
	expect(t, e, "DELETE", tokensRoute+"/"+id, jwt, 500)
	expect(t, e, "GET", "/api/v1/room/list", token, 200)
	if res := send(e, "POST", tokensRoute, jwt, `{"name":"n","role":"admin"}`); res.Code != 500 {
		t.Errorf("create with failing write: %d %s", res.Code, res.Body)
	}
	list := send(e, "GET", tokensRoute, jwt, "").Body.String()
	saved, err := os.ReadFile(tokensFile)
	if err != nil || !strings.Contains(string(saved), id) || strings.Count(list, `"prefix"`) != 1 {
		t.Errorf("memory and file differ: %v %s %s", err, list, saved)
	}
}

func TestTokenBrokenFile(t *testing.T) {
	e, cfg := newTokenTestServer(t, "pw")
	jwt := login(t, cfg)
	if err := os.MkdirAll("data", 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(tokensFile, []byte("[{broken"), 0o600); err != nil {
		t.Fatal(err)
	}
	expect(t, e, "GET", "/api/v1/room/list", "lspy_x", 401)
	if res := send(e, "POST", tokensRoute, jwt, `{"name":"n","role":"admin"}`); res.Code != 500 {
		t.Errorf("create: %d %s", res.Code, res.Body)
	}
	expect(t, e, "GET", tokensRoute, jwt, 500)
	expect(t, e, "DELETE", tokensRoute+"/x", jwt, 500)
	if saved, _ := os.ReadFile(tokensFile); string(saved) != "[{broken" {
		t.Errorf("file was overwritten: %s", saved)
	}
}

func TestTokenEveryRouteClassified(t *testing.T) {
	e, _ := newTokenTestServer(t, "pw")
	seen := map[string]bool{}
	for _, r := range e.Routes() {
		// Echo adds these 404 catch-alls for a group with middleware. They
		// stay out of the table, so a token gets 403.
		if r.Path == "/api/v1" || r.Path == "/api/v1/*" {
			continue
		}
		key := r.Method + " " + r.Path
		seen[key] = true
		if tokenRouteScopes[key] == "" {
			t.Errorf("route not in tokenRouteScopes: %s", key)
		}
	}
	for key := range tokenRouteScopes {
		if !seen[key] {
			t.Errorf("tokenRouteScopes has no such route: %s", key)
		}
	}
}
