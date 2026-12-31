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

func TestVersionAwareRegressionTagsMergeReleasesAndThreshold(t *testing.T) {
	_, store, webhooks, _ := newSentryTestServer(t, ingestAuth{})
	now := time.Now().Truncate(time.Hour)
	store.now = func() time.Time { return now }

	ev1 := storedEvent{
		reportEvent: reportEvent{
			ID: "e1", Time: now.UnixMilli(), Count: 1, Kind: "error", Source: "flutter",
			Type: "StateError", Message: "boom", Stack: "#0 a (package:shop/a.dart:1:1)",
			Tags: map[string]string{"env": "prod", "tier": "pro"},
		},
		Project: "shop", App: reportApp{Version: "2.4.1"}, Device: reportDevice{ID: "d1", OS: "iOS"}, User: "alice",
	}
	ev2 := storedEvent{
		reportEvent: reportEvent{
			ID: "e2", Time: now.UnixMilli(), Count: 1, Kind: "error", Source: "flutter",
			Type: "TypeError", Message: "null ref", Stack: "#0 b (package:shop/b.dart:1:1)",
			Tags: map[string]string{"env": "staging"},
		},
		Project: "shop", App: reportApp{Version: "2.4.2"}, Device: reportDevice{ID: "d2", OS: "Android"}, User: "bob",
	}
	_, _, ids, err := store.addWithAlertsAndIDs([]storedEvent{ev1, ev2})
	if err != nil || len(ids) != 2 {
		t.Fatalf("add failed: %v ids=%v", err, ids)
	}
	id1, id2 := ids[0], ids[1]

	// Tag & user inline query filter
	f, _ := reportFilterFrom(map[string][]string{"q": {"tag:env:prod user:alice"}, "range": {"24h"}}, now)
	list, err := store.list(f)
	if err != nil || list.Total != 1 || list.Items[0].ID != id1 {
		t.Fatalf("expected tag+user filter to match id1, got %+v err=%v", list, err)
	}

	// Version-aware resolve: resolving at 2.4.1 ignores late 2.4.0/2.4.1 events, reopens on 2.4.2
	if _, err := store.setStatusWithVersion([]string{id1}, "resolved", "current"); err != nil {
		t.Fatalf("resolve failed: %v", err)
	}
	oldEv := ev1
	oldEv.ID = "e1-old"
	oldEv.App.Version = "2.4.0"
	_, alerts, _, err := store.addWithAlertsAndIDs([]storedEvent{oldEv})
	if err != nil || len(alerts) != 0 {
		t.Fatalf("older version must not regress issue, alerts=%+v err=%v", alerts, err)
	}
	newEv := ev1
	newEv.ID = "e1-new"
	newEv.App.Version = "2.4.2"
	_, alerts, _, err = store.addWithAlertsAndIDs([]storedEvent{newEv})
	if err != nil || len(alerts) != 1 || alerts[0].Event != "issue.regressed" {
		t.Fatalf("newer version must regress issue, alerts=%+v err=%v", alerts, err)
	}

	// Releases summary
	rf, _ := reportFilterFrom(map[string][]string{"project": {"shop"}, "range": {"24h"}}, now)
	rels, err := store.releases(rf)
	if err != nil || len(rels) < 2 {
		t.Fatalf("expected >=2 releases, got %+v err=%v", rels, err)
	}

	// Merge id2 into id1
	merged, err := store.mergeIssues(id1, []string{id2})
	if err != nil || merged != 1 {
		t.Fatalf("merge failed: merged=%d err=%v", merged, err)
	}
	allF, _ := reportFilterFrom(map[string][]string{"project": {"shop"}, "status": {"all"}, "range": {"24h"}}, now)
	after, _ := store.list(allF)
	if after.Total != 1 {
		t.Fatalf("expected 1 issue after merge, got %d", after.Total)
	}

	// Threshold webhook trigger
	var hitCount int
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-LogSpy-Event") == "issue.threshold" {
			hitCount++
		}
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()
	webhooks.mu.Lock()
	webhooks.loaded = true
	webhooks.hooks = []webhookRecord{{
		ID: "th1", Name: "Spike", Enabled: true, Provider: "generic", URL: srv.URL,
		Events: []string{"issue.threshold"}, ThresholdCount: 2, ThresholdWindowMin: 10, CooldownSec: 60,
	}}
	webhooks.mu.Unlock()
	webhooks.evaluateThresholds([]string{id1}, "shop", store.recentEventCount)
	time.Sleep(150 * time.Millisecond)
	if hitCount != 1 {
		t.Fatalf("expected 1 threshold webhook delivery, got %d", hitCount)
	}
}

func itoa(n int) string {
	b, _ := json.Marshal(n)
	return string(b)
}
