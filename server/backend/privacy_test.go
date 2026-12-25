package main

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"

	"github.com/HuolalaTech/page-spy-api/config"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

type reply struct {
	Code    string            `json:"code"`
	Success bool              `json:"success"`
	Data    privacyPolicyView `json:"data"`
}

func withPassword() *config.Config {
	return &config.Config{AuthConfig: &config.AuthConfig{Password: "test-only", JwtSecret: "test-only-secret"}}
}

func newServer(cfg *config.Config, path string) *echo.Echo {
	e := echo.New()
	dir := filepath.Dir(path)
	registerPrivacyPolicyWithStore(e, cfg, newSettingsStore(
		filepath.Join(dir, "settings.json"), filepath.Join(dir, "settings-history.json"), path))
	return e
}

func policyPath(t *testing.T) string {
	return filepath.Join(t.TempDir(), "data", "privacy-policy.json")
}

func token(t *testing.T, cfg *config.Config) string {
	value, _, err := selfMiddleware.GenerateToken(cfg)
	if err != nil {
		t.Fatal(err)
	}
	return value
}

func call(t *testing.T, e *echo.Echo, method, auth, body string) (int, reply) {
	req := httptest.NewRequest(method, privacyPolicyRoute, strings.NewReader(body))
	if auth != "" {
		req.Header.Set("Authorization", auth)
	}
	rec := httptest.NewRecorder()
	e.ServeHTTP(rec, req)
	var out reply
	if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
		t.Errorf("bad response %q: %v", rec.Body.String(), err)
	}
	return rec.Code, out
}

func body(version int) string {
	return fmt.Sprintf(`{"version":%d,"headers":["x-foo","X-Foo"],"keys":["iban"],"patterns":["phone","phone"],"maxBodyBytes":500000}`, version)
}

func TestNeverSaved(t *testing.T) {
	for _, editable := range []bool{false, true} {
		cfg := &config.Config{}
		if editable {
			cfg = withPassword()
		}
		req := httptest.NewRequest(http.MethodGet, privacyPolicyRoute, nil)
		rec := httptest.NewRecorder()
		newServer(cfg, policyPath(t)).ServeHTTP(rec, req)
		want := fmt.Sprintf(`"data":{"version":0,"headers":[],"keys":[],"patterns":[],"maxBodyBytes":null,"editable":%t}`, editable)
		if rec.Code != 200 || !strings.Contains(rec.Body.String(), want) {
			t.Fatalf("got %d %s", rec.Code, rec.Body.String())
		}
	}
}

func TestPutNeedsPasswordAndToken(t *testing.T) {
	cases := []struct {
		name, auth, code string
		cfg              *config.Config
		status           int
	}{
		{"no password", "", "PASSWORD_REQUIRED", &config.Config{}, 403},
		{"no password, any token", "Bearer whatever", "PASSWORD_REQUIRED", &config.Config{}, 403},
		{"empty password", "", "PASSWORD_REQUIRED", &config.Config{AuthConfig: &config.AuthConfig{}}, 403},
		{"missing", "", "MISSING_TOKEN", withPassword(), 401},
		{"wrong", "Bearer wrong", "EXPIRED_OR_INVALID_TOKEN", withPassword(), 401},
		{"wrong format", "Basic abc", "INVALID_TOKEN_FORMAT", withPassword(), 401},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			path := policyPath(t)
			status, out := call(t, newServer(tc.cfg, path), http.MethodPut, tc.auth, body(0))
			if status != tc.status || out.Code != tc.code || out.Success {
				t.Fatalf("got %d %+v", status, out)
			}
			if _, err := os.Stat(path); !os.IsNotExist(err) {
				t.Fatal("a refused PUT wrote the file")
			}
		})
	}
}

func TestSaveConflictAndRestart(t *testing.T) {
	cfg, path := withPassword(), policyPath(t)
	auth := "Bearer " + token(t, cfg)
	e := newServer(cfg, path)

	status, out := call(t, e, http.MethodPut, auth, body(0))
	if status != 200 || out.Data.Version != 1 || len(out.Data.Headers) != 1 || len(out.Data.Patterns) != 1 {
		t.Fatalf("save: %d %+v", status, out)
	}
	for _, stale := range []int{0, 2} {
		status, out = call(t, e, http.MethodPut, auth, body(stale))
		if status != 409 || out.Code != "VERSION_CONFLICT" {
			t.Fatalf("conflict: %d %+v", status, out)
		}
	}

	// A new server on the same file, as after a restart.
	status, out = call(t, newServer(cfg, path), http.MethodGet, "", "")
	if status != 200 || out.Data.Version != 1 || out.Data.Keys[0] != "iban" || *out.Data.MaxBodyBytes != 500000 {
		t.Fatalf("after restart: %d %+v", status, out)
	}

	status, out = call(t, e, http.MethodPut, auth, `{"version":1,"headers":[],"keys":[],"patterns":[],"maxBodyBytes":null,"editable":false}`)
	if status != 200 || out.Data.Version != 2 || out.Data.MaxBodyBytes != nil || !out.Data.Editable {
		t.Fatalf("clear: %d %+v", status, out)
	}
	left, _ := filepath.Glob(filepath.Join(filepath.Dir(path), "*.tmp"))
	if len(left) != 0 {
		t.Fatalf("temp files left: %v", left)
	}
}

func TestInvalidInput(t *testing.T) {
	cfg, path := withPassword(), policyPath(t)
	auth := "Bearer " + token(t, cfg)
	e := newServer(cfg, path)

	names := make([]string, 101)
	for i := range names {
		names[i] = fmt.Sprintf(`"n%d"`, i)
	}
	full := func(headers, keys, patterns, max string) string {
		return fmt.Sprintf(`{"version":0,"headers":%s,"keys":%s,"patterns":%s,"maxBodyBytes":%s}`, headers, keys, patterns, max)
	}
	cases := map[string]string{
		"empty body":       ``,
		"not json":         `{`,
		"null":             `null`,
		"trailing":         body(0) + `x`,
		"missing list":     `{"version":0,"headers":[],"keys":[]}`,
		"null list":        full("null", "[]", "[]", "null"),
		"missing version":  `{"headers":[],"keys":[],"patterns":[]}`,
		"empty name":       full(`[""]`, "[]", "[]", "null"),
		"space in name":    full("[]", `["a b"]`, "[]", "null"),
		"newline in name":  full(`["a\n"]`, "[]", "[]", "null"),
		"long name":        full(`["`+strings.Repeat("a", 65)+`"]`, "[]", "[]", "null"),
		"101 names":        full("["+strings.Join(names, ",")+"]", "[]", "[]", "null"),
		"unknown pattern":  full("[]", "[]", `["nope"]`, "null"),
		"negative size":    full("[]", "[]", "[]", "-1"),
		"too large size":   full("[]", "[]", "[]", "2097153"),
		"fractional size":  full("[]", "[]", "[]", "1.5"),
		"oversize request": body(0) + strings.Repeat(" ", maxPolicyRequestBytes),
	}
	for name, raw := range cases {
		status, out := call(t, e, http.MethodPut, auth, raw)
		if status != 400 || out.Code != "INVALID_POLICY" {
			t.Errorf("%s: %d %+v", name, status, out)
		}
	}
	if _, err := os.Stat(path); !os.IsNotExist(err) {
		t.Fatal("invalid input wrote the file")
	}

	// The limits themselves are allowed.
	ok := full("["+strings.Join(names[:100], ",")+"]", `["`+strings.Repeat("a", 64)+`"]`, "[]", "2097152")
	if status, out := call(t, e, http.MethodPut, auth, ok); status != 200 {
		t.Fatalf("limits: %d %+v", status, out)
	}
}

func TestBrokenFile(t *testing.T) {
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	for _, content := range []string{``, `{"version":`, `{}`, `null`, `{"version":0,"headers":[],"keys":[],"patterns":[]}`} {
		path := filepath.Join(t.TempDir(), "privacy-policy.json")
		if err := os.WriteFile(path, []byte(content), 0o600); err != nil {
			t.Fatal(err)
		}
		e := newServer(cfg, path)
		for _, method := range []string{http.MethodGet, http.MethodPut} {
			status, out := call(t, e, method, auth, body(0))
			if status != 500 || out.Success {
				t.Errorf("%q %s: %d %+v", content, method, status, out)
			}
		}
		if after, _ := os.ReadFile(path); string(after) != content {
			t.Errorf("%q was overwritten", content)
		}
	}
}

func TestConcurrentSaves(t *testing.T) {
	cfg, path := withPassword(), policyPath(t)
	auth := "Bearer " + token(t, cfg)
	e := newServer(cfg, path)

	const writers = 30
	statuses := make(chan int, writers)
	var wg sync.WaitGroup
	for i := 0; i < writers; i++ {
		wg.Add(2)
		go func() {
			defer wg.Done()
			status, _ := call(t, e, http.MethodPut, auth, body(0))
			statuses <- status
		}()
		go func() {
			defer wg.Done()
			if status, _ := call(t, e, http.MethodGet, "", ""); status != 200 {
				t.Errorf("GET during saves: %d", status)
			}
		}()
	}
	wg.Wait()
	close(statuses)

	count := map[int]int{}
	for status := range statuses {
		count[status]++
	}
	if count[200] != 1 || count[409] != writers-1 {
		t.Fatalf("want one save, got %v", count)
	}
}
