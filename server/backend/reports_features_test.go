package main

import (
	"errors"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"sync/atomic"
	"testing"
	"time"
)

func newReportFeaturesDeps(t *testing.T) (*reportStore, *webhookManager) {
	t.Helper()
	store := newReportStore(filepath.Join(t.TempDir(), "data", "reports.db"), 30)
	t.Cleanup(store.close)
	return store, newWebhookManager(filepath.Join(t.TempDir(), "webhooks.json"))
}

func TestReportFeaturesRegressionTagsReleasesMergeAndThreshold(t *testing.T) {
	store, webhooks := newReportFeaturesDeps(t)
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
	var hitCount atomic.Int32
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-LogSpy-Event") == "issue.threshold" {
			hitCount.Add(1)
		}
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()
	webhooks.mu.Lock()
	webhooks.allowPrivate = true
	webhooks.client = newWebhookHTTPClient(true)
	webhooks.loaded = true
	webhooks.hooks = []webhookRecord{{
		ID: "th1", Name: "Spike", Enabled: true, Provider: "generic", URL: srv.URL,
		Events: []string{"issue.threshold"}, ThresholdCount: 2, ThresholdWindowMin: 10, CooldownSec: 60,
	}}
	webhooks.mu.Unlock()
	webhooks.evaluateThresholds([]string{id1}, "shop", store.recentEventCount)
	deadline := time.Now().Add(2 * time.Second)
	for hitCount.Load() == 0 && time.Now().Before(deadline) {
		time.Sleep(10 * time.Millisecond)
	}
	if got := hitCount.Load(); got != 1 {
		t.Fatalf("expected 1 threshold webhook delivery, got %d", got)
	}
}

func TestMergeIssuesRefusesOtherProjects(t *testing.T) {
	store, _ := newReportFeaturesDeps(t)
	now := time.Now().Truncate(time.Hour)
	store.now = func() time.Time { return now }
	mk := func(id, project, msg string) storedEvent {
		return storedEvent{
			reportEvent: reportEvent{
				ID: id, Time: now.UnixMilli(), Count: 1, Kind: "error", Source: "flutter",
				Type: "StateError", Message: msg, Stack: "#0 a (package:" + project + "/a.dart:1:1)",
			},
			Project: project, App: reportApp{Version: "1.0.0"}, Device: reportDevice{ID: id, OS: "iOS"},
		}
	}
	_, _, ids, err := store.addWithAlertsAndIDs([]storedEvent{mk("e1", "shop", "one"), mk("e2", "other", "two")})
	if err != nil || len(ids) != 2 {
		t.Fatalf("add failed: %v ids=%v", err, ids)
	}
	if _, err := store.mergeIssues(ids[0], []string{ids[1]}); !errors.Is(err, errMergeAcrossProjects) {
		t.Fatalf("expected errMergeAcrossProjects, got %v", err)
	}
	// Both issues survive, each in its own project.
	for _, project := range []string{"shop", "other"} {
		f, _ := reportFilterFrom(map[string][]string{"project": {project}, "status": {"all"}, "range": {"24h"}}, now)
		list, err := store.list(f)
		if err != nil || list.Total != 1 {
			t.Fatalf("%s: expected 1 issue, got %+v err=%v", project, list, err)
		}
	}
}
