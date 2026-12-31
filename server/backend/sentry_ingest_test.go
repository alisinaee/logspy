package main

import (
	"bytes"
	"compress/gzip"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
	"time"

	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

func newSentryTestServer(t *testing.T, ingest ingestAuth) (*echo.Echo, *reportStore, *webhookManager, string) {
	t.Helper()
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	e := echo.New()
	e.Use(selfMiddleware.CORS(cfg))
	p := tempSettingsPaths(t)
	settings := newSettingsStore(p.settings, p.history, p.privacy)
	registerSettings(e, cfg, settings)
	store := newReportStore(filepath.Join(t.TempDir(), "data", "reports.db"), 30)
	t.Cleanup(store.close)
	webhooks := newWebhookManager(filepath.Join(t.TempDir(), "webhooks.json"))
	registerReportsWithDeps(e, cfg, settings, store, ingest, proxyTrust{}, webhooks)
	registerSentryIngest(e, settings, store, ingest, proxyTrust{}, webhooks, nil)

	status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(reportsOnBody))
	if status != http.StatusOK {
		t.Fatalf("enable reports failed: %d %s", status, out.Message)
	}
	return e, store, webhooks, auth
}

func TestSentryIngestStoreAndGzip(t *testing.T) {
	e, store, _, _ := newSentryTestServer(t, ingestAuth{})
	store.now = func() time.Time { return time.Unix(1700000100, 0) }
	payload := `{
		"event_id": "abc123def456",
		"timestamp": 1700000000.5,
		"level": "error",
		"release": "2.4.1",
		"environment": "production",
		"transaction": "/checkout",
		"user": {"id": "usr-42", "email": "alice@example.com"},
		"tags": {"env": "prod", "region": "eu"},
		"contexts": {
			"app": {"app_name": "Shop", "app_build": 88},
			"os": {"name": "iOS", "version": "18.1"},
			"device": {"model": "iPhone 15"}
		},
		"exception": {
			"values": [{
				"type": "StateError",
				"value": "Cart is empty",
				"stacktrace": {
					"frames": [
						{"function": "main", "filename": "dart:core/async.dart", "lineno": 1, "in_app": false},
						{"function": "CartStore.checkout", "filename": "package:shop/cart.dart", "lineno": 42, "colno": 7, "in_app": true}
					]
				}
			}]
		},
		"breadcrumbs": {
			"values": [
				{"category": "navigation", "message": "push /checkout", "level": "info"}
			]
		}
	}`
	var buf bytes.Buffer
	gz := gzip.NewWriter(&buf)
	_, _ = gz.Write([]byte(payload))
	_ = gz.Close()

	req := httptest.NewRequest(http.MethodPost, "/api/shop/store/", &buf)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Content-Encoding", "gzip")
	rec := httptest.NewRecorder()
	e.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200, got %d: %s", rec.Code, rec.Body.String())
	}
	var resp struct {
		ID string `json:"id"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &resp); err != nil || resp.ID != "abc123def456" {
		t.Fatalf("unexpected response: %s", rec.Body.String())
	}

	// Verify issue is stored with reversed stack frames, tags, and breadcrumbs.
	f, _ := reportFilterFrom(map[string][]string{"project": {"shop"}, "range": {"24h"}}, store.now())
	list, err := store.list(f)
	if err != nil || list.Total != 1 {
		t.Fatalf("expected 1 issue, got total=%d err=%v", list.Total, err)
	}
	detail, err := store.detail(list.Items[0].ID, f)
	if err != nil {
		t.Fatalf("detail failed: %v", err)
	}
	var ev reportEvent
	_ = json.Unmarshal(detail.Latest, &ev)
	if !strings.HasPrefix(ev.Stack, "#0      CartStore.checkout (package:shop/cart.dart:42:7)") {
		t.Fatalf("expected newest app frame first, got: %s", ev.Stack)
	}
	if detail.Tags["env"][0].Name != "prod" {
		t.Fatalf("expected env=prod tag, got %+v", detail.Tags)
	}
	if len(ev.Crumbs) != 1 || ev.Crumbs[0].Kind != "route" {
		t.Fatalf("expected route crumb, got %+v", ev.Crumbs)
	}
}

func TestSentryIngestEnvelopeAndAuth(t *testing.T) {
	ingest := parseIngestAuth("", "shop=secret-key")
	e, store, _, _ := newSentryTestServer(t, ingest)
	now := time.Now().Unix()

	eventJSON, _ := json.Marshal(map[string]any{
		"event_id":  "env001",
		"timestamp": now,
		"level":     "error",
		"release":   "3.0.0",
		"message":   "Envelope boom",
	})
	envBody := `{"event_id":"env001","sent_at":"2026-01-01T00:00:00Z"}` + "\n" +
		`{"type":"session"}` + "\n" +
		`{"status":"ok"}` + "\n" +
		`{"type":"event","length":` + itoa(len(eventJSON)) + `}` + "\n" +
		string(eventJSON) + "\n" +
		`{"type":"client_report"}` + "\n" +
		`{"discarded_events":[]}` + "\n"

	// Unauthorized without key
	req := httptest.NewRequest(http.MethodPost, "/api/shop/envelope/", strings.NewReader(envBody))
	rec := httptest.NewRecorder()
	e.ServeHTTP(rec, req)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("expected 401 without key, got %d", rec.Code)
	}

	// Authorized with X-Sentry-Auth
	req = httptest.NewRequest(http.MethodPost, "/api/shop/envelope/", strings.NewReader(envBody))
	req.Header.Set("X-Sentry-Auth", "Sentry sentry_version=7, sentry_key=secret-key, sentry_client=sentry.dart/8.0")
	rec = httptest.NewRecorder()
	e.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 with key, got %d: %s", rec.Code, rec.Body.String())
	}

	f, _ := reportFilterFrom(map[string][]string{"project": {"shop"}, "range": {"24h"}}, store.now())
	list, err := store.list(f)
	if err != nil || list.Total != 1 || list.Items[0].LastVersion != "3.0.0" {
		t.Fatalf("expected envelope issue stored, got %+v err=%v", list, err)
	}
}

func itoa(n int) string {
	b, _ := json.Marshal(n)
	return string(b)
}

func TestSentryStackOnlyNamesDartFrameworkFrames(t *testing.T) {
	no := false
	yes := true
	stack := formatSentryStack([]sentryException{{
		Type: "E", Value: "v",
		Stacktrace: &struct {
			Frames []sentryFrame `json:"frames"`
		}{Frames: []sentryFrame{
			{Function: "py", Filename: "urllib3/connectionpool.py", LineNo: 700, InApp: &no},
			{Function: "js", Filename: "node_modules/x/index.js", LineNo: 3, InApp: &no},
			{Function: "fw", Filename: "package:flutter/src/a.dart", LineNo: 1, InApp: &no},
			{Function: "bare", Filename: "widgets/framework.dart", LineNo: 9, InApp: &no},
			{Function: "mine", Filename: "package:shop/cart.dart", LineNo: 42, InApp: &yes},
		}},
	}})
	for _, want := range []string{
		"(urllib3/connectionpool.py:700)",
		"(node_modules/x/index.js:3)",
		"(package:flutter/src/a.dart:1)",
		"(package:flutter/widgets/framework.dart:9)",
		"(package:shop/cart.dart:42)",
	} {
		if !strings.Contains(stack, want) {
			t.Errorf("stack lacks %q:\n%s", want, stack)
		}
	}
	if strings.Contains(stack, "package:flutter/package:") || strings.Contains(stack, "package:flutter/urllib3") {
		t.Errorf("frames were prefixed wrongly:\n%s", stack)
	}
}

func TestSentryEventKeepsBreadcrumbArrayAndNumericUserID(t *testing.T) {
	cases := map[string]string{
		"array": `{"event_id":"a1","user":{"id":4242},"breadcrumbs":[{"category":"navigation","message":"push /a"}],
			"exception":{"values":[{"type":"E","value":"v"}]}}`,
		"values": `{"event_id":"a2","user":{"id":"4242"},"breadcrumbs":{"values":[{"category":"navigation","message":"push /a"}]},
			"exception":{"values":[{"type":"E","value":"v"}]}}`,
	}
	for name, raw := range cases {
		ev, _, ok := sentryToStoredEvent("shop", []byte(raw), 1700000000000)
		if !ok {
			t.Fatalf("%s: event dropped", name)
		}
		if ev.User != "4242" {
			t.Errorf("%s: user = %q, want 4242", name, ev.User)
		}
		if len(ev.Crumbs) != 1 {
			t.Errorf("%s: crumbs = %d, want 1", name, len(ev.Crumbs))
		}
	}
	// A broken crumb list must not cost the event.
	ev, _, ok := sentryToStoredEvent("shop", []byte(`{"event_id":"a3","breadcrumbs":"nope","exception":{"values":[{"type":"E","value":"v"}]}}`), 1700000000000)
	if !ok || len(ev.Crumbs) != 0 {
		t.Fatalf("broken crumbs: ok=%v crumbs=%d", ok, len(ev.Crumbs))
	}
}

func TestSentryStoreRejectsMalformedJSON(t *testing.T) {
	e, store, _, _ := newSentryTestServer(t, ingestAuth{})
	req := httptest.NewRequest(http.MethodPost, "/api/shop/store/", strings.NewReader(`{"event_id": `))
	rec := httptest.NewRecorder()
	e.ServeHTTP(rec, req)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for malformed JSON, got %d: %s", rec.Code, rec.Body.String())
	}
	f, _ := reportFilterFrom(map[string][]string{"project": {"shop"}, "range": {"24h"}}, store.now())
	if list, err := store.list(f); err != nil || list.Total != 0 {
		t.Fatalf("nothing should be stored, got %+v err=%v", list, err)
	}
}

func TestExtractSentryKeyWithAndWithoutScheme(t *testing.T) {
	for header, want := range map[string]string{
		"Sentry sentry_version=7, sentry_key=abc123, sentry_client=x/1": "abc123",
		"sentry sentry_key=abc123":                                      "abc123",
		"sentry_key=abc123, sentry_version=7":                           "abc123",
		"sentry_version=7,sentry_key=abc123":                            "abc123",
	} {
		req := httptest.NewRequest(http.MethodPost, "/api/shop/store/", nil)
		req.Header.Set("X-Sentry-Auth", header)
		if got := extractSentryKey(req); got != want {
			t.Errorf("%q: key = %q, want %q", header, got, want)
		}
	}
}
