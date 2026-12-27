package main

// Error and failed request reports: devices post them without a login, the
// panel reads them as issues. Stored only while settings.reports says so.

import (
	"encoding/json"
	"errors"
	"io"
	"math"
	"net"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/HuolalaTech/page-spy-api/serve/common"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

const (
	reportsEventsRoute  = "/api/v1/reports/events"
	reportsSummaryRoute = "/api/v1/reports/summary"
	reportsIssuesRoute  = "/api/v1/reports/issues"
	reportsStatusRoute  = "/api/v1/reports/issues/status"

	reportsFile = "data/reports.db"

	maxReportRequestBytes = 2 * 1024 * 1024
	maxReportEvents       = 20
	maxReportCrumbs       = 50
	maxReportIDs          = 200
	maxReportPostsPerMin  = 600
	maxReportEventCount   = 1000000

	maxReportNameLen    = 200
	maxReportTypeLen    = 200
	maxReportMessageLen = 4000
	maxReportStackLen   = 32000
	maxReportURLLen     = 2000
	maxReportRouteLen   = 500
	maxReportCrumbLen   = 500
)

type reportSDK struct {
	Name    string `json:"name"`
	Version string `json:"version"`
}

type reportApp struct {
	Name    string `json:"name"`
	Version string `json:"version"`
	Build   string `json:"build"`
}

type reportDevice struct {
	ID        string `json:"id"`
	Name      string `json:"name"`
	OS        string `json:"os"`
	OSVersion string `json:"osVersion"`
}

func (d reportDevice) system() string { return strings.TrimSpace(d.OS + " " + d.OSVersion) }

type reportRequest struct {
	Method     string `json:"method"`
	URL        string `json:"url"`
	Status     int    `json:"status"`
	StatusText string `json:"statusText"`
	DurationMs int64  `json:"durationMs"`
}

type reportCrumb struct {
	Time  int64  `json:"time"`
	Kind  string `json:"kind"`
	Level string `json:"level"`
	Text  string `json:"text"`
}

// Only these fields are kept, so bodies, headers and secrets that a client
// might add never reach the disk.
type reportEvent struct {
	ID                string            `json:"id"`
	Time              int64             `json:"time"`
	Count             int               `json:"count"`
	Kind              string            `json:"kind"`
	Source            string            `json:"source"`
	Type              string            `json:"type"`
	Message           string            `json:"message"`
	Stack             string            `json:"stack"`
	Route             string            `json:"route"`
	Request           *reportRequest    `json:"request,omitempty"`
	Crumbs            []reportCrumb     `json:"crumbs"`
	Screenshot        string            `json:"screenshot,omitempty"`
	ScreenshotSource  string            `json:"screenshotSource,omitempty"`
	ScreenshotCaption string            `json:"screenshotCaption,omitempty"`
	ScreenshotID      string            `json:"screenshotId,omitempty"`
	Tags              map[string]string `json:"tags,omitempty"`
}

type reportBatch struct {
	V       int           `json:"v"`
	Project string        `json:"project"`
	SDK     reportSDK     `json:"sdk"`
	App     reportApp     `json:"app"`
	Device  reportDevice  `json:"device"`
	User    string        `json:"user"`
	Events  []reportEvent `json:"events"`
}

type storedEvent struct {
	reportEvent
	Project string       `json:"project"`
	App     reportApp    `json:"app"`
	Device  reportDevice `json:"device"`
	User    string       `json:"user,omitempty"`
	SDK     reportSDK    `json:"sdk"`
}

func cut(s string, max int) string {
	if utf8.RuneCountInString(s) <= max {
		return s
	}
	return string([]rune(s)[:max])
}

func cutAll(max int, fields ...*string) {
	for _, f := range fields {
		*f = cut(*f, max)
	}
}

// cleanEvent cuts an event to the limits; false means it cannot be used.
func cleanEvent(e *reportEvent, now int64) bool {
	if e.ID == "" || len(e.ID) > maxReportNameLen {
		return false
	}
	switch e.Kind {
	case "error":
		e.Request = nil
		if e.Type == "" && e.Message == "" {
			return false
		}
	case "request":
		// Only no answer and server errors count as failed.
		if e.Request == nil || e.Request.URL == "" || (e.Request.Status != 0 && e.Request.Status < 500) {
			return false
		}
		cutAll(maxReportNameLen, &e.Request.Method, &e.Request.StatusText)
		e.Request.URL = cut(e.Request.URL, maxReportURLLen)
	default:
		return false
	}
	// A device clock ahead of the server must not place events in the future.
	if e.Time <= 0 || e.Time > now {
		e.Time = now
	}
	if e.Count < 1 {
		e.Count = 1
	}
	if e.Count > maxReportEventCount {
		e.Count = maxReportEventCount
	}
	cutAll(maxReportNameLen, &e.Source)
	e.Type = cut(e.Type, maxReportTypeLen)
	e.Message = cut(e.Message, maxReportMessageLen)
	e.Stack = cut(e.Stack, maxReportStackLen)
	e.Route = cut(e.Route, maxReportRouteLen)
	if len(e.Crumbs) > maxReportCrumbs {
		e.Crumbs = e.Crumbs[len(e.Crumbs)-maxReportCrumbs:] // the latest steps
	}
	if e.Crumbs == nil {
		e.Crumbs = []reportCrumb{}
	}
	for i := range e.Crumbs {
		cutAll(maxReportNameLen, &e.Crumbs[i].Kind, &e.Crumbs[i].Level)
		e.Crumbs[i].Text = cut(e.Crumbs[i].Text, maxReportCrumbLen)
	}
	e.Tags = cleanTags(e.Tags)
	return true
}

type rateLimiter struct {
	mu      sync.Mutex
	max     int
	now     func() time.Time
	windows map[string]*rateWindow
}

type rateWindow struct {
	start time.Time
	n     int
}

func newRateLimiter(max int) *rateLimiter {
	return &rateLimiter{max: max, now: time.Now, windows: map[string]*rateWindow{}}
}

// allow returns zero, or how long the address has to wait.
func (l *rateLimiter) allow(address string) time.Duration {
	l.mu.Lock()
	defer l.mu.Unlock()
	now := l.now()
	w := l.windows[address]
	if w == nil || now.Sub(w.start) >= time.Minute {
		if len(l.windows) >= 1000 {
			for k, old := range l.windows {
				if now.Sub(old.start) >= time.Minute {
					delete(l.windows, k)
				}
			}
		}
		w = &rateWindow{start: now}
		l.windows[address] = w
	}
	if w.n >= l.max {
		return w.start.Add(time.Minute).Sub(now)
	}
	w.n++
	return 0
}

// The connection's address, on purpose not c.RealIP(): echo here has no
// IPExtractor, so RealIP believes any X-Forwarded-For a client sends and the
// limit could be walked around. Behind a reverse proxy all devices share the
// proxy's limit, which is why it is generous.
func remoteAddress(r *http.Request) string {
	host, _, err := net.SplitHostPort(r.RemoteAddr)
	if err != nil {
		return r.RemoteAddr
	}
	return host
}

func reportKeepDays() int {
	v, err := strconv.Atoi(os.Getenv("REPORTS_KEEP_DAYS"))
	if err != nil {
		return 30
	}
	return min(max(v, 1), 365)
}

func isOn(v *bool) bool { return v != nil && *v }

// reportsFor is what a device of this project is told.
func reportsFor(doc settingsDocument, project string) RemoteReportsSettings {
	if override, ok := doc.Projects[project]; ok {
		return mergeSettings(doc.Settings, override).Reports
	}
	return doc.Settings.Reports
}

type reportsEnabled struct {
	Errors         bool `json:"errors"`
	Requests       bool `json:"requests"`
	AutoScreenshot bool `json:"autoScreenshot"`
}

func enabledReports(doc settingsDocument, project string) reportsEnabled {
	r := reportsFor(doc, project)
	out := reportsEnabled{isOn(r.Errors), isOn(r.Requests), isOn(r.AutoScreenshot)}
	if project == "" {
		for name := range doc.Projects {
			r := reportsFor(doc, name)
			out.Errors = out.Errors || isOn(r.Errors)
			out.Requests = out.Requests || isOn(r.Requests)
			out.AutoScreenshot = out.AutoScreenshot || isOn(r.AutoScreenshot)
		}
	}
	return out
}

var reportRanges = map[string]struct{ span, bucket time.Duration }{
	"24h": {24 * time.Hour, time.Hour},
	"7d":  {7 * 24 * time.Hour, 6 * time.Hour},
	"30d": {30 * 24 * time.Hour, 24 * time.Hour},
}

var reportStatuses = map[string]bool{"open": true, "resolved": true, "ignored": true}

func reportFilterFrom(q url.Values, now time.Time) (reportFilter, error) {
	f := reportFilter{
		project: q.Get("project"), kind: q.Get("kind"), q: strings.TrimSpace(q.Get("q")),
		version: q.Get("version"), os: q.Get("os"), status: q.Get("status"),
		sort: q.Get("sort"), rangeName: q.Get("range"), limit: 50,
		user:          strings.TrimSpace(q.Get("user")),
		regressedOnly: q.Get("regressed") == "true" || q.Get("regressed") == "1",
	}
	if rawTag := q.Get("tag"); rawTag != "" {
		setTagFilter(&f, rawTag)
	}
	applyInlineQuery(&f)
	if f.rangeName == "" {
		f.rangeName = "7d"
	}
	r, ok := reportRanges[f.rangeName]
	if !ok {
		return f, errors.New("range must be 24h, 7d, or 30d")
	}
	// Buckets sit on whole steps of UTC; the last one is the current one.
	step := r.bucket.Milliseconds()
	f.bucketMs = step
	f.to = now.UnixMilli()
	f.span = r.span.Milliseconds()
	f.from = (f.to/step+1)*step - f.span
	if f.status == "" {
		f.status = "open"
	}
	if f.status != "all" && !reportStatuses[f.status] {
		return f, errors.New("status must be open, resolved, ignored, or all")
	}
	if f.kind != "" && f.kind != "error" && f.kind != "request" {
		return f, errors.New("kind must be error or request")
	}
	if f.sort == "" {
		f.sort = "last"
	}
	if _, ok := reportOrder[f.sort]; !ok {
		return f, errors.New("sort must be last, first, count, or devices")
	}
	for key, dst := range map[string]*int{"offset": &f.offset, "limit": &f.limit} {
		if raw := q.Get(key); raw != "" {
			v, err := strconv.Atoi(raw)
			if err != nil || v < 0 {
				return f, errors.New(key + " must be a number from 0")
			}
			*dst = v
		}
	}
	if f.limit == 0 {
		f.limit = 50
	}
	f.limit = min(f.limit, maxReportIDs)
	return f, nil
}

func registerReports(e *echo.Echo, cfg *config.Config, settings *settingsStore, reports *reportStore) {
	registerReportsWithDeps(e, cfg, settings, reports, ingestAuth{}, proxyTrust{}, nil)
}

func registerReportsWithDeps(
	e *echo.Echo,
	cfg *config.Config,
	settings *settingsStore,
	reports *reportStore,
	ingest ingestAuth,
	trust proxyTrust,
	webhooks *webhookManager,
	symbols ...*symbolStore,
) {
	var sym *symbolStore
	if len(symbols) > 0 {
		sym = symbols[0]
	}
	limiter := newRateLimiter(maxReportPostsPerMin)
	auth := selfMiddleware.Auth(cfg)

	unavailable := func(c echo.Context, err error) error {
		c.Logger().Errorf("reports: %v", err)
		return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE",
			"Reports cannot be stored or read on this server")
	}
	invalid := func(c echo.Context, message string) error {
		return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", message)
	}
	tooLarge := func(c echo.Context, message string) error {
		return settingsError(c, http.StatusRequestEntityTooLarge, "REPORT_TOO_LARGE", message)
	}
	answer := func(c echo.Context, data any, err error) error {
		if errors.Is(err, errIssueNotFound) {
			return settingsError(c, http.StatusNotFound, "ISSUE_NOT_FOUND", "The issue was not found")
		}
		if err != nil {
			return unavailable(c, err)
		}
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(data))
	}

	// The body is read as JSON whatever its content type: web devices send
	// text/plain to avoid a preflight.
	e.POST(reportsEventsRoute, func(c echo.Context) error {
		if wait := limiter.allow(clientAddress(c.Request(), trust)); wait > 0 {
			header := c.Response().Header()
			header.Set("Retry-After", strconv.Itoa(int(math.Ceil(wait.Seconds()))))
			// Without this a web app cannot read Retry-After.
			header.Add("Access-Control-Expose-Headers", "Retry-After")
			return settingsError(c, http.StatusTooManyRequests, "RATE_LIMITED", "Too many reports from this address")
		}
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxReportRequestBytes+1))
		if err != nil {
			return invalid(c, "Could not read the request")
		}
		if len(body) > maxReportRequestBytes {
			return tooLarge(c, "The request is larger than 2 MB")
		}
		var in reportBatch
		if err := json.Unmarshal(body, &in); err != nil {
			return invalid(c, "The request is not valid report JSON")
		}
		if in.V != 1 || strings.TrimSpace(in.Project) == "" || len(in.Events) == 0 {
			return invalid(c, "v 1, project, and events are required")
		}
		if !ingest.allowed(in.Project, c.Request().Header.Get("X-LogSpy-Key")) {
			return settingsError(c, http.StatusUnauthorized, "INGEST_KEY_REQUIRED",
				"A valid X-LogSpy-Key header is required for this project")
		}
		if len(in.Events) > maxReportEvents {
			return tooLarge(c, "At most 20 events in one request")
		}
		// Settings are read under the whole project name; only what is stored is cut.
		doc, err := settings.load()
		if err != nil {
			return unavailable(c, err)
		}
		on := reportsFor(doc, in.Project)
		cutAll(maxReportNameLen, &in.Project, &in.SDK.Name, &in.SDK.Version,
			&in.App.Name, &in.App.Version, &in.App.Build,
			&in.Device.ID, &in.Device.Name, &in.Device.OS, &in.Device.OSVersion, &in.User)

		now := reports.now().UnixMilli()
		events := make([]storedEvent, 0, len(in.Events))
		off := 0
		for _, ev := range in.Events {
			isManual := ev.Kind == "error" && ev.Source == "manual"
			if !isManual && ((ev.Kind == "error" && !isOn(on.Errors)) || (ev.Kind == "request" && !isOn(on.Requests))) {
				off++
				continue
			}
			if cleanEvent(&ev, now) {
				if sym != nil && ev.Stack != "" {
					ev.Stack = sym.symbolicate(in.Project, in.App.Version, strings.ToLower(in.Device.OS), ev.Stack)
				}
				events = append(events, storedEvent{ev, in.Project, in.App, in.Device, in.User, in.SDK})
			}
		}
		if off == len(in.Events) {
			return settingsError(c, http.StatusForbidden, "REPORTS_OFF", "Reports are switched off for this project")
		}
		accepted := 0
		var alerts []issueAlert
		var issueIDs []string
		if len(events) > 0 {
			if accepted, alerts, issueIDs, err = reports.addWithAlertsAndIDs(events); err != nil {
				return unavailable(c, err)
			}
			for _, alert := range alerts {
				webhooks.emitIssue(alert)
			}
			webhooks.evaluateThresholds(issueIDs, in.Project, reports.recentEventCount)
		}
		if issueIDs == nil {
			issueIDs = []string{}
		}
		return answer(c, map[string]any{"accepted": accepted, "dropped": len(in.Events) - accepted, "issueIds": issueIDs}, nil)
	})

	e.GET(reportsSummaryRoute, func(c echo.Context) error {
		f, err := reportFilterFrom(c.QueryParams(), reports.now())
		if err != nil {
			return invalid(c, err.Error())
		}
		doc, err := settings.load()
		if err != nil {
			return unavailable(c, err)
		}
		out, err := reports.summary(f)
		out.Enabled = enabledReports(doc, f.project)
		return answer(c, out, err)
	}, auth)

	e.GET(reportsIssuesRoute, func(c echo.Context) error {
		f, err := reportFilterFrom(c.QueryParams(), reports.now())
		if err != nil {
			return invalid(c, err.Error())
		}
		out, err := reports.list(f)
		return answer(c, out, err)
	}, auth)

	e.GET(reportsIssuesRoute+"/:id", func(c echo.Context) error {
		f, err := reportFilterFrom(url.Values{"range": {c.QueryParam("range")}}, reports.now())
		if err != nil {
			return invalid(c, err.Error())
		}
		out, err := reports.detail(c.Param("id"), f)
		return answer(c, out, err)
	}, auth)

	e.GET(reportsIssuesRoute+"/:id/events/:eventId", func(c echo.Context) error {
		out, err := reports.event(c.Param("id"), c.Param("eventId"))
		return answer(c, out, err)
	}, auth)

	// idsFrom reads {ids, status, resolvedVersion} of the two bulk actions.
	idsFrom := func(c echo.Context) ([]string, string, string, error) {
		var in struct {
			IDs             []string `json:"ids"`
			Status          string   `json:"status"`
			ResolvedVersion string   `json:"resolvedVersion"`
		}
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxReportRequestBytes))
		if err != nil || json.Unmarshal(body, &in) != nil {
			return nil, "", "", errors.New("The request is not valid JSON")
		}
		if len(in.IDs) == 0 || len(in.IDs) > maxReportIDs {
			return nil, "", "", errors.New("ids must hold 1 to 200 issue ids")
		}
		return in.IDs, in.Status, strings.TrimSpace(in.ResolvedVersion), nil
	}

	e.POST(reportsStatusRoute, func(c echo.Context) error {
		ids, status, resolvedVersion, err := idsFrom(c)
		if err != nil {
			return invalid(c, err.Error())
		}
		if !reportStatuses[status] {
			return invalid(c, "status must be open, resolved, or ignored")
		}
		n, err := reports.setStatusWithVersion(ids, status, cut(resolvedVersion, maxReportNameLen))
		return answer(c, map[string]int{"changed": n}, err)
	}, auth)

	e.DELETE(reportsIssuesRoute, func(c echo.Context) error {
		ids, _, _, err := idsFrom(c)
		if err != nil {
			return invalid(c, err.Error())
		}
		n, err := reports.delete(ids)
		return answer(c, map[string]int{"deleted": n}, err)
	}, auth)

	registerIssueNotesRoutes(e, reports, auth)
	registerIssueScreenshotRoutes(e, reports, auth)
	registerReportFeatureRoutes(e, reports, auth)
}
