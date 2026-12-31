package main

// Clean-room implementation of Sentry's public HTTP Store and Envelope ingestion
// wire protocol so apps using official Sentry SDKs can point their DSN straight
// at a LOGSPY server (e.g. http://<key>@<host>/<project>).

import (
	"bytes"
	"compress/gzip"
	"compress/zlib"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/labstack/echo/v4"
)

type sentryEventPayload struct {
	EventID     string          `json:"event_id"`
	Timestamp   json.RawMessage `json:"timestamp"`
	Level       string          `json:"level"`
	Platform    string          `json:"platform"`
	Logger      string          `json:"logger"`
	Transaction string          `json:"transaction"`
	ServerName  string          `json:"server_name"`
	Release     string          `json:"release"`
	Environment string          `json:"environment"`
	Message     json.RawMessage `json:"message"`
	LogEntry    *struct {
		Formatted string `json:"formatted"`
		Message   string `json:"message"`
	} `json:"logentry"`
	SDK *struct {
		Name    string `json:"name"`
		Version string `json:"version"`
	} `json:"sdk"`
	User *struct {
		ID       any    `json:"id"`
		Email    string `json:"email"`
		Username string `json:"username"`
	} `json:"user"`
	Request *struct {
		URL    string `json:"url"`
		Method string `json:"method"`
	} `json:"request"`
	Tags     any `json:"tags"`
	Contexts struct {
		App *struct {
			AppName  string `json:"app_name"`
			AppBuild any    `json:"app_build"`
		} `json:"app"`
		OS *struct {
			Name    string `json:"name"`
			Version string `json:"version"`
		} `json:"os"`
		Device *struct {
			ID    string `json:"id"`
			Name  string `json:"name"`
			Model string `json:"model"`
		} `json:"device"`
	} `json:"contexts"`
	Exception *struct {
		Values []sentryException `json:"values"`
	} `json:"exception"`
	Breadcrumbs sentryBreadcrumbs `json:"breadcrumbs"`
}

// sentryBreadcrumbs takes both shapes SDKs send: {"values": [...]} and a bare
// array. A bad crumb list never costs the event.
type sentryBreadcrumbs struct {
	Values []sentryBreadcrumb
}

func (b *sentryBreadcrumbs) UnmarshalJSON(data []byte) error {
	b.Values = nil
	data = bytes.TrimSpace(data)
	if len(data) == 0 || data[0] == 'n' {
		return nil
	}
	if data[0] == '[' {
		if err := json.Unmarshal(data, &b.Values); err != nil {
			b.Values = nil
		}
		return nil
	}
	var wrapped struct {
		Values []sentryBreadcrumb `json:"values"`
	}
	if err := json.Unmarshal(data, &wrapped); err == nil {
		b.Values = wrapped.Values
	}
	return nil
}

type sentryException struct {
	Type       string `json:"type"`
	Value      string `json:"value"`
	Stacktrace *struct {
		Frames []sentryFrame `json:"frames"`
	} `json:"stacktrace"`
}

type sentryFrame struct {
	Function string `json:"function"`
	Filename string `json:"filename"`
	AbsPath  string `json:"abs_path"`
	Module   string `json:"module"`
	LineNo   int    `json:"lineno"`
	ColNo    int    `json:"colno"`
	InApp    *bool  `json:"in_app"`
}

type sentryBreadcrumb struct {
	Timestamp json.RawMessage `json:"timestamp"`
	Type      string          `json:"type"`
	Category  string          `json:"category"`
	Level     string          `json:"level"`
	Message   string          `json:"message"`
	Data      map[string]any  `json:"data"`
}

// sentryIDString turns a string or numeric ID into text. SDKs send both.
func sentryIDString(v any) string {
	switch id := v.(type) {
	case string:
		return strings.TrimSpace(id)
	case float64:
		return strconv.FormatFloat(id, 'f', -1, 64)
	}
	return ""
}

func extractSentryKey(r *http.Request) string {
	if auth := r.Header.Get("X-Sentry-Auth"); auth != "" {
		// Format: "Sentry sentry_version=7, sentry_key=abc123, ..."
		trimmed := strings.TrimSpace(auth)
		if len(trimmed) >= 7 && strings.EqualFold(trimmed[:7], "sentry ") {
			trimmed = trimmed[7:]
		}
		for _, part := range strings.Split(trimmed, ",") {
			k, v, ok := strings.Cut(strings.TrimSpace(part), "=")
			if ok && strings.TrimSpace(k) == "sentry_key" {
				return strings.TrimSpace(v)
			}
		}
	}
	if q := strings.TrimSpace(r.URL.Query().Get("sentry_key")); q != "" {
		return q
	}
	if user, _, ok := r.BasicAuth(); ok && strings.TrimSpace(user) != "" {
		return strings.TrimSpace(user)
	}
	return ""
}

func readSentryBody(r *http.Request, maxBytes int64) ([]byte, bool, error) {
	var reader io.Reader = r.Body
	enc := strings.ToLower(strings.TrimSpace(r.Header.Get("Content-Encoding")))
	switch enc {
	case "gzip":
		gz, err := gzip.NewReader(io.LimitReader(r.Body, maxBytes+1))
		if err != nil {
			return nil, false, err
		}
		defer gz.Close()
		reader = gz
	case "deflate":
		zr, err := zlib.NewReader(io.LimitReader(r.Body, maxBytes+1))
		if err != nil {
			return nil, false, err
		}
		defer zr.Close()
		reader = zr
	}
	data, err := io.ReadAll(io.LimitReader(reader, maxBytes+1))
	if err != nil {
		return nil, false, err
	}
	if int64(len(data)) > maxBytes {
		return nil, true, nil
	}
	return data, false, nil
}

func parseSentryTimestamp(raw json.RawMessage, fallbackMs int64) int64 {
	s := strings.TrimSpace(string(raw))
	if s == "" || s == "null" {
		return fallbackMs
	}
	if strings.HasPrefix(s, `"`) {
		var str string
		if err := json.Unmarshal(raw, &str); err == nil {
			if t, err := time.Parse(time.RFC3339Nano, str); err == nil {
				return t.UnixMilli()
			}
			if t, err := time.Parse(time.RFC3339, str); err == nil {
				return t.UnixMilli()
			}
			if f, err := strconv.ParseFloat(str, 64); err == nil && f > 0 {
				return int64(f * 1000)
			}
		}
		return fallbackMs
	}
	if f, err := strconv.ParseFloat(s, 64); err == nil && f > 0 {
		return int64(f * 1000)
	}
	return fallbackMs
}

func parseSentryMessage(ev *sentryEventPayload) string {
	if ev.LogEntry != nil {
		if strings.TrimSpace(ev.LogEntry.Formatted) != "" {
			return ev.LogEntry.Formatted
		}
		if strings.TrimSpace(ev.LogEntry.Message) != "" {
			return ev.LogEntry.Message
		}
	}
	raw := strings.TrimSpace(string(ev.Message))
	if raw == "" || raw == "null" {
		return ""
	}
	var s string
	if json.Unmarshal(ev.Message, &s) == nil {
		return s
	}
	var obj struct {
		Formatted string `json:"formatted"`
		Message   string `json:"message"`
	}
	if json.Unmarshal(ev.Message, &obj) == nil {
		if obj.Formatted != "" {
			return obj.Formatted
		}
		if obj.Message != "" {
			return obj.Message
		}
	}
	return ""
}

func parseSentryTags(raw any) map[string]string {
	if raw == nil {
		return nil
	}
	out := map[string]string{}
	switch v := raw.(type) {
	case map[string]any:
		for k, val := range v {
			if val == nil {
				continue
			}
			out[k] = fmt.Sprint(val)
		}
	case []any:
		for _, pair := range v {
			arr, ok := pair.([]any)
			if !ok || len(arr) < 2 {
				continue
			}
			out[fmt.Sprint(arr[0])] = fmt.Sprint(arr[1])
		}
	}
	return out
}

// isBareDartFile reports a .dart path with no scheme, such as
// "widgets/framework.dart".
func isBareDartFile(file string) bool {
	return strings.HasSuffix(file, ".dart") && !strings.Contains(file, ":")
}

func formatSentryStack(values []sentryException) string {
	if len(values) == 0 {
		return ""
	}
	// Sentry sends chained exceptions oldest-first; primary is the last entry.
	var b strings.Builder
	writeFrames := func(frames []sentryFrame) {
		idx := 0
		for i := len(frames) - 1; i >= 0; i-- {
			f := frames[i]
			fn := strings.TrimSpace(f.Function)
			if fn == "" {
				fn = "<anonymous>"
			}
			file := strings.TrimSpace(f.Filename)
			if file == "" {
				file = strings.TrimSpace(f.AbsPath)
			}
			if file == "" {
				file = strings.TrimSpace(f.Module)
			}
			loc := file
			if f.LineNo > 0 {
				if f.ColNo > 0 {
					loc = fmt.Sprintf("%s:%d:%d", file, f.LineNo, f.ColNo)
				} else {
					loc = fmt.Sprintf("%s:%d", file, f.LineNo)
				}
			}
			// Dart frames that Sentry marks as not the app's own are the
			// framework's. Name them so grouping skips them. Other SDKs' frames
			// stay as sent.
			if f.InApp != nil && !*f.InApp && isBareDartFile(file) {
				loc = "package:flutter/" + strings.TrimPrefix(loc, "/")
			}
			if b.Len() > 0 {
				b.WriteByte('\n')
			}
			fmt.Fprintf(&b, "#%d      %s (%s)", idx, fn, loc)
			idx++
		}
	}
	primary := values[len(values)-1]
	if primary.Stacktrace != nil {
		writeFrames(primary.Stacktrace.Frames)
	}
	for i := len(values) - 2; i >= 0; i-- {
		ex := values[i]
		if b.Len() > 0 {
			b.WriteByte('\n')
		}
		fmt.Fprintf(&b, "Caused by: %s: %s", ex.Type, ex.Value)
		if ex.Stacktrace != nil {
			writeFrames(ex.Stacktrace.Frames)
		}
	}
	return b.String()
}

func mapSentryCrumb(cb sentryBreadcrumb, fallbackMs int64) reportCrumb {
	kind := "log"
	cat := strings.ToLower(cb.Category + " " + cb.Type)
	switch {
	case strings.Contains(cat, "http") || strings.Contains(cat, "fetch") || strings.Contains(cat, "xhr"):
		kind = "request"
	case strings.Contains(cat, "navigation") || strings.Contains(cat, "route"):
		kind = "route"
	case strings.Contains(cat, "error") || strings.Contains(cat, "exception"):
		kind = "error"
	}
	level := "info"
	switch strings.ToLower(cb.Level) {
	case "warning", "warn":
		level = "warn"
	case "error", "fatal", "critical":
		level = "error"
	}
	text := strings.TrimSpace(cb.Message)
	if text == "" && len(cb.Data) > 0 {
		if raw, err := json.Marshal(cb.Data); err == nil {
			text = string(raw)
		}
	}
	if cb.Category != "" && text != "" && !strings.HasPrefix(text, "[") {
		text = "[" + cb.Category + "] " + text
	}
	return reportCrumb{
		Time:  parseSentryTimestamp(cb.Timestamp, fallbackMs),
		Kind:  kind,
		Level: level,
		Text:  text,
	}
}

func sentryToStoredEvent(project string, raw []byte, nowMs int64) (storedEvent, string, bool) {
	var ev sentryEventPayload
	if err := json.Unmarshal(raw, &ev); err != nil {
		return storedEvent{}, "", false
	}
	eventID := strings.TrimSpace(ev.EventID)
	if eventID == "" {
		eventID = randomHexID()
	}
	ts := parseSentryTimestamp(ev.Timestamp, nowMs)

	errType := ""
	errMsg := ""
	stack := ""
	if ev.Exception != nil && len(ev.Exception.Values) > 0 {
		primary := ev.Exception.Values[len(ev.Exception.Values)-1]
		errType = strings.TrimSpace(primary.Type)
		errMsg = strings.TrimSpace(primary.Value)
		stack = formatSentryStack(ev.Exception.Values)
	}
	if errMsg == "" {
		errMsg = strings.TrimSpace(parseSentryMessage(&ev))
	}
	if errType == "" {
		lvl := strings.ToLower(strings.TrimSpace(ev.Level))
		if lvl == "" {
			errType = "Error"
		} else {
			errType = strings.ToUpper(lvl[:1]) + lvl[1:]
		}
	}
	if errType == "" && errMsg == "" {
		return storedEvent{}, "", false
	}

	tags := parseSentryTags(ev.Tags)
	if tags == nil {
		tags = map[string]string{}
	}
	if ev.Environment != "" {
		tags["environment"] = ev.Environment
	}
	if ev.Level != "" {
		tags["level"] = ev.Level
	}
	if ev.Platform != "" {
		tags["platform"] = ev.Platform
	}

	crumbs := make([]reportCrumb, 0, len(ev.Breadcrumbs.Values))
	for _, cb := range ev.Breadcrumbs.Values {
		crumbs = append(crumbs, mapSentryCrumb(cb, ts))
	}

	var app reportApp
	app.Version = strings.TrimSpace(ev.Release)
	if ev.Contexts.App != nil {
		app.Name = strings.TrimSpace(ev.Contexts.App.AppName)
		if ev.Contexts.App.AppBuild != nil {
			app.Build = fmt.Sprint(ev.Contexts.App.AppBuild)
		}
	}

	var dev reportDevice
	if ev.Contexts.OS != nil {
		dev.OS = strings.TrimSpace(ev.Contexts.OS.Name)
		dev.OSVersion = strings.TrimSpace(ev.Contexts.OS.Version)
	}
	if ev.Contexts.Device != nil {
		dev.ID = strings.TrimSpace(ev.Contexts.Device.ID)
		dev.Name = strings.TrimSpace(ev.Contexts.Device.Model)
		if dev.Name == "" {
			dev.Name = strings.TrimSpace(ev.Contexts.Device.Name)
		}
	}
	if dev.Name == "" {
		dev.Name = strings.TrimSpace(ev.ServerName)
	}

	user := ""
	if ev.User != nil {
		user = sentryIDString(ev.User.ID)
		if user == "" {
			user = strings.TrimSpace(ev.User.Email)
		}
		if user == "" {
			user = strings.TrimSpace(ev.User.Username)
		}
	}
	if dev.ID == "" {
		if user != "" {
			dev.ID = user
		} else {
			dev.ID = strings.TrimSpace(ev.ServerName)
		}
	}

	route := strings.TrimSpace(ev.Transaction)
	if route == "" && ev.Request != nil {
		route = strings.TrimSpace(ev.Request.URL)
	}

	var sdk reportSDK
	if ev.SDK != nil {
		sdk.Name = strings.TrimSpace(ev.SDK.Name)
		sdk.Version = strings.TrimSpace(ev.SDK.Version)
	} else {
		sdk.Name = "sentry-sdk"
	}

	cutAll(maxReportNameLen, &project, &sdk.Name, &sdk.Version,
		&app.Name, &app.Version, &app.Build,
		&dev.ID, &dev.Name, &dev.OS, &dev.OSVersion, &user)

	re := reportEvent{
		ID:      cut(eventID, maxReportNameLen),
		Time:    ts,
		Count:   1,
		Kind:    "error",
		Source:  "sentry",
		Type:    errType,
		Message: errMsg,
		Stack:   stack,
		Route:   route,
		Crumbs:  crumbs,
		Tags:    tags,
	}
	if !cleanEvent(&re, nowMs) {
		return storedEvent{}, "", false
	}
	return storedEvent{
		reportEvent: re,
		Project:     project,
		App:         app,
		Device:      dev,
		User:        user,
		SDK:         sdk,
	}, re.ID, true
}

func parseSentryEnvelopeEvents(data []byte) ([]json.RawMessage, error) {
	// Skip envelope header line.
	pos := bytes.IndexByte(data, '\n')
	if pos < 0 {
		return nil, nil
	}
	rest := data[pos+1:]
	var events []json.RawMessage
	for len(rest) > 0 {
		// Skip blank lines between items.
		if rest[0] == '\n' || rest[0] == '\r' {
			rest = rest[1:]
			continue
		}
		nl := bytes.IndexByte(rest, '\n')
		var headerLine []byte
		if nl < 0 {
			headerLine = rest
			rest = nil
		} else {
			headerLine = rest[:nl]
			rest = rest[nl+1:]
		}
		var hdr struct {
			Type   string `json:"type"`
			Length *int   `json:"length"`
		}
		if err := json.Unmarshal(bytes.TrimSpace(headerLine), &hdr); err != nil {
			return events, err
		}
		var payload []byte
		if hdr.Length != nil && *hdr.Length >= 0 {
			n := *hdr.Length
			if n > len(rest) {
				n = len(rest)
			}
			payload = rest[:n]
			rest = rest[n:]
			if len(rest) > 0 && rest[0] == '\r' {
				rest = rest[1:]
			}
			if len(rest) > 0 && rest[0] == '\n' {
				rest = rest[1:]
			}
		} else {
			pnl := bytes.IndexByte(rest, '\n')
			if pnl < 0 {
				payload = rest
				rest = nil
			} else {
				payload = rest[:pnl]
				rest = rest[pnl+1:]
			}
		}
		if hdr.Type == "event" && len(bytes.TrimSpace(payload)) > 0 {
			events = append(events, json.RawMessage(bytes.TrimSpace(payload)))
		}
	}
	return events, nil
}

func registerSentryIngest(
	e *echo.Echo,
	settings *settingsStore,
	reports *reportStore,
	ingest ingestAuth,
	trust proxyTrust,
	webhooks *webhookManager,
	symbols *symbolStore,
) {
	limiter := newRateLimiter(maxReportPostsPerMin)

	handle := func(c echo.Context, isEnvelope bool) error {
		if wait := limiter.allow(clientAddress(c.Request(), trust)); wait > 0 {
			header := c.Response().Header()
			header.Set("Retry-After", strconv.Itoa(int(math.Ceil(wait.Seconds()))))
			header.Add("Access-Control-Expose-Headers", "Retry-After")
			return settingsError(c, http.StatusTooManyRequests, "RATE_LIMITED", "Too many reports from this address")
		}
		project := strings.TrimSpace(c.Param("project"))
		if project == "" {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Project is required")
		}
		if !ingest.allowed(project, extractSentryKey(c.Request())) {
			return settingsError(c, http.StatusUnauthorized, "INGEST_KEY_REQUIRED", "Valid Sentry DSN key required")
		}
		body, tooBig, err := readSentryBody(c.Request(), maxReportRequestBytes)
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Could not read Sentry payload")
		}
		if tooBig {
			return settingsError(c, http.StatusRequestEntityTooLarge, "REPORT_TOO_LARGE", "Payload exceeds limit")
		}
		doc, err := settings.load()
		if err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Settings unavailable")
		}
		on := reportsFor(doc, project)
		if !isOn(on.Errors) {
			return settingsError(c, http.StatusForbidden, "REPORTS_OFF", "Error reports are switched off for this project")
		}

		var rawEvents []json.RawMessage
		if isEnvelope {
			rawEvents, err = parseSentryEnvelopeEvents(body)
			if err != nil {
				return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Malformed Sentry envelope")
			}
		} else {
			if trimmed := bytes.TrimSpace(body); len(trimmed) > 0 {
				if !json.Valid(trimmed) {
					return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Malformed Sentry event")
				}
				rawEvents = []json.RawMessage{json.RawMessage(trimmed)}
			}
		}

		nowMs := reports.now().UnixMilli()
		var events []storedEvent
		lastID := ""
		for _, raw := range rawEvents {
			if len(events) >= maxReportEvents {
				break
			}
			se, id, ok := sentryToStoredEvent(project, raw, nowMs)
			if !ok {
				continue
			}
			if symbols != nil && se.Stack != "" {
				se.Stack = symbols.symbolicate(project, se.App.Version, strings.ToLower(se.Device.OS), se.Stack)
			}
			events = append(events, se)
			lastID = id
		}
		if len(events) > 0 {
			_, alerts, issueIDs, err := reports.addWithAlertsAndIDs(events)
			if err != nil {
				return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not store report")
			}
			for _, alert := range alerts {
				webhooks.emitIssue(alert)
			}
			webhooks.evaluateThresholds(issueIDs, project, reports.recentEventCount)
		}
		return c.JSON(http.StatusOK, map[string]string{"id": lastID})
	}

	e.POST("/api/:project/envelope/", func(c echo.Context) error { return handle(c, true) })
	e.POST("/api/:project/envelope", func(c echo.Context) error { return handle(c, true) })
	e.POST("/api/:project/store/", func(c echo.Context) error { return handle(c, false) })
	e.POST("/api/:project/store", func(c echo.Context) error { return handle(c, false) })
}
