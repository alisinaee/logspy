package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/labstack/echo/v4"
)

var settingsGroups = []string{"privacy", "capture", "tracking", "ui", "theme", "strings"}

// complete turns a short PUT body into a full one: every group of the global
// settings and a projects map.
func complete(body string) string {
	var in map[string]any
	if json.Unmarshal([]byte(body), &in) != nil {
		return body
	}
	if s, ok := in["settings"].(map[string]any); ok {
		for _, g := range settingsGroups {
			if _, ok := s[g]; !ok {
				s[g] = map[string]any{}
			}
		}
	}
	if _, ok := in["projects"]; !ok {
		in["projects"] = map[string]any{}
	}
	out, _ := json.Marshal(in)
	return string(out)
}

func numbered(prefix string, from, n int) string {
	items := make([]string, n)
	for i := range items {
		items[i] = fmt.Sprintf(`"%s%d"`, prefix, from+i)
	}
	return "[" + strings.Join(items, ",") + "]"
}

func expectRefused(t *testing.T, status int, out settingsReply, key string) {
	t.Helper()
	if status != http.StatusBadRequest || out.Code != "INVALID_SETTINGS" || !strings.Contains(out.Message, key) {
		t.Errorf("want 400 naming %q, got %d %s %q", key, status, out.Code, out.Message)
	}
}

func TestSettingsJoinedListsStayWithinDeviceCaps(t *testing.T) {
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	e := newSettingsServer(cfg, tempSettingsPaths(t))
	for key, c := range map[string]struct{ group, global, project string }{
		"projects.p.privacy.headers":    {"privacy", `{"headers":` + numbered("a", 0, 60) + `}`, `{"headers":` + numbered("b", 0, 41) + `}`},
		"projects.p.privacy.keys":       {"privacy", `{"keys":` + numbered("a", 0, 100) + `}`, `{"keys":["extra"]}`},
		"projects.p.capture.ignoreUrls": {"capture", `{"ignoreUrls":` + numbered("/a", 0, 60) + `}`, `{"ignoreUrls":` + numbered("/b", 0, 41) + `}`},
	} {
		body := fmt.Sprintf(`{"version":0,"settings":{%q:%s},"projects":{"p":{%q:%s}}}`, c.group, c.global, c.group, c.project)
		status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(body))
		expectRefused(t, status, out, key)
	}

	// The privacy page saves the global lists and must obey the same caps.
	body := `{"version":0,"settings":{},"projects":{"p":{"privacy":{"headers":["extra"]}}}}`
	if status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(body)); status != 200 {
		t.Fatalf("seed: %d %+v", status, out)
	}
	status, out := call(t, e, http.MethodPut, auth, `{"version":1,"headers":`+numbered("a", 0, 100)+`,"keys":[],"patterns":[]}`)
	if status != 400 || out.Code != "INVALID_POLICY" {
		t.Errorf("privacy PUT over the cap: %d %+v", status, out)
	}
}

func TestSettingsNothingIsSilentlyReset(t *testing.T) {
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	e := newSettingsServer(cfg, tempSettingsPaths(t))
	full := complete(`{"version":0,"settings":{}}`)
	put := func(body string) (int, settingsReply) {
		status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, body)
		return status, out
	}

	status, out := put(strings.Replace(full, `"projects":{},`, ``, 1))
	expectRefused(t, status, out, "projects")
	status, out = put(strings.Replace(full, `"projects":{}`, `"projects":null`, 1))
	expectRefused(t, status, out, "projects")
	for _, g := range settingsGroups {
		status, out = put(strings.Replace(full, `"`+g+`":{}`, `"`+g+`":null`, 1))
		expectRefused(t, status, out, "settings."+g)
		var in map[string]any
		_ = json.Unmarshal([]byte(full), &in)
		delete(in["settings"].(map[string]any), g)
		raw, _ := json.Marshal(in)
		status, out = put(string(raw))
		expectRefused(t, status, out, "settings."+g)
	}
	for body, key := range map[string]string{
		`{"version":0,"settings":{},"extra":1}`:                                 "extra",
		`{"version":0,"settings":{"capure":{}}}`:                                "settings.capure",
		`{"version":0,"settings":{"capture":{"netwrok":false}}}`:                "settings.capture.netwrok",
		`{"version":0,"settings":{"capture":{"Network":false}}}`:                "settings.capture.Network",
		`{"version":0,"settings":{"ui":{"button":{"sise":48}}}}`:                "settings.ui.button.sise",
		`{"version":0,"settings":{},"projects":{"p":{"theme":{"acent":null}}}}`: "projects.p.theme.acent",
	} {
		status, out = put(complete(body))
		expectRefused(t, status, out, key)
	}
}

func TestSettingsReadingEverythingNeedsTheLogin(t *testing.T) {
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	e := newSettingsServer(cfg, tempSettingsPaths(t))
	body := `{"version":0,"note":"admin only","settings":{},"projects":{"secret-app":{"capture":{"print":false}}}}`
	if status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(body)); status != 200 {
		t.Fatalf("seed: %d %+v", status, out)
	}

	for _, target := range []string{settingsRoute, settingsRoute + "?project=", settingsRoute + "?project=%20"} {
		rec := callRaw(e, http.MethodGet, target, "", "")
		if rec.Code != 401 || strings.Contains(rec.Body.String(), "secret-app") {
			t.Errorf("%s without a login: %d %s", target, rec.Code, rec.Body.String())
		}
		status, out, _ := callSettings(t, e, http.MethodGet, target, auth, "")
		if status != 200 || out.Data.Note != "admin only" || len(out.Data.Projects) != 1 {
			t.Errorf("%s with a login: %d %+v", target, status, out)
		}
	}

	for _, project := range []string{"secret-app", "other"} {
		rec := callRaw(e, http.MethodGet, settingsRoute+"?project="+project, "", "")
		var out struct {
			Data map[string]json.RawMessage `json:"data"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil || rec.Code != 200 {
			t.Fatalf("project view: %d %s", rec.Code, rec.Body.String())
		}
		if got := strings.Join(sortedKeys(out.Data), ","); got != "settings,version" {
			t.Errorf("project view of %s has %s", project, got)
		}
	}

	// Without a password there is nothing to log in with.
	open := newSettingsServer(&config.Config{}, tempSettingsPaths(t))
	if status, _, _ := callSettings(t, open, http.MethodGet, settingsRoute, "", ""); status != 200 {
		t.Errorf("GET without a password set: %d", status)
	}
}

// A save that changed the settings must answer 200, whatever happens to the
// copies written after it; one that fails must leave the settings as they were.
func TestSettingsNoErrorAfterTheSettingsChanged(t *testing.T) {
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)

	for _, broken := range []string{"privacy-policy.json", "settings-history.json", "settings.json"} {
		t.Run(broken, func(t *testing.T) {
			p := tempSettingsPaths(t)
			store := newSettingsStore(p.settings, p.history, p.privacy)
			e := echo.New()
			registerSettings(e, cfg, store)
			put := func(version int) (int, settingsReply) {
				status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth,
					fullSettingsPayload(version, broken))
				return status, out
			}
			if status, out := put(0); status != 200 {
				t.Fatalf("seed: %d %+v", status, out)
			}
			store.rename = func(from, to string) error {
				if filepath.Base(to) == broken {
					return errors.New("disk trouble")
				}
				return os.Rename(from, to)
			}

			status, out := put(1)
			doc, err := store.load()
			if err != nil {
				t.Fatal(err)
			}
			if broken == "settings.json" {
				if status != 500 || out.Code != "SETTINGS_NOT_SAVED" || doc.Version != 1 {
					t.Errorf("got %d %s, stored version %d", status, out.Code, doc.Version)
				}
			} else if status != 200 || doc.Version != 2 {
				t.Errorf("got %d %s, stored version %d", status, out.Code, doc.Version)
			}
			left, _ := filepath.Glob(filepath.Join(filepath.Dir(p.settings), "*.tmp"))
			if len(left) != 0 {
				t.Errorf("temporary files left: %v", left)
			}
		})
	}
}

// useStringKeys runs a test with the given text names, as the schema lists them.
func useStringKeys(t *testing.T, keys map[string]string) {
	t.Helper()
	before := stringDefaults
	stringDefaults = keys
	t.Cleanup(func() { stringDefaults = before })
}

func TestSettingsTitleColorsAndTexts(t *testing.T) {
	useStringKeys(t, nil)
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	e := newSettingsServer(cfg, tempSettingsPaths(t))
	long := strings.Repeat("é", 500)
	body := fmt.Sprintf(`{"version":0,"settings":{
		"tracking":{"title":"  QA phone  "},
		"theme":{"colors":{"background":"#000000","accentText":"#FFffFF"}},
		"strings":{"overrides":{"copyFailed":%q}}},
		"projects":{"p":{"theme":{"colors":{"background":"#111111","info":"#222222"}}}}}`, long)
	status, out, rec := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(body))
	if status != 200 {
		t.Fatalf("save: %d %s", status, rec.Body.String())
	}
	if title := out.Data.Settings.Tracking.Title; title == nil || *title != "QA phone" {
		t.Errorf("title not trimmed: %v", title)
	}
	rec = callRaw(e, http.MethodGet, settingsRoute+"?project=p", "", "")
	for _, want := range []string{
		`"title":"QA phone"`,
		`"colors":{"accentText":"#FFffFF","background":"#111111","info":"#222222"}`,
		long,
	} {
		if !strings.Contains(rec.Body.String(), want) {
			t.Errorf("missing %s in %s", want, rec.Body.String())
		}
	}

	// A blank title clears it.
	status, out, _ = callSettings(t, e, http.MethodPut, settingsRoute, auth,
		complete(`{"version":1,"settings":{"tracking":{"title":"   "}}}`))
	if status != 200 || out.Data.Settings.Tracking.Title != nil {
		t.Errorf("blank title: %d %v", status, out.Data.Settings.Tracking.Title)
	}

	for body, key := range map[string]string{
		`{"tracking":{"title":"` + strings.Repeat("t", 61) + `"}}`: "tracking.title",
		`{"theme":{"colors":{"backgroud":"#000000"}}}`:             "backgroud",
		`{"theme":{"colors":{"background":"black"}}}`:              "theme.colors.background",
		`{"strings":{"overrides":{"CopyFailed":"x"}}}`:             "CopyFailed",
		`{"strings":{"overrides":{"copy_failed":"x"}}}`:            "copy_failed",
		`{"strings":{"overrides":{"copyFailed":"` + long + `x"}}}`: "strings.overrides",
	} {
		status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth,
			complete(`{"version":2,"settings":`+body+`}`))
		expectRefused(t, status, out, key)
	}
}

func TestSettingsTextNamesComeFromTheSchema(t *testing.T) {
	cfg := withPassword()
	auth := "Bearer " + token(t, cfg)
	p := tempSettingsPaths(t)
	e := newSettingsServer(cfg, p)
	put := func(version int, settings, projects string) (int, settingsReply) {
		status, out, _ := callSettings(t, e, http.MethodPut, settingsRoute, auth, complete(
			fmt.Sprintf(`{"version":%d,"settings":%s,"projects":%s}`, version, settings, projects)))
		return status, out
	}

	useStringKeys(t, nil)
	if status, out := put(0, `{"strings":{"overrides":{"oldName":"x"}}}`, `{}`); status != 200 {
		t.Fatalf("seed: %d %+v", status, out)
	}

	useStringKeys(t, map[string]string{"close": "Close"})
	// A file saved before the name went away still loads.
	if status, _, _ := callSettings(t, e, http.MethodGet, settingsRoute, auth, ""); status != 200 {
		t.Errorf("stored unknown text name: %d", status)
	}
	status, out := put(1, `{"strings":{"overrides":{"oldName":"x"}}}`, `{}`)
	expectRefused(t, status, out, `strings.overrides: unknown text "oldName"`)
	status, out = put(1, `{}`, `{"p":{"strings":{"overrides":{"nope":"x"}}}}`)
	expectRefused(t, status, out, `projects.p.strings.overrides: unknown text "nope"`)
	if status, out = put(1, `{"strings":{"overrides":{"close":"Shut"}}}`, `{}`); status != 200 {
		t.Errorf("known name: %d %+v", status, out)
	}
}

func TestSettingsEmbeddedSchema(t *testing.T) {
	got := parseStringDefaults([]byte(`{"stringDefaults":{"close":"Close"}}`))
	if got["close"] != "Close" || len(parseStringDefaults([]byte(`{}`))) != 0 {
		t.Errorf("parsed %v", got)
	}
	if !json.Valid(settingsSchema) {
		t.Error("the embedded schema is not JSON")
	}
}
