package main

import (
	"database/sql"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/HuolalaTech/page-spy-api/config"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

type reportsTest struct {
	t     *testing.T
	e     *echo.Echo
	store *reportStore
	auth  string
	now   time.Time
}

const reportsOnBody = `{"version":0,"settings":{"reports":{"errors":true,"requests":true}},"projects":{}}`

func newReportsTest(t *testing.T, settingsBody string) *reportsTest {
	t.Helper()
	cfg := withPassword()
	r := &reportsTest{t: t, auth: "Bearer " + token(t, cfg), now: time.Now()}
	r.e, r.store = reportsServer(t, cfg, filepath.Join(t.TempDir(), "data", "reports.db"))
	r.store.now = func() time.Time { return r.now }
	if settingsBody != "" {
		status, out, _ := callSettings(t, r.e, http.MethodPut, settingsRoute, r.auth, complete(settingsBody))
		if status != http.StatusOK {
			t.Fatalf("settings: %d %s", status, out.Message)
		}
	}
	return r
}

// The CORS middleware is the one upstream puts in front of every route.
func reportsServer(t *testing.T, cfg *config.Config, dbPath string) (*echo.Echo, *reportStore) {
	e := echo.New()
	e.Use(selfMiddleware.CORS(&config.Config{}))
	p := tempSettingsPaths(t)
	settings := newSettingsStore(p.settings, p.history, p.privacy)
	registerSettings(e, cfg, settings)
	store := newReportStore(dbPath, 30)
	registerReports(e, cfg, settings, store)
	t.Cleanup(store.close)
	return e, store
}

// call does a logged-in request and decodes data into out.
func (r *reportsTest) call(method, target, body string, out any) (int, string) {
	r.t.Helper()
	return decodeReply(r.t, callRaw(r.e, method, target, r.auth, body), out)
}

func decodeReply(t *testing.T, rec *httptest.ResponseRecorder, out any) (int, string) {
	t.Helper()
	var reply struct {
		Code    string          `json:"code"`
		Success bool            `json:"success"`
		Data    json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &reply); err != nil {
		t.Fatalf("bad response %d %q: %v", rec.Code, rec.Body.String(), err)
	}
	if out != nil && reply.Success {
		if err := json.Unmarshal(reply.Data, out); err != nil {
			t.Fatalf("bad data %s: %v", reply.Data, err)
		}
	}
	return rec.Code, reply.Code
}

type ingested struct {
	Accepted int `json:"accepted"`
	Dropped  int `json:"dropped"`
}

func batch(project, deviceID, version string, events ...map[string]any) string {
	out, _ := json.Marshal(map[string]any{
		"v": 1, "project": project, "user": "demo-1042",
		"sdk":    map[string]any{"name": "logspy-flutter", "version": "1.2.0"},
		"app":    map[string]any{"name": "Shop", "version": version, "build": "87"},
		"device": map[string]any{"id": deviceID, "name": "Pixel 9", "os": "Android", "osVersion": "16"},
		"events": events,
	})
	return string(out)
}

func (r *reportsTest) errorEvent(id string) map[string]any {
	return map[string]any{
		"id": id, "time": r.now.UnixMilli(), "count": 1, "kind": "error", "source": "flutterError",
		"type": "StateError", "message": "Bad state: no element", "route": "/checkout",
		"stack":  "#0      List.first (dart:core/list.dart:1:2)\n#1      CartBloc.total (package:shop/cart.dart:42:7)",
		"crumbs": []any{map[string]any{"time": r.now.UnixMilli(), "kind": "route", "level": "info", "text": "/cart"}},
	}
}

func (r *reportsTest) requestEvent(id string, status int, url string) map[string]any {
	return map[string]any{
		"id": id, "time": r.now.UnixMilli(), "kind": "request", "source": "api",
		"request": map[string]any{"method": "post", "url": url, "status": status, "durationMs": 812,
			"body": "secret", "headers": map[string]any{"Authorization": "secret"}},
	}
}

// post sends as a web device does: text/plain, from another origin, no login.
func (r *reportsTest) post(body string) (int, string, ingested) {
	r.t.Helper()
	req := httptest.NewRequest(http.MethodPost, reportsEventsRoute, strings.NewReader(body))
	req.Header.Set("Content-Type", "text/plain;charset=UTF-8")
	req.Header.Set("Origin", "https://app.example")
	rec := httptest.NewRecorder()
	r.e.ServeHTTP(rec, req)
	if got := rec.Header().Get("Access-Control-Allow-Origin"); got != "https://app.example" {
		r.t.Fatalf("CORS: %d %q", rec.Code, got)
	}
	var got ingested
	status, code := decodeReply(r.t, rec, &got)
	return status, code, got
}

func (r *reportsTest) send(body string, accepted, dropped int) {
	r.t.Helper()
	status, code, got := r.post(body)
	if status != http.StatusOK || got != (ingested{accepted, dropped}) {
		r.t.Fatalf("ingest: %d %s %+v, want %d/%d", status, code, got, accepted, dropped)
	}
}

func (r *reportsTest) list(query string) reportList {
	r.t.Helper()
	var out reportList
	if status, code := r.call(http.MethodGet, reportsIssuesRoute+query, "", &out); status != http.StatusOK {
		r.t.Fatalf("list: %d %s", status, code)
	}
	return out
}

func (r *reportsTest) detail(id string) reportDetail {
	r.t.Helper()
	var out reportDetail
	if status, code := r.call(http.MethodGet, reportsIssuesRoute+"/"+id+"?range=7d", "", &out); status != http.StatusOK {
		r.t.Fatalf("detail: %d %s", status, code)
	}
	return out
}

func hasKeys(t *testing.T, what string, object map[string]any, keys ...string) {
	t.Helper()
	for _, key := range keys {
		if _, ok := object[key]; !ok {
			t.Errorf("%s misses %s: %v", what, key, object)
		}
	}
}

func TestReportsIngestAndRead(t *testing.T) {
	r := newReportsTest(t, reportsOnBody)
	r.send(batch("shop", "d1", "2.4.1", r.errorEvent("e1"), r.requestEvent("r1", 503, "https://api.x.com/orders/42?t=1")), 2, 0)
	again := r.errorEvent("e2")
	again["count"] = 3
	r.send(batch("shop", "d2", "2.5.0", again), 1, 0)
	r.send(batch("shop", "d2", "2.5.0", again), 1, 0) // the same id counts once

	var sum map[string]any
	r.call(http.MethodGet, reportsSummaryRoute+"?range=24h", "", &sum)
	hasKeys(t, "summary", sum, "enabled", "range", "from", "to", "bucketMs", "totals", "previous", "series", "topIssues", "versions", "systems", "projects")
	var s reportSummary
	r.call(http.MethodGet, reportsSummaryRoute+"?range=24h", "", &s)
	if s.Totals != (reportTotals{5, 2, 2, 2}) || s.Previous != (reportPrevious{}) || !s.Enabled.Errors || !s.Enabled.Requests {
		t.Errorf("totals %+v %+v", s.Totals, s.Previous)
	}
	if len(s.Series) != 24 || s.BucketMs != hourMs || s.Series[23].Errors != 4 || s.Series[23].Requests != 1 {
		t.Errorf("series %+v", s.Series)
	}
	if len(s.TopIssues) != 2 || s.Versions[0] != (nameCount{"2.5.0", 3}) || s.Systems[0] != (nameCount{"Android", 5}) || s.Projects[0] != "shop" {
		t.Errorf("summary %+v", s)
	}
	for name, points := range map[string]int{"7d": 28, "30d": 30} {
		r.call(http.MethodGet, reportsSummaryRoute+"?range="+name, "", &s)
		if len(s.Series) != points || s.Totals.Events != 5 {
			t.Errorf("%s: %d points, %d events", name, len(s.Series), s.Totals.Events)
		}
	}

	l := r.list("?sort=count")
	if l.Total != 2 || l.Counts["open"] != 2 || l.Items[0].Count != 4 || l.Items[0].Devices != 2 {
		t.Fatalf("list %+v", l)
	}
	first := l.Items[0]
	if first.Title != "StateError: Bad state: no element" || first.Culprit != "CartBloc.total (package:shop/cart.dart)" ||
		first.LastVersion != "2.5.0" || first.Spark[23] != 4 || l.Items[1].Title != "POST /orders/:id 503" {
		t.Errorf("issues %+v", l.Items)
	}
	for query, total := range map[string]int{
		"?kind=request": 1, "?q=orders": 1, "?q=%25": 0, "?version=2.5.0": 1, "?os=Android": 2,
		"?os=iOS": 0, "?project=other": 0, "?status=resolved": 0, "?status=all&limit=1&offset=1": 2,
		"?sort=first": 2, "?sort=devices": 2,
	} {
		if got := r.list(query); got.Total != total {
			t.Errorf("%s: total %d, want %d", query, got.Total, total)
		}
	}
	if got := r.list("?limit=1&offset=1"); len(got.Items) != 1 {
		t.Errorf("paging %+v", got.Items)
	}

	d := r.detail(first.ID)
	if d.Issue.Count != 4 || d.FirstVersion != "2.4.1" || len(d.Series) != 28 || len(d.Events) != 2 ||
		d.DeviceNames[0] != (nameCount{"Pixel 9", 4}) || len(d.Versions) != 2 || d.Systems[0].Name != "Android" ||
		d.Events[0].User != "demo-1042" || d.Latest == nil {
		t.Errorf("detail %+v", d)
	}
	var ev map[string]any
	r.call(http.MethodGet, reportsIssuesRoute+"/"+first.ID+"/events/e1", "", &ev)
	hasKeys(t, "event", ev, "id", "time", "count", "kind", "source", "type", "message", "stack", "route", "crumbs", "project", "app", "device", "user", "sdk")
	rec := callRaw(r.e, http.MethodGet, reportsIssuesRoute+"/"+l.Items[1].ID+"/events/r1", r.auth, "")
	if rec.Code != 200 || strings.Contains(rec.Body.String(), "secret") {
		t.Errorf("stored what must not be: %s", rec.Body)
	}
	for _, target := range []string{"/none", "/none/events/e1", "/" + first.ID + "/events/none"} {
		if status, code := r.call(http.MethodGet, reportsIssuesRoute+target, "", nil); status != 404 || code != "ISSUE_NOT_FOUND" {
			t.Errorf("%s: %d %s", target, status, code)
		}
	}
	for _, query := range []string{"?range=1y", "?status=x", "?kind=x", "?sort=x", "?limit=-1"} {
		if status, _ := r.call(http.MethodGet, reportsIssuesRoute+query, "", nil); status != 400 {
			t.Errorf("%s: %d", query, status)
		}
	}
}

func TestReportsFirstVersionSurvivesPruning(t *testing.T) {
	r := newReportsTest(t, reportsOnBody)
	r.store.perIssue = 1
	early := r.errorEvent("a")
	early["time"] = r.now.UnixMilli() - 1000
	r.send(batch("shop", "d", "2.0.0", r.errorEvent("b")), 1, 0)
	r.send(batch("shop", "d", "1.0.0", early), 1, 0) // queued on a device, arrives later
	d := r.detail(r.list("").Items[0].ID)
	if d.FirstVersion != "1.0.0" || d.Issue.LastVersion != "2.0.0" || len(d.Events) != 1 {
		t.Errorf("%+v", d)
	}
}

func TestReportsStatusDeleteAndRegression(t *testing.T) {
	r := newReportsTest(t, reportsOnBody)
	r.send(batch("shop", "d1", "1", r.errorEvent("e1")), 1, 0)
	id := r.list("").Items[0].ID
	set := func(status string, want int) {
		t.Helper()
		var got struct{ Changed int }
		r.call(http.MethodPost, reportsStatusRoute, fmt.Sprintf(`{"ids":[%q,"none"],"status":%q}`, id, status), &got)
		if got.Changed != want {
			t.Errorf("%s changed %d", status, got.Changed)
		}
	}
	set("resolved", 1)
	r.send(batch("shop", "d1", "1", r.errorEvent("e1")), 1, 0) // a repeat is not a comeback
	if l := r.list("?status=resolved"); l.Total != 1 {
		t.Fatalf("resolved %+v", l)
	}
	r.send(batch("shop", "d1", "1", r.errorEvent("e2")), 1, 0)
	if l := r.list(""); l.Total != 1 || !l.Items[0].Regressed {
		t.Fatalf("regressed %+v", l)
	}
	set("ignored", 1)
	r.send(batch("shop", "d1", "1", r.errorEvent("e3")), 1, 0)
	if l := r.list("?status=ignored"); l.Total != 1 || l.Items[0].Regressed || l.Items[0].Count != 3 {
		t.Fatalf("ignored %+v", l)
	}
	set("open", 1)

	for _, body := range []string{`{"ids":[],"status":"open"}`, `{"ids":["a"],"status":"x"}`, `x`,
		`{"ids":` + numbered("i", 0, 201) + `,"status":"open"}`} {
		if status, code := r.call(http.MethodPost, reportsStatusRoute, body, nil); status != 400 || code != "INVALID_REPORT" {
			t.Errorf("%.40s: %d %s", body, status, code)
		}
	}
	var got struct{ Deleted int }
	r.call(http.MethodDelete, reportsIssuesRoute, fmt.Sprintf(`{"ids":[%q,"none"]}`, id), &got)
	if got.Deleted != 1 || r.list("?status=all").Total != 0 {
		t.Errorf("deleted %d", got.Deleted)
	}
}

func TestReportsPanelNeedsLogin(t *testing.T) {
	r := newReportsTest(t, reportsOnBody)
	for _, c := range [][2]string{
		{http.MethodGet, reportsSummaryRoute}, {http.MethodGet, reportsIssuesRoute}, {http.MethodGet, reportsIssuesRoute + "/a"},
		{http.MethodGet, reportsIssuesRoute + "/a/events/b"}, {http.MethodPost, reportsStatusRoute}, {http.MethodDelete, reportsIssuesRoute},
	} {
		if rec := callRaw(r.e, c[0], c[1], "", ""); rec.Code != http.StatusUnauthorized {
			t.Errorf("%v: %d", c, rec.Code)
		}
	}
}

func TestReportsIngestRules(t *testing.T) {
	off := newReportsTest(t, "")
	if status, code, _ := off.post(batch("shop", "d", "1", off.errorEvent("a"))); status != 403 || code != "REPORTS_OFF" {
		t.Errorf("off by default: %d %s", status, code)
	}
	if _, err := os.Stat(off.store.path); err == nil {
		t.Error("reports off must not create the database")
	}

	r := newReportsTest(t, `{"version":0,"settings":{"reports":{"errors":true}},"projects":{"quiet":{"reports":{"errors":false}}}}`)
	if status, code, _ := r.post(batch("quiet", "d", "1", r.errorEvent("a"))); status != 403 || code != "REPORTS_OFF" {
		t.Errorf("project off: %d %s", status, code)
	}
	r.send(batch("shop", "d", "1", r.errorEvent("a"), r.requestEvent("b", 500, "/x")), 1, 1)
	r.send(batch("shop", "d", "1", map[string]any{"kind": "error", "type": "no id"}, map[string]any{"id": "c", "kind": "other"}), 0, 2)

	for name, c := range map[string]struct {
		body   string
		status int
		code   string
	}{
		"not json":   {"x", 400, "INVALID_REPORT"},
		"no events":  {`{"v":1,"project":"shop","events":[]}`, 400, "INVALID_REPORT"},
		"version":    {`{"v":2,"project":"shop","events":[{}]}`, 400, "INVALID_REPORT"},
		"no project": {`{"v":1,"events":[{}]}`, 400, "INVALID_REPORT"},
		"too many":   {`{"v":1,"project":"shop","events":[` + strings.Repeat("{},", 20) + `{}]}`, 413, "REPORT_TOO_LARGE"},
		"too large":  {strings.Repeat(" ", maxReportRequestBytes+1), 413, "REPORT_TOO_LARGE"},
	} {
		if status, code, _ := r.post(c.body); status != c.status || code != c.code {
			t.Errorf("%s: %d %s", name, status, code)
		}
	}
}

func TestReportsLimitsCut(t *testing.T) {
	long := strings.Repeat("é", 40000)
	crumbs := make([]reportCrumb, 60)
	crumbs[59].Text = long
	e := reportEvent{ID: "a", Kind: "request", Type: long, Message: long, Stack: long, Route: long, Crumbs: crumbs,
		Time: 999, Request: &reportRequest{URL: long, Status: 0}}
	if !cleanEvent(&e, 10) {
		t.Fatal("refused")
	}
	n := func(s string) int { return len([]rune(s)) }
	if n(e.Type) != 200 || n(e.Message) != 4000 || n(e.Stack) != 32000 || n(e.Route) != 500 || n(e.Request.URL) != 2000 ||
		len(e.Crumbs) != 50 || n(e.Crumbs[49].Text) != 500 || e.Time != 10 || e.Count != 1 {
		t.Errorf("not cut: %d %d %d", n(e.Type), n(e.Message), len(e.Crumbs))
	}
	if cleanEvent(&reportEvent{ID: "a", Kind: "request", Request: &reportRequest{URL: "/x", Status: 404}}, 10) {
		t.Error("a 404 is not a failed request")
	}
}

func TestReportsRateLimit(t *testing.T) {
	if maxReportPostsPerMin != 600 {
		t.Fatal("limit")
	}
	r := newReportsTest(t, reportsOnBody)
	body := batch("shop", "d", "1", r.errorEvent("a"))
	for i := 0; i < maxReportPostsPerMin; i++ {
		r.send(body, 1, 0)
	}
	req := httptest.NewRequest(http.MethodPost, reportsEventsRoute, strings.NewReader(body))
	req.Header.Set("Origin", "https://app.example")
	req.Header.Set("X-Forwarded-For", "203.0.113.9") // must not buy a new allowance
	rec := httptest.NewRecorder()
	r.e.ServeHTTP(rec, req)
	exposed := strings.Join(rec.Header().Values("Access-Control-Expose-Headers"), ",")
	if rec.Code != 429 || rec.Header().Get("Retry-After") == "" || !strings.Contains(exposed, "Retry-After") {
		t.Errorf("%d %v", rec.Code, rec.Header())
	}

	l := newRateLimiter(1)
	now := time.Now()
	l.now = func() time.Time { return now }
	if l.allow("a") != 0 || l.allow("b") != 0 || l.allow("a") != time.Minute {
		t.Error("window")
	}
	now = now.Add(time.Minute)
	if l.allow("a") != 0 {
		t.Error("not reset")
	}
}

func TestReportsPruning(t *testing.T) {
	if maxEventsPerIssue != 100 || maxEventsInAll != 20000 {
		t.Fatal("caps")
	}
	r := newReportsTest(t, reportsOnBody)
	r.store.perIssue, r.store.inAll = 3, 4
	for i := 0; i < 10; i++ {
		ev := r.errorEvent(fmt.Sprint("e", i))
		ev["count"] = 2
		ev["time"] = r.now.UnixMilli() - int64(10-i)
		r.send(batch("shop", "d", "1", ev), 1, 0)
	}
	d := r.detail(r.list("").Items[0].ID)
	if d.Issue.Count != 20 || len(d.Events) != 3 || d.Events[0].ID != "e9" {
		t.Fatalf("per issue: %d events kept %+v", d.Issue.Count, d.Events)
	}
	r.send(batch("shop", "d", "1", r.requestEvent("a", 500, "/x"), r.requestEvent("b", 500, "/x"), r.requestEvent("c", 500, "/x")), 3, 0)
	var left int
	r.store.reader.QueryRow("SELECT COUNT(*) FROM events").Scan(&left)
	if l := r.list("?sort=count"); left != 4 || l.Items[0].Count != 20 || l.Items[1].Count != 3 {
		t.Errorf("in all: %d kept, %+v", left, l.Items)
	}
	r.send(batch("shop", "d", "1", r.errorEvent("e0")), 1, 0) // pruned, but still known
	if got := r.list("?sort=count").Items[0].Count; got != 20 {
		t.Errorf("counted again: %d", got)
	}

	old := r.errorEvent("old")
	old["time"] = r.now.Add(-31 * 24 * time.Hour).UnixMilli()
	r.send(batch("shop", "d", "1", old), 0, 1)
	r.now = r.now.Add(31 * 24 * time.Hour)
	if l := r.list("?status=all&range=30d"); l.Total != 0 {
		t.Errorf("kept past retention %+v", l)
	}
	for _, table := range []string{"issues", "events", "stats", "devices", "seen"} {
		left = -1
		if err := r.store.reader.QueryRow("SELECT COUNT(*) FROM " + table).Scan(&left); err != nil || left != 0 {
			t.Errorf("%s: %d rows left %v", table, left, err)
		}
	}
}

func TestReportsPreviousPeriod(t *testing.T) {
	r := newReportsTest(t, reportsOnBody)
	ev := r.errorEvent("a")
	ev["time"] = r.now.Add(-30 * time.Hour).UnixMilli()
	r.send(batch("shop", "d", "1", ev), 1, 0)
	var s reportSummary
	r.call(http.MethodGet, reportsSummaryRoute+"?range=24h", "", &s)
	if s.Totals != (reportTotals{}) || s.Previous != (reportPrevious{1, 1, 1}) {
		t.Errorf("%+v %+v", s.Totals, s.Previous)
	}
}

func TestReportsUnwritableFolder(t *testing.T) {
	// A file where the folder should be: fails for root too.
	blocker := filepath.Join(t.TempDir(), "data")
	if err := os.WriteFile(blocker, nil, 0o644); err != nil {
		t.Fatal(err)
	}
	cfg := withPassword()
	r := &reportsTest{t: t, auth: "Bearer " + token(t, cfg), now: time.Now()}
	r.e, r.store = reportsServer(t, cfg, filepath.Join(blocker, "reports.db"))
	callSettings(t, r.e, http.MethodPut, settingsRoute, r.auth, complete(reportsOnBody))
	if status, code, _ := r.post(batch("shop", "d", "1", r.errorEvent("a"))); status != 503 || code != "REPORTS_UNAVAILABLE" {
		t.Errorf("ingest %d %s", status, code)
	}
	for _, target := range []string{reportsSummaryRoute, reportsIssuesRoute, reportsIssuesRoute + "/a"} {
		if status, code := r.call(http.MethodGet, target, "", nil); status != 503 || code != "REPORTS_UNAVAILABLE" {
			t.Errorf("%s: %d %s", target, status, code)
		}
	}
}

func TestReportsSettingsAlwaysListed(t *testing.T) {
	r := newReportsTest(t, "")
	const group = `"reports":{"errors":null,"requests":null,"autoScreenshot":null,"breadcrumbs":null}`
	for _, target := range []string{settingsRoute, settingsRoute + "?project=any"} {
		if rec := callRaw(r.e, http.MethodGet, target, r.auth, ""); !strings.Contains(rec.Body.String(), group) {
			t.Errorf("%s: %s", target, rec.Body)
		}
	}
}

func TestReportsSettingsCompatibility(t *testing.T) {
	r := newReportsTest(t, `{"version":0,"settings":{"reports":{"errors":true,"breadcrumbs":5}},"projects":{"p":{"reports":{"requests":true}}}}`)
	// What a 1.2.0 panel sends: the six old groups.
	old := `{"version":1,"settings":{"privacy":{},"capture":{},"tracking":{},"ui":{},"theme":{},"strings":{}},"projects":{"p":{"capture":{}},"new":{}}}`
	status, out, _ := callSettings(t, r.e, http.MethodPut, settingsRoute, r.auth, old)
	if status != 200 || !isOn(out.Data.Settings.Reports.Errors) || *out.Data.Settings.Reports.Breadcrumbs != 5 ||
		!isOn(out.Data.Projects["p"].Reports.Requests) || out.Data.Projects["new"].Reports.Errors != nil {
		t.Fatalf("not kept: %d %+v", status, out)
	}
	_, out, _ = callSettings(t, r.e, http.MethodGet, settingsRoute+"?project=p", "", "")
	if m := out.Data.Settings.Reports; !isOn(m.Errors) || !isOn(m.Requests) || *m.Breadcrumbs != 5 {
		t.Errorf("merged %+v", m)
	}
	// Sent as a group of nulls it does clear.
	status, out, _ = callSettings(t, r.e, http.MethodPut, settingsRoute, r.auth, complete(`{"version":2,"settings":{"reports":{}}}`))
	if status != 200 || out.Data.Settings.Reports.Errors != nil {
		t.Errorf("not cleared: %+v", out.Data.Settings.Reports)
	}
	for _, bad := range []string{`{"breadcrumbs":51}`, `{"breadcrumbs":-1}`, `{"erors":true}`} {
		status, out, _ = callSettings(t, r.e, http.MethodPut, settingsRoute, r.auth, complete(`{"version":3,"settings":{"reports":`+bad+`}}`))
		expectRefused(t, status, out, "reports")
	}

	p := tempSettingsPaths(t)
	os.MkdirAll(filepath.Dir(p.settings), 0o755)
	os.WriteFile(p.settings, []byte(`{"version":3,"settings":{"capture":{}},"projects":{"p":{}}}`), 0o644)
	if doc, err := newSettingsStore(p.settings, p.history, p.privacy).load(); err != nil || doc.Settings.Reports.Errors != nil {
		t.Errorf("old file: %v", err)
	}
}

func TestReportKeepDays(t *testing.T) {
	for value, want := range map[string]int{"": 30, "x": 30, "0": 1, "7": 7, "999": 365} {
		t.Setenv("REPORTS_KEEP_DAYS", value)
		if got := reportKeepDays(); got != want {
			t.Errorf("%q: %d", value, got)
		}
	}
}

func (r *reportsTest) number(query string) (n int) {
	r.t.Helper()
	if err := r.store.reader.QueryRow(query).Scan(&n); err != nil {
		r.t.Fatal(err)
	}
	return n
}

// issue sends an event that makes an issue of its own.
func (r *reportsTest) issue(project, name string, age time.Duration) {
	r.t.Helper()
	ev := r.errorEvent(project + name)
	ev["type"], ev["message"], ev["time"] = name, name, r.now.Add(-age).UnixMilli()
	r.send(batch(project, "d", "1", ev), 1, 0)
}

func (r *reportsTest) titles() string {
	r.t.Helper()
	var out []string
	err := each(r.store.reader, "SELECT project || '/' || title FROM issues ORDER BY 1", nil, func(rows *sql.Rows) error {
		var title string
		err := rows.Scan(&title)
		out = append(out, strings.ReplaceAll(title, ": ", ":"))
		return err
	})
	if err != nil {
		r.t.Fatal(err)
	}
	return strings.Join(out, " ")
}

func TestReportsIssueCap(t *testing.T) {
	if maxIssues != 5000 {
		t.Fatal("cap")
	}
	r := newReportsTest(t, reportsOnBody)
	r.store.issues = 3
	r.issue("a", "old", 3*time.Hour)
	r.issue("a", "closed", time.Hour)
	r.issue("a", "mid", 2*time.Hour)
	var closed string
	r.store.reader.QueryRow("SELECT id FROM issues WHERE message = 'closed'").Scan(&closed)
	r.call(http.MethodPost, reportsStatusRoute, `{"ids":["`+closed+`"],"status":"ignored"}`, nil)
	r.issue("a", "new", 0) // the closed one goes first, though newer
	if got := r.titles(); got != "a/mid a/new a/old" {
		t.Fatal(got)
	}
	r.issue("a", "newer", 0) // then the longest quiet
	if got := r.titles(); got != "a/mid a/new a/newer" {
		t.Fatal(got)
	}
	for _, table := range []string{"events", "stats", "devices"} {
		if n := r.number("SELECT COUNT(*) FROM " + table); n != 3 {
			t.Errorf("%s: %d", table, n)
		}
	}
}

func TestReportsOneProjectCannotPushOutOthers(t *testing.T) {
	r := newReportsTest(t, reportsOnBody)
	r.store.issues = 3
	r.issue("quiet", "kept", 48*time.Hour)
	for _, name := range []string{"v", "w", "x", "y", "z"} {
		r.issue("loud", name, 0)
	}
	if got := r.titles(); !strings.Contains(got, "quiet/kept") || strings.Count(got, "loud/") != 2 {
		t.Error(got)
	}
}

func TestReportsDeviceAndRowCaps(t *testing.T) {
	if maxIssueDevices != 10000 {
		t.Fatal("cap")
	}
	r := newReportsTest(t, reportsOnBody)
	r.store.devices, r.store.seenIDs = 2, 3
	for i, device := range []string{"d1", "d2", "d3", "d4", "d1"} {
		r.send(batch("shop", device, "1", r.errorEvent(fmt.Sprint("e", i))), 1, 0)
	}
	item := r.list("").Items[0]
	if item.Count != 5 || item.Devices != 2 || r.number("SELECT COUNT(*) FROM devices") != 2 || r.number("SELECT COUNT(*) FROM seen") != 3 {
		t.Errorf("%+v", item)
	}
	r.store.statRows = r.number("SELECT COUNT(*) FROM stats")
	for i := 0; i < 4; i++ {
		r.send(batch("shop", "d1", fmt.Sprint("v", i), r.errorEvent(fmt.Sprint("f", i))), 1, 0)
	}
	// One more row takes all that is new.
	if got := r.list("").Items[0].Count; got != 9 || r.number("SELECT COUNT(*) FROM stats") != r.store.statRows+1 {
		t.Errorf("count %d, rows %d", got, r.number("SELECT COUNT(*) FROM stats"))
	}
}

func TestReportsFileShrinks(t *testing.T) {
	r := newReportsTest(t, reportsOnBody)
	for i := 0; i < 50; i++ {
		ev := r.errorEvent(fmt.Sprint("e", i))
		ev["stack"] = strings.Repeat("x", maxReportStackLen)
		r.send(batch("shop", "d", "1", ev), 1, 0)
	}
	if r.number("PRAGMA auto_vacuum") != 2 {
		t.Fatal("not incremental")
	}
	before := r.number("PRAGMA page_count")
	r.call(http.MethodDelete, reportsIssuesRoute, `{"ids":["`+r.list("").Items[0].ID+`"]}`, nil)
	if after, free := r.number("PRAGMA page_count"), r.number("PRAGMA freelist_count"); after > before/4 || free != 0 {
		t.Errorf("pages %d -> %d, %d free", before, after, free)
	}
}

func TestIssueNotesAndMetaRequireExistingIssue(t *testing.T) {
	r := newReportsTest(t, reportsOnBody)
	if _, err := r.store.addIssueNote("missing-issue", "hello"); err != errIssueNotFound {
		t.Fatalf("expected errIssueNotFound for missing note issue, got %v", err)
	}
	if err := r.store.setIssueMeta("missing-issue", issueMeta{Assignee: "ghost"}); err != errIssueNotFound {
		t.Fatalf("expected errIssueNotFound for missing meta issue, got %v", err)
	}
	r.send(batch("shop", "d1", "1", r.errorEvent("e1")), 1, 0)
	id := r.list("").Items[0].ID
	if _, err := r.store.addIssueNote(id, "valid note"); err != nil {
		t.Fatalf("unexpected note error for existing issue: %v", err)
	}
	if err := r.store.setIssueMeta(id, issueMeta{Assignee: "alice", Labels: []string{"bug"}}); err != nil {
		t.Fatalf("unexpected meta error for existing issue: %v", err)
	}
}
