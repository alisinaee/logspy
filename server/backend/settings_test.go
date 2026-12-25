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
	"github.com/labstack/echo/v4"
)

type settingsPaths struct {
	settings string
	history  string
	privacy  string
}

type settingsReply struct {
	Code    string       `json:"code"`
	Success bool         `json:"success"`
	Message string       `json:"message"`
	Data    settingsView `json:"data"`
}

type historyReply struct {
	Code    string             `json:"code"`
	Success bool               `json:"success"`
	Data    []settingsRevision `json:"data"`
}

func tempSettingsPaths(t *testing.T) settingsPaths {
	t.Helper()
	dir := filepath.Join(t.TempDir(), "data")
	return settingsPaths{
		settings: filepath.Join(dir, "settings.json"),
		history:  filepath.Join(dir, "settings-history.json"),
		privacy:  filepath.Join(dir, "privacy-policy.json"),
	}
}

func newSettingsServer(cfg *config.Config, p settingsPaths) *echo.Echo {
	e := echo.New()
	store := newSettingsStore(p.settings, p.history, p.privacy)
	registerSettings(e, cfg, store)
	registerPrivacyPolicyWithStore(e, cfg, store)
	return e
}

func callRaw(e *echo.Echo, method, target, auth, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(method, target, strings.NewReader(body))
	if auth != "" {
		req.Header.Set("Authorization", auth)
	}
	rec := httptest.NewRecorder()
	e.ServeHTTP(rec, req)
	return rec
}

func callSettings(t *testing.T, e *echo.Echo, method, target, auth, body string) (int, settingsReply, *httptest.ResponseRecorder) {
	t.Helper()
	rec := callRaw(e, method, target, auth, body)
	var out settingsReply
	if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
		t.Fatalf("bad settings response %q: %v", rec.Body.String(), err)
	}
	return rec.Code, out, rec
}

func callHistory(t *testing.T, e *echo.Echo, auth string) (int, historyReply, *httptest.ResponseRecorder) {
	t.Helper()
	rec := callRaw(e, http.MethodGet, settingsHistoryRoute, auth, "")
	var out historyReply
	if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil {
		t.Fatalf("bad history response %q: %v", rec.Body.String(), err)
	}
	return rec.Code, out, rec
}

func fullSettingsPayload(version int, note string) string {
	return fmt.Sprintf(`{
		"version": %d,
		"note": %q,
		"settings": {
			"privacy": {
				"headers": ["x-token", "X-Token"],
				"keys": ["iban", "IBAN"],
				"patterns": ["jwt", "phone", "jwt"],
				"maxBodyBytes": 500000,
				"bodyPreviewBytes": 65536,
				"urlLimits": {"/export": 10000, "/upload": 0}
			},
			"capture": {
				"print": true,
				"debugPrint": false,
				"errors": true,
				"network": true,
				"ioHttpClient": false,
				"routes": true,
				"storage": true,
				"ignoreUrls": ["/health", "/health", "/metrics"]
			},
			"tracking": {
				"mode": "on-demand",
				"keepLastRun": true,
				"remoteControl": true,
				"timeZone": "UTC+03:30"
			},
			"ui": {
				"showButton": true,
				"title": "QA Inspector",
				"followAppTheme": true,
				"openWithTwoFingerHold": true,
				"button": {
					"label": "QA",
					"size": 48,
					"idleOpacity": 0.65,
					"alignment": "left-bottom"
				},
				"tabs": ["errors", "network", "errors"],
				"hiddenMenuItems": ["debugLink", "debugLink"]
			},
			"theme": {
				"preset": "light",
				"accent": "#2563EB",
				"radius": 12,
				"fontFamily": "Inter",
				"monoFontFamily": "JetBrainsMono"
			},
			"strings": {
				"textDirection": "rtl",
				"overrides": {"viewLogs": "Open Logs"},
				"terms": {"page": "Screen"}
			}
		},
		"projects": {}
	}`, version, note)
}

func TestSettingsFreshGet(t *testing.T) {
	for _, editable := range []bool{false, true} {
		t.Run(fmt.Sprintf("editable=%t", editable), func(t *testing.T) {
			cfg := &config.Config{}
			if editable {
				cfg = withPassword()
			}
			e := newSettingsServer(cfg, tempSettingsPaths(t))
			auth := ""
			if editable {
				auth = "Bearer " + token(t, cfg)
			}
			status, out, rec := callSettings(t, e, http.MethodGet, settingsRoute, auth, "")
			if status != http.StatusOK || !out.Success {
				t.Fatalf("GET status=%d body=%s", status, rec.Body.String())
			}
			if got := rec.Header().Get("Cache-Control"); got != "no-store" {
				t.Fatalf("Cache-Control=%q, want no-store", got)
			}
			if out.Data.Version != 0 || out.Data.Editable != editable || out.Data.HistoryCount != 0 {
				t.Fatalf("unexpected metadata: %+v", out.Data)
			}
			raw := rec.Body.String()
			for _, want := range []string{
				`"headers":[]`,
				`"keys":[]`,
				`"patterns":[]`,
				`"urlLimits":{}`,
				`"ignoreUrls":[]`,
				`"hiddenMenuItems":[]`,
				`"overrides":{}`,
				`"terms":{}`,
				`"projects":{}`,
				`"maxBodyBytes":null`,
				`"bodyPreviewBytes":null`,
				`"tabs":null`,
				`"historyCount":0`,
			} {
				if !strings.Contains(raw, want) {
					t.Errorf("missing %s in %s", want, raw)
				}
			}

			hStatus, hOut, hRec := callHistory(t, e, auth)
			if hStatus != http.StatusOK || !hOut.Success || len(hOut.Data) != 0 {
				t.Fatalf("history status=%d body=%s", hStatus, hRec.Body.String())
			}
			if got := hRec.Header().Get("Cache-Control"); got != "no-store" {
				t.Fatalf("history Cache-Control=%q, want no-store", got)
			}
			if !strings.Contains(hRec.Body.String(), `"data":[]`) {
				t.Fatalf("expected non-null empty array in %s", hRec.Body.String())
			}
		})
	}
}

func TestSettingsAuth(t *testing.T) {
	useStringKeys(t, nil)
	cases := []struct {
		name, auth, code string
		cfg              *config.Config
		status           int
	}{
		{"no password", "", "PASSWORD_REQUIRED", &config.Config{}, 403},
		{"no password with token", "Bearer whatever", "PASSWORD_REQUIRED", &config.Config{}, 403},
		{"empty password", "", "PASSWORD_REQUIRED", &config.Config{AuthConfig: &config.AuthConfig{}}, 403},
		{"missing token", "", "MISSING_TOKEN", withPassword(), 401},
		{"invalid token", "Bearer wrong", "EXPIRED_OR_INVALID_TOKEN", withPassword(), 401},
		{"wrong scheme", "Basic abc", "INVALID_TOKEN_FORMAT", withPassword(), 401},
	}

	for _, tc := range cases {
		t.Run("PUT/"+tc.name, func(t *testing.T) {
			p := tempSettingsPaths(t)
			e := newSettingsServer(tc.cfg, p)
			status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, tc.auth, fullSettingsPayload(0, "auth"))
			if status != tc.status || out.Code != tc.code || out.Success {
				t.Fatalf("PUT got %d %+v", status, out)
			}
			if _, err := os.Stat(p.settings); !os.IsNotExist(err) {
				t.Fatal("refused PUT wrote settings file")
			}
		})
		t.Run("ROLLBACK/"+tc.name, func(t *testing.T) {
			p := tempSettingsPaths(t)
			e := newSettingsServer(tc.cfg, p)
			status, out, _ := callSettings(t, e, http.MethodPost, settingsRollbackRoute, tc.auth, `{"version":0,"targetVersion":1}`)
			if status != tc.status || out.Code != tc.code || out.Success {
				t.Fatalf("ROLLBACK got %d %+v", status, out)
			}
		})
	}

	t.Run("history requires auth when password set", func(t *testing.T) {
		cfg := withPassword()
		e := newSettingsServer(cfg, tempSettingsPaths(t))
		for _, tc := range []struct {
			auth, code string
		}{
			{"", "MISSING_TOKEN"},
			{"Bearer wrong", "EXPIRED_OR_INVALID_TOKEN"},
		} {
			status, out, _ := callHistory(t, e, tc.auth)
			if status != 401 || out.Code != tc.code || out.Success {
				t.Fatalf("history auth=%q got %d %+v", tc.auth, status, out)
			}
		}
		status, out, _ := callHistory(t, e, "Bearer "+token(t, cfg))
		if status != 200 || !out.Success {
			t.Fatalf("history valid token got %d %+v", status, out)
		}
	})

	t.Run("PUT valid token succeeds and deduplicates", func(t *testing.T) {
		cfg := withPassword()
		e := newSettingsServer(cfg, tempSettingsPaths(t))
		status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, "Bearer "+token(t, cfg), fullSettingsPayload(0, "initial"))
		if status != 200 || !out.Success || out.Data.Version != 1 || out.Data.HistoryCount != 1 {
			t.Fatalf("PUT got %d %+v", status, out)
		}
		if len(out.Data.Settings.Privacy.Headers) != 1 ||
			len(out.Data.Settings.Privacy.Keys) != 1 ||
			len(out.Data.Settings.Privacy.Patterns) != 2 ||
			len(out.Data.Settings.Capture.IgnoreURLs) != 2 ||
			len(*out.Data.Settings.UI.Tabs) != 2 ||
			len(out.Data.Settings.UI.HiddenMenuItems) != 1 {
			t.Fatalf("expected deduplicated lists, got %+v", out.Data.Settings)
		}
	})
}

func TestSettingsValidation(t *testing.T) {
	useStringKeys(t, nil)
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	p := tempSettingsPaths(t)
	e := newSettingsServer(cfg, p)

	wrap := func(settingsJSON string) string {
		return complete(fmt.Sprintf(`{"version":0,"settings":%s}`, settingsJSON))
	}
	manyNames := func(n int) string {
		items := make([]string, n)
		for i := range items {
			items[i] = fmt.Sprintf(`"n%d"`, i)
		}
		return "[" + strings.Join(items, ",") + "]"
	}
	manyMapInt := func(n int) string {
		items := make([]string, n)
		for i := range items {
			items[i] = fmt.Sprintf(`"/u%d":10`, i)
		}
		return "{" + strings.Join(items, ",") + "}"
	}
	manyOverrides := func(n int) string {
		items := make([]string, n)
		for i := range items {
			items[i] = fmt.Sprintf(`"k%d":"v"`, i)
		}
		return "{" + strings.Join(items, ",") + "}"
	}
	manyTerms := func(n int) string {
		items := make([]string, n)
		for i := range items {
			items[i] = fmt.Sprintf(`"t%d":"v"`, i)
		}
		return "{" + strings.Join(items, ",") + "}"
	}
	manyProjects := func(n int) string {
		items := make([]string, n)
		for i := range items {
			items[i] = fmt.Sprintf(`"p%d":{}`, i)
		}
		return "{" + strings.Join(items, ",") + "}"
	}

	invalidCases := map[string]string{
		"empty body":                 ``,
		"invalid json":               `{`,
		"null body":                  `null`,
		"trailing garbage":           fullSettingsPayload(0, "") + `x`,
		"missing version":            `{"settings":{}}`,
		"negative version":           `{"version":-1,"settings":{}}`,
		"fractional version":         `{"version":0.5,"settings":{}}`,
		"missing settings":           `{"version":0}`,
		"null settings":              `{"version":0,"settings":null}`,
		"note too long":              fmt.Sprintf(`{"version":0,"note":%q,"settings":{}}`, strings.Repeat("a", 201)),
		"invalid header name":        wrap(`{"privacy":{"headers":["bad header"]}}`),
		"header too long":            wrap(fmt.Sprintf(`{"privacy":{"headers":[%q]}}`, strings.Repeat("a", 65))),
		"too many headers":           wrap(fmt.Sprintf(`{"privacy":{"headers":%s}}`, manyNames(101))),
		"invalid key name":           wrap(`{"privacy":{"keys":["bad/key"]}}`),
		"unknown pattern":            wrap(`{"privacy":{"patterns":["unknown"]}}`),
		"maxBodyBytes negative":      wrap(`{"privacy":{"maxBodyBytes":-1}}`),
		"maxBodyBytes too large":     wrap(`{"privacy":{"maxBodyBytes":2097153}}`),
		"bodyPreviewBytes negative":  wrap(`{"privacy":{"bodyPreviewBytes":-1}}`),
		"bodyPreviewBytes too large": wrap(`{"privacy":{"bodyPreviewBytes":2097153}}`),
		"urlLimits empty key":        wrap(`{"privacy":{"urlLimits":{"   ":10}}}`),
		"urlLimits long key":         wrap(fmt.Sprintf(`{"privacy":{"urlLimits":{%q:10}}}`, strings.Repeat("u", 201))),
		"urlLimits negative value":   wrap(`{"privacy":{"urlLimits":{"/a":-1}}}`),
		"urlLimits large value":      wrap(`{"privacy":{"urlLimits":{"/a":2097153}}}`),
		"urlLimits too many":         wrap(fmt.Sprintf(`{"privacy":{"urlLimits":%s}}`, manyMapInt(51))),
		"ignoreUrls blank":           wrap(`{"capture":{"ignoreUrls":["   "]}}`),
		"ignoreUrls too long":        wrap(fmt.Sprintf(`{"capture":{"ignoreUrls":[%q]}}`, strings.Repeat("u", 201))),
		"ignoreUrls too many":        wrap(fmt.Sprintf(`{"capture":{"ignoreUrls":%s}}`, manyNames(101))),
		"invalid tracking mode":      wrap(`{"tracking":{"mode":"manual"}}`),
		"invalid timeZone offset":    wrap(`{"tracking":{"timeZone":"UTC+15:00"}}`),
		"invalid timeZone minutes":   wrap(`{"tracking":{"timeZone":"UTC+03:60"}}`),
		"invalid timeZone short":     wrap(`{"tracking":{"timeZone":"UTC+3:30"}}`),
		"invalid timeZone named":     wrap(`{"tracking":{"timeZone":"America/New_York"}}`),
		"invalid timeZone case":      wrap(`{"tracking":{"timeZone":"LOCAL"}}`),
		"ui title too long":          wrap(fmt.Sprintf(`{"ui":{"title":%q}}`, strings.Repeat("t", 49))),
		"button label blank":         wrap(`{"ui":{"button":{"label":"  "}}}`),
		"button label too long":      wrap(`{"ui":{"button":{"label":"1234567"}}}`),
		"button size too small":      wrap(`{"ui":{"button":{"size":35.9}}}`),
		"button size too large":      wrap(`{"ui":{"button":{"size":80.1}}}`),
		"idleOpacity too small":      wrap(`{"ui":{"button":{"idleOpacity":0.09}}}`),
		"idleOpacity too large":      wrap(`{"ui":{"button":{"idleOpacity":1.01}}}`),
		"invalid alignment":          wrap(`{"ui":{"button":{"alignment":"center"}}}`),
		"empty tabs list":            wrap(`{"ui":{"tabs":[]}}`),
		"invalid tab id":             wrap(`{"ui":{"tabs":["console","nope"]}}`),
		"invalid hidden menu item":   wrap(`{"ui":{"hiddenMenuItems":["nope"]}}`),
		"invalid theme preset":       wrap(`{"theme":{"preset":"neon"}}`),
		"invalid accent name":        wrap(`{"theme":{"accent":"red"}}`),
		"invalid accent short hex":   wrap(`{"theme":{"accent":"#256"}}`),
		"invalid accent 8-digit hex": wrap(`{"theme":{"accent":"#2563EBFF"}}`),
		"invalid accent non-hex":     wrap(`{"theme":{"accent":"#GGGGGG"}}`),
		"radius negative":            wrap(`{"theme":{"radius":-0.1}}`),
		"radius too large":           wrap(`{"theme":{"radius":24.1}}`),
		"fontFamily too long":        wrap(fmt.Sprintf(`{"theme":{"fontFamily":%q}}`, strings.Repeat("f", 65))),
		"monoFontFamily too long":    wrap(fmt.Sprintf(`{"theme":{"monoFontFamily":%q}}`, strings.Repeat("m", 65))),
		"invalid textDirection":      wrap(`{"strings":{"textDirection":"ttb"}}`),
		"overrides digit key":        wrap(`{"strings":{"overrides":{"1bad":"ok"}}}`),
		"overrides hyphen key":       wrap(`{"strings":{"overrides":{"bad-key":"ok"}}}`),
		"overrides value too long":   wrap(fmt.Sprintf(`{"strings":{"overrides":{"viewLogs":%q}}}`, strings.Repeat("x", 501))),
		"overrides too many":         wrap(fmt.Sprintf(`{"strings":{"overrides":%s}}`, manyOverrides(maxStringOverrides+1))),
		"terms blank key":            wrap(`{"strings":{"terms":{"  ":"ok"}}}`),
		"terms key too long":         wrap(fmt.Sprintf(`{"strings":{"terms":{%q:"ok"}}}`, strings.Repeat("k", 65))),
		"terms value too long":       wrap(fmt.Sprintf(`{"strings":{"terms":{"page":%q}}}`, strings.Repeat("v", 81))),
		"terms too many":             wrap(fmt.Sprintf(`{"strings":{"terms":%s}}`, manyTerms(41))),
		"invalid project name space": complete(`{"version":0,"settings":{},"projects":{"bad project":{}}}`),
		"invalid project name slash": complete(`{"version":0,"settings":{},"projects":{"../escape":{}}}`),
		"too many projects":          complete(fmt.Sprintf(`{"version":0,"settings":{},"projects":%s}`, manyProjects(51))),
		"invalid project override":   complete(`{"version":0,"settings":{},"projects":{"staging":{"theme":{"accent":"blue"}}}}`),
		"oversized body":             fullSettingsPayload(0, "") + strings.Repeat(" ", maxSettingsRequestBytes),
	}

	for name, raw := range invalidCases {
		t.Run(name, func(t *testing.T) {
			status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, raw)
			if status != http.StatusBadRequest || out.Code != "INVALID_SETTINGS" || out.Success {
				t.Errorf("%s: got %d %+v", name, status, out)
			}
		})
	}
	if _, err := os.Stat(p.settings); !os.IsNotExist(err) {
		t.Fatal("invalid PUT wrote settings file")
	}

	// Boundary values are accepted.
	boundary := fmt.Sprintf(`{
		"version": 0,
		"note": %q,
		"settings": {
			"privacy": {
				"headers": %s,
				"maxBodyBytes": 2097152,
				"bodyPreviewBytes": 0,
				"urlLimits": %s
			},
			"capture": {"ignoreUrls": %s},
			"tracking": {"timeZone": "local"},
			"ui": {
				"button": {"label": "123456", "size": 36, "idleOpacity": 0.1},
				"tabs": null
			},
			"theme": {"accent": "#2563eb", "radius": 0},
			"strings": {
				"overrides": %s,
				"terms": %s
			}
		}
	}`, strings.Repeat("n", 200), manyNames(100), manyMapInt(50), manyNames(100), manyOverrides(maxStringOverrides), manyTerms(40))
	status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(boundary))
	if status != http.StatusOK || !out.Success || out.Data.Version != 1 {
		t.Fatalf("boundary save failed: %d %+v", status, out)
	}

	upper := `{
		"version": 1,
		"settings": {
			"privacy": {"maxBodyBytes": 0, "bodyPreviewBytes": 2097152},
			"tracking": {"timeZone": "utc"},
			"ui": {"button": {"size": 80, "idleOpacity": 1.0}},
			"theme": {"radius": 24}
		}
	}`
	status, out, _ = callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(upper))
	if status != http.StatusOK || !out.Success || out.Data.Version != 2 {
		t.Fatalf("upper boundary save failed: %d %+v", status, out)
	}
}

func TestSettingsConcurrency(t *testing.T) {
	useStringKeys(t, nil)
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	p := tempSettingsPaths(t)
	e := newSettingsServer(cfg, p)

	status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, fullSettingsPayload(0, "v1"))
	if status != 200 || out.Data.Version != 1 {
		t.Fatalf("initial save: %d %+v", status, out)
	}
	for _, stale := range []int{0, 2} {
		status, out, _ = callSettings(t, e, http.MethodPut, settingsRoute, auth, fullSettingsPayload(stale, "stale"))
		if status != http.StatusConflict || out.Code != "VERSION_CONFLICT" {
			t.Fatalf("stale=%d got %d %+v", stale, status, out)
		}
	}

	// Race test on a fresh store with 30 concurrent writers and 30 concurrent readers.
	p2 := tempSettingsPaths(t)
	e2 := newSettingsServer(cfg, p2)
	const writers = 30
	statuses := make(chan int, writers)
	var wg sync.WaitGroup
	for i := 0; i < writers; i++ {
		wg.Add(2)
		go func() {
			defer wg.Done()
			code, _, _ := callSettings(t, e2, http.MethodPut, settingsRoute, auth, fullSettingsPayload(0, "race"))
			statuses <- code
		}()
		go func() {
			defer wg.Done()
			code, _, _ := callSettings(t, e2, http.MethodGet, settingsRoute, auth, "")
			if code != http.StatusOK {
				t.Errorf("GET during saves: %d", code)
			}
		}()
	}
	wg.Wait()
	close(statuses)

	counts := map[int]int{}
	for s := range statuses {
		counts[s]++
	}
	if counts[http.StatusOK] != 1 || counts[http.StatusConflict] != writers-1 {
		t.Fatalf("expected 1 OK and %d conflicts, got %v", writers-1, counts)
	}
	left, _ := filepath.Glob(filepath.Join(filepath.Dir(p2.settings), "*.tmp"))
	if len(left) != 0 {
		t.Fatalf("temp files left: %v", left)
	}
}

func TestSettingsProjectMerge(t *testing.T) {
	useStringKeys(t, nil)
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	e := newSettingsServer(cfg, tempSettingsPaths(t))

	payload := `{
		"version": 0,
		"settings": {
			"privacy": {
				"headers": ["X-Global"],
				"keys": ["secret"],
				"patterns": ["jwt"],
				"maxBodyBytes": 500000,
				"bodyPreviewBytes": 10000,
				"urlLimits": {"/shared": 20000, "/global": 5000}
			},
			"capture": {
				"print": true,
				"storage": false,
				"ignoreUrls": ["/health"]
			},
			"tracking": {
				"mode": "always",
				"remoteControl": true,
				"timeZone": "utc"
			},
			"ui": {
				"showButton": true,
				"title": "Global Title",
				"button": {"label": "GL", "size": 52},
				"tabs": ["console", "network"],
				"hiddenMenuItems": ["debugLink"]
			},
			"theme": {
				"preset": "dark",
				"accent": "#111111",
				"radius": 10
			},
			"strings": {
				"textDirection": "ltr",
				"overrides": {"viewLogs": "Global Logs", "clear": "Global Clear"},
				"terms": {"page": "Page", "api": "API"}
			}
		},
		"projects": {
			"staging": {
				"privacy": {
					"headers": ["x-global", "x-staging"],
					"keys": ["SECRET", "iban"],
					"patterns": ["jwt", "phone"],
					"maxBodyBytes": 800000,
					"bodyPreviewBytes": 4000,
					"urlLimits": {"/shared": 8000, "/staging": 1000}
				},
				"capture": {
					"print": false,
					"storage": true,
					"ignoreUrls": ["/health", "/metrics"]
				},
				"tracking": {
					"mode": "on-demand",
					"remoteControl": false,
					"timeZone": "UTC+03:30"
				},
				"ui": {
					"title": "Staging Title",
					"button": {"label": "ST"},
					"tabs": ["errors"],
					"hiddenMenuItems": ["upload"]
				},
				"theme": {
					"accent": "#2563EB"
				},
				"strings": {
					"textDirection": "rtl",
					"overrides": {"viewLogs": "Staging Logs", "search": "Find"},
					"terms": {"page": "Screen"}
				}
			},
			"strict-global-rc": {
				"privacy": {
					"maxBodyBytes": 100000
				},
				"capture": {
					"storage": false
				},
				"tracking": {
					"remoteControl": true
				}
			}
		}
	}`

	status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(payload))
	if status != 200 || out.Data.Version != 1 {
		t.Fatalf("save: %d %+v", status, out)
	}
	if len(out.Data.Projects) != 2 {
		t.Fatalf("expected 2 projects on global PUT response, got %d", len(out.Data.Projects))
	}

	// Global GET still exposes projects map.
	status, globalOut, _ := callSettings(t, e, http.MethodGet, settingsRoute, auth, "")
	if status != 200 || len(globalOut.Data.Projects) != 2 {
		t.Fatalf("global GET: %d %+v", status, globalOut)
	}

	// ?project=staging applies strictest-wins and override rules and leaves projects out.
	status, staging, rec := callSettings(t, e, http.MethodGet, settingsRoute+"?project=staging", "", "")
	if status != 200 {
		t.Fatalf("staging GET: %d %s", status, rec.Body.String())
	}
	if strings.Contains(rec.Body.String(), `"projects"`) {
		t.Fatalf("expected no projects in %s", rec.Body.String())
	}
	s := staging.Data.Settings
	assertSliceEqual(t, "privacy.headers", s.Privacy.Headers, []string{"X-Global", "x-staging"})
	assertSliceEqual(t, "privacy.keys", s.Privacy.Keys, []string{"secret", "iban"})
	assertSliceEqual(t, "privacy.patterns", s.Privacy.Patterns, []string{"jwt", "phone"})
	if s.Privacy.MaxBodyBytes == nil || *s.Privacy.MaxBodyBytes != 500000 {
		t.Fatalf("maxBodyBytes strictest-wins failed: %v", s.Privacy.MaxBodyBytes)
	}
	if s.Privacy.BodyPreviewBytes == nil || *s.Privacy.BodyPreviewBytes != 4000 {
		t.Fatalf("bodyPreviewBytes strictest-wins failed: %v", s.Privacy.BodyPreviewBytes)
	}
	if s.Privacy.URLLimits["/shared"] != 8000 || s.Privacy.URLLimits["/global"] != 5000 || s.Privacy.URLLimits["/staging"] != 1000 {
		t.Fatalf("urlLimits merge failed: %+v", s.Privacy.URLLimits)
	}
	assertSliceEqual(t, "capture.ignoreUrls", s.Capture.IgnoreURLs, []string{"/health", "/metrics"})
	if s.Capture.Storage == nil || *s.Capture.Storage != false {
		t.Fatalf("capture.storage=false must win over project true, got %v", s.Capture.Storage)
	}
	if s.Capture.Print == nil || *s.Capture.Print != false {
		t.Fatalf("capture.print should override to false, got %v", s.Capture.Print)
	}
	if s.Tracking.RemoteControl == nil || *s.Tracking.RemoteControl != false {
		t.Fatalf("tracking.remoteControl=false must win over global true, got %v", s.Tracking.RemoteControl)
	}
	if s.Tracking.Mode == nil || *s.Tracking.Mode != "on-demand" || s.Tracking.TimeZone == nil || *s.Tracking.TimeZone != "UTC+03:30" {
		t.Fatalf("tracking overrides failed: %+v", s.Tracking)
	}
	if s.UI.ShowButton == nil || *s.UI.ShowButton != true || *s.UI.Title != "Staging Title" || *s.UI.Button.Label != "ST" || *s.UI.Button.Size != 52 {
		t.Fatalf("ui overrides failed: %+v", s.UI)
	}
	assertSliceEqual(t, "ui.tabs", *s.UI.Tabs, []string{"errors"})
	assertSliceEqual(t, "ui.hiddenMenuItems", s.UI.HiddenMenuItems, []string{"upload"})
	if *s.Theme.Preset != "dark" || *s.Theme.Accent != "#2563EB" || *s.Theme.Radius != 10 {
		t.Fatalf("theme overrides failed: %+v", s.Theme)
	}
	if *s.Strings.TextDirection != "rtl" {
		t.Fatalf("strings.textDirection failed: %v", s.Strings.TextDirection)
	}
	if s.Strings.Overrides["viewLogs"] != "Staging Logs" || s.Strings.Overrides["clear"] != "Global Clear" || s.Strings.Overrides["search"] != "Find" {
		t.Fatalf("strings.overrides merge failed: %+v", s.Strings.Overrides)
	}
	if s.Strings.Terms["page"] != "Screen" || s.Strings.Terms["api"] != "API" {
		t.Fatalf("strings.terms merge failed: %+v", s.Strings.Terms)
	}

	// Unknown project returns global settings with empty projects.
	status, unknown, _ := callSettings(t, e, http.MethodGet, settingsRoute+"?project=unknown", "", "")
	if status != 200 || len(unknown.Data.Projects) != 0 || *unknown.Data.Settings.UI.Title != "Global Title" {
		t.Fatalf("unknown project GET failed: %d %+v", status, unknown)
	}
	// Smaller project maxBodyBytes wins when lower than global.
	status, stricter, _ := callSettings(t, e, http.MethodGet, settingsRoute+"?project=strict-global-rc", "", "")
	if status != 200 || *stricter.Data.Settings.Privacy.MaxBodyBytes != 100000 || *stricter.Data.Settings.Capture.Storage != false {
		t.Fatalf("strict-global-rc GET failed: %d %+v", status, stricter)
	}
}

func TestSettingsHistoryPersistenceAndRollback(t *testing.T) {
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	p := tempSettingsPaths(t)
	e := newSettingsServer(cfg, p)

	for i := 0; i < 30; i++ {
		body := fmt.Sprintf(`{
			"version": %d,
			"note": "rev-%d",
			"settings": {
				"privacy": {"headers": ["x-h-%d"], "maxBodyBytes": %d},
				"ui": {"title": "Title %d"}
			},
			"projects": {"proj": {"theme": {"accent": "#%06X"}}}
		}`, i, i+1, i+1, 1000*(i+1), i+1, i+1)
		status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(body))
		if status != 200 || out.Data.Version != i+1 {
			t.Fatalf("save %d failed: %d %+v", i+1, status, out)
		}
		wantCount := i + 1
		if wantCount > maxSettingsHistory {
			wantCount = maxSettingsHistory
		}
		if out.Data.HistoryCount != wantCount {
			t.Fatalf("save %d historyCount=%d want %d", i+1, out.Data.HistoryCount, wantCount)
		}
	}

	// Reload on a new server instance.
	e2 := newSettingsServer(cfg, p)
	status, reloaded, _ := callSettings(t, e2, http.MethodGet, settingsRoute, auth, "")
	if status != 200 || reloaded.Data.Version != 30 || reloaded.Data.HistoryCount != 25 || *reloaded.Data.Settings.UI.Title != "Title 30" {
		t.Fatalf("reloaded GET failed: %d %+v", status, reloaded)
	}

	// History is newest-first and capped at 25 (versions 30 down to 6).
	status, hist, _ := callHistory(t, e2, auth)
	if status != 200 || len(hist.Data) != 25 {
		t.Fatalf("history len=%d status=%d", len(hist.Data), status)
	}
	if hist.Data[0].Version != 30 || hist.Data[24].Version != 6 {
		t.Fatalf("unexpected history bounds: first=%d last=%d", hist.Data[0].Version, hist.Data[24].Version)
	}

	// Rollback conflict and not-found cases (including evicted version 1).
	status, errOut, _ := callSettings(t, e2, http.MethodPost, settingsRollbackRoute, auth, `{"version":29,"targetVersion":10}`)
	if status != http.StatusConflict || errOut.Code != "VERSION_CONFLICT" {
		t.Fatalf("rollback conflict got %d %+v", status, errOut)
	}
	for _, missing := range []int{1, 999} {
		status, errOut, _ = callSettings(t, e2, http.MethodPost, settingsRollbackRoute, auth, fmt.Sprintf(`{"version":30,"targetVersion":%d}`, missing))
		if status != http.StatusNotFound || errOut.Code != "VERSION_NOT_FOUND" {
			t.Fatalf("rollback target=%d got %d %+v", missing, status, errOut)
		}
	}

	// Successful rollback to version 10 restores settings + projects as version 31 and syncs privacy policy.
	status, rolled, _ := callSettings(t, e2, http.MethodPost, settingsRollbackRoute, auth, `{"version":30,"targetVersion":10}`)
	if status != 200 || rolled.Data.Version != 31 || rolled.Data.HistoryCount != 25 {
		t.Fatalf("rollback got %d %+v", status, rolled)
	}
	if rolled.Data.Note != "Rolled back to version 10" {
		t.Fatalf("unexpected rollback note %q", rolled.Data.Note)
	}
	if *rolled.Data.Settings.UI.Title != "Title 10" || *rolled.Data.Settings.Privacy.MaxBodyBytes != 10000 {
		t.Fatalf("rollback did not restore settings: %+v", rolled.Data.Settings)
	}
	if *rolled.Data.Projects["proj"].Theme.Accent != "#00000A" {
		t.Fatalf("rollback did not restore projects: %+v", rolled.Data.Projects)
	}

	// Privacy policy endpoint reflects rolled-back version 31.
	pStatus, pReply := call(t, e2, http.MethodGet, "", "")
	if pStatus != 200 || pReply.Data.Version != 31 || pReply.Data.Headers[0] != "x-h-10" || *pReply.Data.MaxBodyBytes != 10000 {
		t.Fatalf("privacy policy after rollback: %d %+v", pStatus, pReply)
	}

	left, _ := filepath.Glob(filepath.Join(filepath.Dir(p.settings), "*.tmp"))
	if len(left) != 0 {
		t.Fatalf("temp files left: %v", left)
	}
}

func TestSettingsCorruptedFiles(t *testing.T) {
	useStringKeys(t, nil)
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)

	for _, content := range []string{
		``,
		`{"version":`,
		`{}`,
		`null`,
		`{"version":0,"settings":{}}`,
		`{"version":1,"settings":{"theme":{"accent":"red"}}}`,
	} {
		t.Run(fmt.Sprintf("settings=%q", content), func(t *testing.T) {
			p := tempSettingsPaths(t)
			if err := os.MkdirAll(filepath.Dir(p.settings), 0o755); err != nil {
				t.Fatal(err)
			}
			if err := os.WriteFile(p.settings, []byte(content), 0o600); err != nil {
				t.Fatal(err)
			}
			e := newSettingsServer(cfg, p)
			for _, tc := range []struct {
				method, route, body string
			}{
				{http.MethodGet, settingsRoute, ""},
				{http.MethodPut, settingsRoute, fullSettingsPayload(0, "x")},
				{http.MethodPost, settingsRollbackRoute, `{"version":0,"targetVersion":1}`},
			} {
				status, out, _ := callSettings(t, e, tc.method, tc.route, auth, tc.body)
				if status != http.StatusInternalServerError || out.Code != "SETTINGS_UNREADABLE" || out.Success {
					t.Errorf("%s %s got %d %+v", tc.method, tc.route, status, out)
				}
			}
			if after, _ := os.ReadFile(p.settings); string(after) != content {
				t.Errorf("corrupted settings file was overwritten")
			}
		})
	}

	t.Run("corrupted history", func(t *testing.T) {
		p := tempSettingsPaths(t)
		e := newSettingsServer(cfg, p)
		if status, _, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, fullSettingsPayload(0, "ok")); status != 200 {
			t.Fatalf("seed save failed: %d", status)
		}
		if err := os.WriteFile(p.history, []byte(`{"not":"an array"}`), 0o600); err != nil {
			t.Fatal(err)
		}

		// GET /api/v1/settings still succeeds with historyCount=0.
		status, out, _ := callSettings(t, e, http.MethodGet, settingsRoute, auth, "")
		if status != 200 || out.Data.HistoryCount != 0 || out.Data.Version != 1 {
			t.Fatalf("GET settings with corrupt history: %d %+v", status, out)
		}
		// History GET, settings PUT, and rollback report HISTORY_UNREADABLE.
		hStatus, hOut, _ := callHistory(t, e, auth)
		if hStatus != 500 || hOut.Code != "HISTORY_UNREADABLE" {
			t.Fatalf("GET history got %d %+v", hStatus, hOut)
		}
		pStatus, pOut, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, fullSettingsPayload(1, "blocked"))
		if pStatus != 500 || pOut.Code != "HISTORY_UNREADABLE" {
			t.Fatalf("PUT settings got %d %+v", pStatus, pOut)
		}
		rStatus, rOut, _ := callSettings(t, e, http.MethodPost, settingsRollbackRoute, auth, `{"version":1,"targetVersion":1}`)
		if rStatus != 500 || rOut.Code != "HISTORY_UNREADABLE" {
			t.Fatalf("rollback got %d %+v", rStatus, rOut)
		}
	})
}

func TestSettingsPrivacyBidirectionalSync(t *testing.T) {
	useStringKeys(t, nil)
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	p := tempSettingsPaths(t)
	e := newSettingsServer(cfg, p)

	// 1. PUT /api/v1/settings -> updates /api/v1/privacy-policy.
	settingsBody := `{
		"version": 0,
		"note": "initial full",
		"settings": {
			"privacy": {
				"headers": ["x-secret"],
				"keys": ["pin"],
				"patterns": ["card"],
				"maxBodyBytes": 250000,
				"bodyPreviewBytes": 32768,
				"urlLimits": {"/pay": 0}
			},
			"capture": {"network": true, "ignoreUrls": ["/ping"]},
			"tracking": {"mode": "on-demand"},
			"ui": {"title": "Keep Me"},
			"theme": {"accent": "#2563EB"},
			"strings": {"overrides": {"viewLogs": "Inspect"}}
		},
		"projects": {"prod": {"capture": {"storage": false}}}
	}`
	status, sOut, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(settingsBody))
	if status != 200 || sOut.Data.Version != 1 {
		t.Fatalf("PUT settings: %d %+v", status, sOut)
	}

	pStatus, pOut := call(t, e, http.MethodGet, "", "")
	if pStatus != 200 || pOut.Data.Version != 1 || pOut.Data.Headers[0] != "x-secret" || pOut.Data.Keys[0] != "pin" || pOut.Data.Patterns[0] != "card" || *pOut.Data.MaxBodyBytes != 250000 {
		t.Fatalf("GET privacy-policy after settings PUT: %d %+v", pStatus, pOut)
	}

	// 2. Stale PUT /api/v1/privacy-policy conflicts.
	pStatus, pOut = call(t, e, http.MethodPut, auth, `{"version":0,"headers":[],"keys":[],"patterns":[],"maxBodyBytes":null}`)
	if pStatus != http.StatusConflict || pOut.Code != "VERSION_CONFLICT" {
		t.Fatalf("stale privacy PUT: %d %+v", pStatus, pOut)
	}

	// 3. Valid PUT /api/v1/privacy-policy bumps version, records history, and preserves non-privacy settings.
	pStatus, pOut = call(t, e, http.MethodPut, auth, `{"version":1,"headers":["x-updated"],"keys":["ssn"],"patterns":["phone"],"maxBodyBytes":100000}`)
	if pStatus != 200 || pOut.Data.Version != 2 || pOut.Data.Headers[0] != "x-updated" || *pOut.Data.MaxBodyBytes != 100000 {
		t.Fatalf("PUT privacy-policy: %d %+v", pStatus, pOut)
	}

	status, after, _ := callSettings(t, e, http.MethodGet, settingsRoute, auth, "")
	if status != 200 || after.Data.Version != 2 || after.Data.HistoryCount != 2 {
		t.Fatalf("GET settings after privacy PUT: %d %+v", status, after)
	}
	assertSliceEqual(t, "headers", after.Data.Settings.Privacy.Headers, []string{"x-updated"})
	assertSliceEqual(t, "keys", after.Data.Settings.Privacy.Keys, []string{"ssn"})
	assertSliceEqual(t, "patterns", after.Data.Settings.Privacy.Patterns, []string{"phone"})
	if *after.Data.Settings.Privacy.MaxBodyBytes != 100000 {
		t.Fatalf("maxBodyBytes not updated: %v", after.Data.Settings.Privacy.MaxBodyBytes)
	}
	// Non-privacy & extended privacy fields preserved!
	if *after.Data.Settings.Privacy.BodyPreviewBytes != 32768 || after.Data.Settings.Privacy.URLLimits["/pay"] != 0 {
		t.Fatalf("extended privacy fields wiped: %+v", after.Data.Settings.Privacy)
	}
	if *after.Data.Settings.UI.Title != "Keep Me" || *after.Data.Settings.Theme.Accent != "#2563EB" || after.Data.Settings.Strings.Overrides["viewLogs"] != "Inspect" {
		t.Fatalf("non-privacy settings wiped: %+v", after.Data.Settings)
	}
	if after.Data.Settings.Capture.IgnoreURLs[0] != "/ping" || *after.Data.Settings.Tracking.Mode != "on-demand" {
		t.Fatalf("capture/tracking wiped: %+v", after.Data.Settings)
	}
	if after.Data.Projects["prod"].Capture.Storage == nil || *after.Data.Projects["prod"].Capture.Storage != false {
		t.Fatalf("projects wiped: %+v", after.Data.Projects)
	}

	// History captured privacy-policy update.
	hStatus, hist, _ := callHistory(t, e, auth)
	if hStatus != 200 || len(hist.Data) != 2 || hist.Data[0].Version != 2 || hist.Data[0].Note != "Updated via privacy-policy" {
		t.Fatalf("history after privacy PUT: %d %+v", hStatus, hist)
	}
}

func TestSettingsLegacyPrivacyPolicyFallback(t *testing.T) {
	useStringKeys(t, nil)
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	p := tempSettingsPaths(t)

	if err := os.MkdirAll(filepath.Dir(p.privacy), 0o755); err != nil {
		t.Fatal(err)
	}
	legacy := `{"version":3,"headers":["x-legacy"],"keys":["secret"],"patterns":["jwt"],"maxBodyBytes":42000}`
	if err := os.WriteFile(p.privacy, []byte(legacy), 0o600); err != nil {
		t.Fatal(err)
	}

	e := newSettingsServer(cfg, p)
	status, out, _ := callSettings(t, e, http.MethodGet, settingsRoute, auth, "")
	if status != 200 || out.Data.Version != 3 || out.Data.HistoryCount != 0 {
		t.Fatalf("legacy GET settings: %d %+v", status, out)
	}
	assertSliceEqual(t, "headers", out.Data.Settings.Privacy.Headers, []string{"x-legacy"})
	assertSliceEqual(t, "keys", out.Data.Settings.Privacy.Keys, []string{"secret"})
	assertSliceEqual(t, "patterns", out.Data.Settings.Privacy.Patterns, []string{"jwt"})
	if out.Data.Settings.Privacy.MaxBodyBytes == nil || *out.Data.Settings.Privacy.MaxBodyBytes != 42000 {
		t.Fatalf("legacy maxBodyBytes: %v", out.Data.Settings.Privacy.MaxBodyBytes)
	}
	if out.Data.Settings.Privacy.URLLimits == nil || out.Data.Settings.Capture.IgnoreURLs == nil || out.Data.Projects == nil {
		t.Fatalf("legacy defaults must be non-null maps/slices: %+v", out.Data)
	}

	// Saving from legacy version creates settings.json, history, and updates privacy-policy.json.
	status, saved, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, fullSettingsPayload(3, "migrated"))
	if status != 200 || saved.Data.Version != 4 || saved.Data.HistoryCount != 1 {
		t.Fatalf("migrate PUT: %d %+v", status, saved)
	}
	if _, err := os.Stat(p.settings); err != nil {
		t.Fatalf("expected settings.json after migration: %v", err)
	}
	pStatus, pOut := call(t, e, http.MethodGet, "", "")
	if pStatus != 200 || pOut.Data.Version != 4 || pOut.Data.Headers[0] != "x-token" {
		t.Fatalf("privacy policy after migration: %d %+v", pStatus, pOut)
	}

	// Corrupted legacy privacy-policy.json when settings.json is absent returns 500.
	pBad := tempSettingsPaths(t)
	if err := os.MkdirAll(filepath.Dir(pBad.privacy), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(pBad.privacy, []byte(`{broken`), 0o600); err != nil {
		t.Fatal(err)
	}
	eBad := newSettingsServer(cfg, pBad)
	status, badOut, _ := callSettings(t, eBad, http.MethodGet, settingsRoute, auth, "")
	if status != 500 || badOut.Code != "SETTINGS_UNREADABLE" {
		t.Fatalf("corrupt legacy GET settings: %d %+v", status, badOut)
	}
	pStatus, pOut = call(t, eBad, http.MethodGet, "", "")
	if pStatus != 500 || pOut.Code != "POLICY_UNREADABLE" {
		t.Fatalf("corrupt legacy GET privacy-policy: %d %+v", pStatus, pOut)
	}
}

func assertSliceEqual(t *testing.T, field string, got, want []string) {
	t.Helper()
	if len(got) != len(want) {
		t.Fatalf("%s: got %v, want %v", field, got, want)
	}
	for i := range want {
		if got[i] != want[i] {
			t.Fatalf("%s[%d]: got %v, want %v", field, i, got, want)
		}
	}
}

func TestUnknownEnumValueNamesAllowedValues(t *testing.T) {
	want := "left-bottom, left-center, left-top, right-bottom, right-center, right-top"
	in := defaultRemoteSettings()
	alignment := "center"
	in.UI.Button.Alignment = &alignment
	_, err := normalizeSettingsData(in)
	if err == nil || !strings.Contains(err.Error(), "must be one of "+want) {
		t.Fatalf("err = %v", err)
	}
}
