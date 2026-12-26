package main

// Unified server settings store synced with /api/v1/privacy-policy.
// Devices read GET /api/v1/settings?project=<name> without a password. Reading
// every project needs the login when a password is set; changing or rolling back
// settings requires a configured panel password and a valid Bearer token.

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"log"
	"math"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"sort"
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
	settingsRoute         = "/api/v1/settings"
	settingsHistoryRoute  = "/api/v1/settings/history"
	settingsRollbackRoute = "/api/v1/settings/rollback"

	settingsFile        = "data/settings.json"
	settingsHistoryFile = "data/settings-history.json"

	maxSettingsRequestBytes = 256 * 1024
	maxSettingsHistory      = 25
	maxSettingsProjects     = 50
	maxSettingsNoteLen      = 200
	maxTrackingTitleLen     = 60

	maxURLLimits              = 50
	maxURLKeyLen              = 200
	maxIgnoreURLs             = 100
	maxIgnoreURLLen           = 200
	maxUITitleLen             = 48
	maxButtonLabelLen         = 6
	minButtonSize             = 36.0
	maxButtonSize             = 80.0
	minIdleOpacity            = 0.1
	maxIdleOpacity            = 1.0
	minThemeRadius            = 0.0
	maxThemeRadius            = 24.0
	maxFontFamilyLen          = 64
	maxStringOverrides        = 250
	maxStringOverrideValueLen = 500
	maxStringTerms            = 40
	maxStringTermKeyLen       = 64
	maxStringTermValueLen     = 80
)

var (
	timeZoneOffsetRe = regexp.MustCompile(`^UTC([+-])(\d{2}):(\d{2})$`)
	hexColorRe       = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)
	overrideKeyRe    = regexp.MustCompile(`^[A-Za-z][A-Za-z0-9_]{0,63}$`)

	themeColorNames = map[string]bool{
		"background": true, "card": true, "popover": true, "muted": true,
		"foreground": true, "mutedForeground": true, "border": true,
		"accent": true, "accentForeground": true, "accentText": true,
		"success": true, "warning": true, "destructive": true, "info": true,
	}

	trackingModes = map[string]bool{
		"always":    true,
		"on-demand": true,
	}
	buttonAlignments = map[string]bool{
		"right-top":    true,
		"right-center": true,
		"right-bottom": true,
		"left-top":     true,
		"left-center":  true,
		"left-bottom":  true,
	}
	uiTabIDs = map[string]bool{
		"console": true,
		"network": true,
		"routes":  true,
		"errors":  true,
		"storage": true,
		"system":  true,
	}
	uiHiddenMenuIDs = map[string]bool{
		"tracking":  true,
		"recording": true,
		"status":    true,
		"details":   true,
		"debugLink": true,
		"keepLogs":  true,
		"viewLogs":  true,
		"settings":  true,
		"upload":    true,
		"actions":   true,
	}
	themePresets = map[string]bool{
		"dark":  true,
		"light": true,
		"app":   true,
	}
	textDirections = map[string]bool{
		"auto": true,
		"ltr":  true,
		"rtl":  true,
	}

	errSettingsUnreadable = errors.New("settings unreadable")
	errHistoryUnreadable  = errors.New("history unreadable")
	errVersionConflict    = errors.New("version conflict")
	errVersionNotFound    = errors.New("version not found")
	errSettingsNotSaved   = errors.New("settings not saved")
)

type RemotePrivacySettings struct {
	Headers          []string       `json:"headers"`
	Keys             []string       `json:"keys"`
	Patterns         []string       `json:"patterns"`
	MaxBodyBytes     *int           `json:"maxBodyBytes"`
	BodyPreviewBytes *int           `json:"bodyPreviewBytes"`
	URLLimits        map[string]int `json:"urlLimits"`
}

type RemoteCaptureSettings struct {
	Print        *bool    `json:"print"`
	DebugPrint   *bool    `json:"debugPrint"`
	Errors       *bool    `json:"errors"`
	Network      *bool    `json:"network"`
	IOHttpClient *bool    `json:"ioHttpClient"`
	Routes       *bool    `json:"routes"`
	Storage      *bool    `json:"storage"`
	IgnoreURLs   []string `json:"ignoreUrls"`
}

type RemoteTrackingSettings struct {
	Mode          *string `json:"mode"`
	KeepLastRun   *bool   `json:"keepLastRun"`
	RemoteControl *bool   `json:"remoteControl"`
	TimeZone      *string `json:"timeZone"`
	Title         *string `json:"title"`
}

type RemoteButtonSettings struct {
	Label       *string  `json:"label"`
	Size        *float64 `json:"size"`
	IdleOpacity *float64 `json:"idleOpacity"`
	Alignment   *string  `json:"alignment"`
}

type RemoteUISettings struct {
	ShowButton            *bool                `json:"showButton"`
	Title                 *string              `json:"title"`
	FollowAppTheme        *bool                `json:"followAppTheme"`
	OpenWithTwoFingerHold *bool                `json:"openWithTwoFingerHold"`
	Button                RemoteButtonSettings `json:"button"`
	Tabs                  *[]string            `json:"tabs"`
	HiddenMenuItems       []string             `json:"hiddenMenuItems"`
}

type RemoteThemeSettings struct {
	Preset         *string           `json:"preset"`
	Accent         *string           `json:"accent"`
	Colors         map[string]string `json:"colors"`
	Radius         *float64          `json:"radius"`
	FontFamily     *string           `json:"fontFamily"`
	MonoFontFamily *string           `json:"monoFontFamily"`
}

type RemoteStringsSettings struct {
	TextDirection *string           `json:"textDirection"`
	Overrides     map[string]string `json:"overrides"`
	Terms         map[string]string `json:"terms"`
}

type RemoteReportsSettings struct {
	Errors         *bool `json:"errors"`
	Requests       *bool `json:"requests"`
	AutoScreenshot *bool `json:"autoScreenshot"`
	Breadcrumbs    *int  `json:"breadcrumbs"`
}

type RemoteSettingsData struct {
	Privacy  RemotePrivacySettings  `json:"privacy"`
	Capture  RemoteCaptureSettings  `json:"capture"`
	Tracking RemoteTrackingSettings `json:"tracking"`
	UI       RemoteUISettings       `json:"ui"`
	Theme    RemoteThemeSettings    `json:"theme"`
	Strings  RemoteStringsSettings  `json:"strings"`
	Reports  RemoteReportsSettings  `json:"reports"`
}

type settingsDocument struct {
	Version   int                           `json:"version"`
	UpdatedAt string                        `json:"updatedAt"`
	Note      string                        `json:"note"`
	Settings  RemoteSettingsData            `json:"settings"`
	Projects  map[string]RemoteSettingsData `json:"projects"`
}

type settingsView struct {
	Version      int                           `json:"version"`
	UpdatedAt    string                        `json:"updatedAt"`
	Note         string                        `json:"note"`
	Settings     RemoteSettingsData            `json:"settings"`
	Projects     map[string]RemoteSettingsData `json:"projects"`
	Editable     bool                          `json:"editable"`
	HistoryCount int                           `json:"historyCount"`
}

// projectView is all that a device may read without a login.
type projectView struct {
	Version  int                `json:"version"`
	Settings RemoteSettingsData `json:"settings"`
}

type settingsRevision struct {
	Version   int                           `json:"version"`
	UpdatedAt string                        `json:"updatedAt"`
	Note      string                        `json:"note"`
	Settings  RemoteSettingsData            `json:"settings"`
	Projects  map[string]RemoteSettingsData `json:"projects"`
}

type settingsInput struct {
	Version  *int                          `json:"version"`
	Note     string                        `json:"note"`
	Settings *RemoteSettingsData           `json:"settings"`
	Projects map[string]RemoteSettingsData `json:"projects"`
}

type storedSettingsInput struct {
	Version   *int                          `json:"version"`
	UpdatedAt string                        `json:"updatedAt"`
	Note      string                        `json:"note"`
	Settings  *RemoteSettingsData           `json:"settings"`
	Projects  map[string]RemoteSettingsData `json:"projects"`
}

type settingsRollbackInput struct {
	Version       *int   `json:"version"`
	TargetVersion *int   `json:"targetVersion"`
	Note          string `json:"note"`
}

func defaultRemoteSettings() RemoteSettingsData {
	return RemoteSettingsData{
		Privacy: RemotePrivacySettings{
			Headers:   []string{},
			Keys:      []string{},
			Patterns:  []string{},
			URLLimits: map[string]int{},
		},
		Capture: RemoteCaptureSettings{
			IgnoreURLs: []string{},
		},
		UI: RemoteUISettings{
			HiddenMenuItems: []string{},
		},
		Theme: RemoteThemeSettings{
			Colors: map[string]string{},
		},
		Strings: RemoteStringsSettings{
			Overrides: map[string]string{},
			Terms:     map[string]string{},
		},
	}
}

func defaultSettingsDocument() settingsDocument {
	return settingsDocument{
		Version:   0,
		UpdatedAt: "",
		Note:      "",
		Settings:  defaultRemoteSettings(),
		Projects:  map[string]RemoteSettingsData{},
	}
}

func (d settingsDocument) privacyPolicy() privacyPolicy {
	return privacyPolicy{
		Version:      d.Version,
		Headers:      cloneStrings(d.Settings.Privacy.Headers),
		Keys:         cloneStrings(d.Settings.Privacy.Keys),
		Patterns:     cloneStrings(d.Settings.Privacy.Patterns),
		MaxBodyBytes: cloneIntPtr(d.Settings.Privacy.MaxBodyBytes),
	}
}

func validateNote(note string) error {
	if utf8.RuneCountInString(note) > maxSettingsNoteLen {
		return fmt.Errorf("note must be at most %d characters", maxSettingsNoteLen)
	}
	return nil
}

func validateTimeZone(tz string) error {
	if tz == "local" || tz == "utc" {
		return nil
	}
	m := timeZoneOffsetRe.FindStringSubmatch(tz)
	if m == nil {
		return errors.New("tracking.timeZone must be 'local', 'utc', or 'UTC±HH:MM'")
	}
	hh, err1 := strconv.Atoi(m[2])
	mm, err2 := strconv.Atoi(m[3])
	if err1 != nil || err2 != nil || hh < 0 || hh > 14 || mm < 0 || mm > 59 {
		return errors.New("tracking.timeZone offset must have hours 00-14 and minutes 00-59")
	}
	return nil
}

// allowedValues lists the values of an enum for an error message.
func allowedValues(allowed map[string]bool) string {
	out := make([]string, 0, len(allowed))
	for v := range allowed {
		out = append(out, v)
	}
	sort.Strings(out)
	return strings.Join(out, ", ")
}

func validateEnumList(field string, values []string, allowed map[string]bool) ([]string, error) {
	out := []string{}
	seen := map[string]bool{}
	for _, v := range values {
		if !allowed[v] {
			return nil, fmt.Errorf("%s contains unknown value %q (allowed: %s)", field, v, allowedValues(allowed))
		}
		if !seen[v] {
			seen[v] = true
			out = append(out, v)
		}
	}
	return out, nil
}

func normalizeSettingsData(in RemoteSettingsData) (RemoteSettingsData, error) {
	out := defaultRemoteSettings()
	var err error

	// Privacy
	if out.Privacy.Headers, err = cleanNames("privacy.headers", in.Privacy.Headers); err != nil {
		return out, err
	}
	if out.Privacy.Keys, err = cleanNames("privacy.keys", in.Privacy.Keys); err != nil {
		return out, err
	}
	if out.Privacy.Patterns, err = validateEnumList("privacy.patterns", in.Privacy.Patterns, policyPatterns); err != nil {
		return out, err
	}
	if in.Privacy.MaxBodyBytes != nil {
		v := *in.Privacy.MaxBodyBytes
		if v < 0 || v > maxPolicyBodyBytes {
			return out, fmt.Errorf("privacy.maxBodyBytes must be from 0 to %d, or null", maxPolicyBodyBytes)
		}
		out.Privacy.MaxBodyBytes = intPtr(v)
	}
	if in.Privacy.BodyPreviewBytes != nil {
		v := *in.Privacy.BodyPreviewBytes
		if v < 0 || v > maxPolicyBodyBytes {
			return out, fmt.Errorf("privacy.bodyPreviewBytes must be from 0 to %d, or null", maxPolicyBodyBytes)
		}
		out.Privacy.BodyPreviewBytes = intPtr(v)
	}
	if len(in.Privacy.URLLimits) > maxURLLimits {
		return out, fmt.Errorf("privacy.urlLimits: at most %d entries", maxURLLimits)
	}
	for k, v := range in.Privacy.URLLimits {
		if strings.TrimSpace(k) == "" || utf8.RuneCountInString(k) > maxURLKeyLen {
			return out, fmt.Errorf("privacy.urlLimits: key must be 1 to %d characters", maxURLKeyLen)
		}
		if v < 0 || v > maxPolicyBodyBytes {
			return out, fmt.Errorf("privacy.urlLimits: values must be from 0 to %d", maxPolicyBodyBytes)
		}
		out.Privacy.URLLimits[k] = v
	}

	// Capture
	out.Capture.Print = cloneBoolPtr(in.Capture.Print)
	out.Capture.DebugPrint = cloneBoolPtr(in.Capture.DebugPrint)
	out.Capture.Errors = cloneBoolPtr(in.Capture.Errors)
	out.Capture.Network = cloneBoolPtr(in.Capture.Network)
	out.Capture.IOHttpClient = cloneBoolPtr(in.Capture.IOHttpClient)
	out.Capture.Routes = cloneBoolPtr(in.Capture.Routes)
	out.Capture.Storage = cloneBoolPtr(in.Capture.Storage)

	seenIgnore := map[string]bool{}
	for _, u := range in.Capture.IgnoreURLs {
		if strings.TrimSpace(u) == "" || utf8.RuneCountInString(u) > maxIgnoreURLLen {
			return out, fmt.Errorf("capture.ignoreUrls: entries must be 1 to %d characters", maxIgnoreURLLen)
		}
		if !seenIgnore[u] {
			seenIgnore[u] = true
			out.Capture.IgnoreURLs = append(out.Capture.IgnoreURLs, u)
		}
	}
	if len(out.Capture.IgnoreURLs) > maxIgnoreURLs {
		return out, fmt.Errorf("capture.ignoreUrls: at most %d entries", maxIgnoreURLs)
	}

	// Tracking
	if in.Tracking.Mode != nil {
		if !trackingModes[*in.Tracking.Mode] {
			return out, errors.New("tracking.mode must be 'always', 'on-demand', or null")
		}
		out.Tracking.Mode = stringPtr(*in.Tracking.Mode)
	}
	out.Tracking.KeepLastRun = cloneBoolPtr(in.Tracking.KeepLastRun)
	out.Tracking.RemoteControl = cloneBoolPtr(in.Tracking.RemoteControl)
	if in.Tracking.TimeZone != nil {
		if err := validateTimeZone(*in.Tracking.TimeZone); err != nil {
			return out, err
		}
		out.Tracking.TimeZone = stringPtr(*in.Tracking.TimeZone)
	}

	if in.Tracking.Title != nil {
		title := strings.TrimSpace(*in.Tracking.Title)
		if utf8.RuneCountInString(title) > maxTrackingTitleLen {
			return out, fmt.Errorf("tracking.title must be at most %d characters", maxTrackingTitleLen)
		}
		if title != "" {
			out.Tracking.Title = stringPtr(title)
		}
	}

	// UI
	out.UI.ShowButton = cloneBoolPtr(in.UI.ShowButton)
	if in.UI.Title != nil {
		if utf8.RuneCountInString(*in.UI.Title) > maxUITitleLen {
			return out, fmt.Errorf("ui.title must be at most %d characters", maxUITitleLen)
		}
		out.UI.Title = stringPtr(*in.UI.Title)
	}
	out.UI.FollowAppTheme = cloneBoolPtr(in.UI.FollowAppTheme)
	out.UI.OpenWithTwoFingerHold = cloneBoolPtr(in.UI.OpenWithTwoFingerHold)
	if in.UI.Button.Label != nil {
		n := utf8.RuneCountInString(*in.UI.Button.Label)
		if strings.TrimSpace(*in.UI.Button.Label) == "" || n < 1 || n > maxButtonLabelLen {
			return out, fmt.Errorf("ui.button.label must be 1 to %d characters", maxButtonLabelLen)
		}
		out.UI.Button.Label = stringPtr(*in.UI.Button.Label)
	}
	if in.UI.Button.Size != nil {
		v := *in.UI.Button.Size
		if math.IsNaN(v) || math.IsInf(v, 0) || v < minButtonSize || v > maxButtonSize {
			return out, fmt.Errorf("ui.button.size must be from %.0f to %.0f", minButtonSize, maxButtonSize)
		}
		out.UI.Button.Size = floatPtr(v)
	}
	if in.UI.Button.IdleOpacity != nil {
		v := *in.UI.Button.IdleOpacity
		if math.IsNaN(v) || math.IsInf(v, 0) || v < minIdleOpacity || v > maxIdleOpacity {
			return out, fmt.Errorf("ui.button.idleOpacity must be from %.1f to %.1f", minIdleOpacity, maxIdleOpacity)
		}
		out.UI.Button.IdleOpacity = floatPtr(v)
	}
	if in.UI.Button.Alignment != nil {
		if !buttonAlignments[*in.UI.Button.Alignment] {
			return out, fmt.Errorf("ui.button.alignment must be one of %s, or null", allowedValues(buttonAlignments))
		}
		out.UI.Button.Alignment = stringPtr(*in.UI.Button.Alignment)
	}
	if in.UI.Tabs != nil {
		if len(*in.UI.Tabs) == 0 {
			return out, errors.New("ui.tabs must be null or a non-empty list of tab ids")
		}
		tabs, err := validateEnumList("ui.tabs", *in.UI.Tabs, uiTabIDs)
		if err != nil {
			return out, err
		}
		out.UI.Tabs = &tabs
	}
	if out.UI.HiddenMenuItems, err = validateEnumList("ui.hiddenMenuItems", in.UI.HiddenMenuItems, uiHiddenMenuIDs); err != nil {
		return out, err
	}

	// Theme
	if in.Theme.Preset != nil {
		if !themePresets[*in.Theme.Preset] {
			return out, errors.New("theme.preset must be 'dark', 'light', 'app', or null")
		}
		out.Theme.Preset = stringPtr(*in.Theme.Preset)
	}
	if in.Theme.Accent != nil {
		if !hexColorRe.MatchString(*in.Theme.Accent) {
			return out, errors.New("theme.accent must be a #RRGGBB hex color")
		}
		out.Theme.Accent = stringPtr(*in.Theme.Accent)
	}
	for _, name := range sortedKeys(in.Theme.Colors) {
		if !themeColorNames[name] {
			return out, fmt.Errorf("theme.colors: unknown color %q", name)
		}
		if !hexColorRe.MatchString(in.Theme.Colors[name]) {
			return out, fmt.Errorf("theme.colors.%s must be a #RRGGBB hex color", name)
		}
		out.Theme.Colors[name] = in.Theme.Colors[name]
	}
	if in.Theme.Radius != nil {
		v := *in.Theme.Radius
		if math.IsNaN(v) || math.IsInf(v, 0) || v < minThemeRadius || v > maxThemeRadius {
			return out, fmt.Errorf("theme.radius must be from %.0f to %.0f", minThemeRadius, maxThemeRadius)
		}
		out.Theme.Radius = floatPtr(v)
	}
	if in.Theme.FontFamily != nil {
		if utf8.RuneCountInString(*in.Theme.FontFamily) > maxFontFamilyLen {
			return out, fmt.Errorf("theme.fontFamily must be at most %d characters", maxFontFamilyLen)
		}
		out.Theme.FontFamily = stringPtr(*in.Theme.FontFamily)
	}
	if in.Theme.MonoFontFamily != nil {
		if utf8.RuneCountInString(*in.Theme.MonoFontFamily) > maxFontFamilyLen {
			return out, fmt.Errorf("theme.monoFontFamily must be at most %d characters", maxFontFamilyLen)
		}
		out.Theme.MonoFontFamily = stringPtr(*in.Theme.MonoFontFamily)
	}

	// Strings
	if in.Strings.TextDirection != nil {
		if !textDirections[*in.Strings.TextDirection] {
			return out, errors.New("strings.textDirection must be 'auto', 'ltr', 'rtl', or null")
		}
		out.Strings.TextDirection = stringPtr(*in.Strings.TextDirection)
	}
	if len(in.Strings.Overrides) > maxStringOverrides {
		return out, fmt.Errorf("strings.overrides: at most %d entries", maxStringOverrides)
	}
	for k, v := range in.Strings.Overrides {
		if !overrideKeyRe.MatchString(k) {
			return out, fmt.Errorf("strings.overrides: invalid key %q", k)
		}
		if utf8.RuneCountInString(v) > maxStringOverrideValueLen {
			return out, fmt.Errorf("strings.overrides: values must be at most %d characters", maxStringOverrideValueLen)
		}
		out.Strings.Overrides[k] = v
	}
	if len(in.Strings.Terms) > maxStringTerms {
		return out, fmt.Errorf("strings.terms: at most %d entries", maxStringTerms)
	}
	for k, v := range in.Strings.Terms {
		if strings.TrimSpace(k) == "" || utf8.RuneCountInString(k) > maxStringTermKeyLen {
			return out, fmt.Errorf("strings.terms: key must be 1 to %d characters", maxStringTermKeyLen)
		}
		if utf8.RuneCountInString(v) > maxStringTermValueLen {
			return out, fmt.Errorf("strings.terms: values must be at most %d characters", maxStringTermValueLen)
		}
		out.Strings.Terms[k] = v
	}

	// Reports
	out.Reports.Errors = cloneBoolPtr(in.Reports.Errors)
	out.Reports.Requests = cloneBoolPtr(in.Reports.Requests)
	out.Reports.AutoScreenshot = cloneBoolPtr(in.Reports.AutoScreenshot)
	if in.Reports.Breadcrumbs != nil {
		v := *in.Reports.Breadcrumbs
		if v < 0 || v > maxReportCrumbs {
			return out, fmt.Errorf("reports.breadcrumbs must be from 0 to %d, or null", maxReportCrumbs)
		}
		out.Reports.Breadcrumbs = intPtr(v)
	}

	return out, nil
}

func normalizeProjects(in map[string]RemoteSettingsData) (map[string]RemoteSettingsData, error) {
	out := map[string]RemoteSettingsData{}
	if len(in) > maxSettingsProjects {
		return nil, fmt.Errorf("projects: at most %d project overrides", maxSettingsProjects)
	}
	for name, cfg := range in {
		if !policyName.MatchString(name) {
			return nil, fmt.Errorf("projects: invalid project name %q", name)
		}
		clean, err := normalizeSettingsData(cfg)
		if err != nil {
			return nil, fmt.Errorf("projects.%s: %w", name, err)
		}
		out[name] = clean
	}
	return out, nil
}

// mergeSettings combines global settings with a project override using
// strictest-wins rules for privacy/safety fields and override semantics for
// the remaining non-null fields.
func mergeSettings(global, override RemoteSettingsData) RemoteSettingsData {
	out := defaultRemoteSettings()

	// Privacy: strictest wins.
	out.Privacy.Headers = unionNamesCI(global.Privacy.Headers, override.Privacy.Headers)
	out.Privacy.Keys = unionNamesCI(global.Privacy.Keys, override.Privacy.Keys)
	out.Privacy.Patterns = unionStrings(global.Privacy.Patterns, override.Privacy.Patterns)
	out.Privacy.MaxBodyBytes = minNullableInt(global.Privacy.MaxBodyBytes, override.Privacy.MaxBodyBytes)
	out.Privacy.BodyPreviewBytes = minNullableInt(global.Privacy.BodyPreviewBytes, override.Privacy.BodyPreviewBytes)
	for k, v := range global.Privacy.URLLimits {
		out.Privacy.URLLimits[k] = v
	}
	for k, v := range override.Privacy.URLLimits {
		if existing, ok := out.Privacy.URLLimits[k]; ok {
			if v < existing {
				out.Privacy.URLLimits[k] = v
			}
		} else {
			out.Privacy.URLLimits[k] = v
		}
	}

	// Capture: ignoreUrls unioned, storage=false wins, others override when non-null.
	out.Capture.Print = overrideBool(global.Capture.Print, override.Capture.Print)
	out.Capture.DebugPrint = overrideBool(global.Capture.DebugPrint, override.Capture.DebugPrint)
	out.Capture.Errors = overrideBool(global.Capture.Errors, override.Capture.Errors)
	out.Capture.Network = overrideBool(global.Capture.Network, override.Capture.Network)
	out.Capture.IOHttpClient = overrideBool(global.Capture.IOHttpClient, override.Capture.IOHttpClient)
	out.Capture.Routes = overrideBool(global.Capture.Routes, override.Capture.Routes)
	out.Capture.Storage = falseWinsBool(global.Capture.Storage, override.Capture.Storage)
	out.Capture.IgnoreURLs = unionStrings(global.Capture.IgnoreURLs, override.Capture.IgnoreURLs)

	// Tracking: remoteControl=false wins, others override when non-null.
	out.Tracking.Mode = overrideString(global.Tracking.Mode, override.Tracking.Mode)
	out.Tracking.KeepLastRun = overrideBool(global.Tracking.KeepLastRun, override.Tracking.KeepLastRun)
	out.Tracking.RemoteControl = falseWinsBool(global.Tracking.RemoteControl, override.Tracking.RemoteControl)
	out.Tracking.TimeZone = overrideString(global.Tracking.TimeZone, override.Tracking.TimeZone)
	out.Tracking.Title = overrideString(global.Tracking.Title, override.Tracking.Title)

	// UI: non-null project fields override global.
	out.UI.ShowButton = overrideBool(global.UI.ShowButton, override.UI.ShowButton)
	out.UI.Title = overrideString(global.UI.Title, override.UI.Title)
	out.UI.FollowAppTheme = overrideBool(global.UI.FollowAppTheme, override.UI.FollowAppTheme)
	out.UI.OpenWithTwoFingerHold = overrideBool(global.UI.OpenWithTwoFingerHold, override.UI.OpenWithTwoFingerHold)
	out.UI.Button.Label = overrideString(global.UI.Button.Label, override.UI.Button.Label)
	out.UI.Button.Size = overrideFloat(global.UI.Button.Size, override.UI.Button.Size)
	out.UI.Button.IdleOpacity = overrideFloat(global.UI.Button.IdleOpacity, override.UI.Button.IdleOpacity)
	out.UI.Button.Alignment = overrideString(global.UI.Button.Alignment, override.UI.Button.Alignment)
	if override.UI.Tabs != nil {
		tabs := cloneStrings(*override.UI.Tabs)
		out.UI.Tabs = &tabs
	} else if global.UI.Tabs != nil {
		tabs := cloneStrings(*global.UI.Tabs)
		out.UI.Tabs = &tabs
	}
	if len(override.UI.HiddenMenuItems) > 0 {
		out.UI.HiddenMenuItems = cloneStrings(override.UI.HiddenMenuItems)
	} else {
		out.UI.HiddenMenuItems = cloneStrings(global.UI.HiddenMenuItems)
	}

	// Theme: non-null project fields override global.
	out.Theme.Preset = overrideString(global.Theme.Preset, override.Theme.Preset)
	out.Theme.Accent = overrideString(global.Theme.Accent, override.Theme.Accent)
	for _, colors := range []map[string]string{global.Theme.Colors, override.Theme.Colors} {
		for k, v := range colors {
			out.Theme.Colors[k] = v
		}
	}
	out.Theme.Radius = overrideFloat(global.Theme.Radius, override.Theme.Radius)
	out.Theme.FontFamily = overrideString(global.Theme.FontFamily, override.Theme.FontFamily)
	out.Theme.MonoFontFamily = overrideString(global.Theme.MonoFontFamily, override.Theme.MonoFontFamily)

	// Strings: textDirection overrides when non-null; maps merge with project winning on matching keys.
	out.Strings.TextDirection = overrideString(global.Strings.TextDirection, override.Strings.TextDirection)
	for k, v := range global.Strings.Overrides {
		out.Strings.Overrides[k] = v
	}
	for k, v := range override.Strings.Overrides {
		out.Strings.Overrides[k] = v
	}
	for k, v := range global.Strings.Terms {
		out.Strings.Terms[k] = v
	}
	for k, v := range override.Strings.Terms {
		out.Strings.Terms[k] = v
	}

	out.Reports.Errors = overrideBool(global.Reports.Errors, override.Reports.Errors)
	out.Reports.Requests = overrideBool(global.Reports.Requests, override.Reports.Requests)
	out.Reports.AutoScreenshot = overrideBool(global.Reports.AutoScreenshot, override.Reports.AutoScreenshot)
	out.Reports.Breadcrumbs = cloneIntPtr(global.Reports.Breadcrumbs)
	if override.Reports.Breadcrumbs != nil {
		out.Reports.Breadcrumbs = cloneIntPtr(override.Reports.Breadcrumbs)
	}

	return out
}

func cloneSettingsData(in RemoteSettingsData) RemoteSettingsData {
	out := defaultRemoteSettings()
	out.Privacy.Headers = cloneStrings(in.Privacy.Headers)
	out.Privacy.Keys = cloneStrings(in.Privacy.Keys)
	out.Privacy.Patterns = cloneStrings(in.Privacy.Patterns)
	out.Privacy.MaxBodyBytes = cloneIntPtr(in.Privacy.MaxBodyBytes)
	out.Privacy.BodyPreviewBytes = cloneIntPtr(in.Privacy.BodyPreviewBytes)
	for k, v := range in.Privacy.URLLimits {
		out.Privacy.URLLimits[k] = v
	}
	out.Capture.Print = cloneBoolPtr(in.Capture.Print)
	out.Capture.DebugPrint = cloneBoolPtr(in.Capture.DebugPrint)
	out.Capture.Errors = cloneBoolPtr(in.Capture.Errors)
	out.Capture.Network = cloneBoolPtr(in.Capture.Network)
	out.Capture.IOHttpClient = cloneBoolPtr(in.Capture.IOHttpClient)
	out.Capture.Routes = cloneBoolPtr(in.Capture.Routes)
	out.Capture.Storage = cloneBoolPtr(in.Capture.Storage)
	out.Capture.IgnoreURLs = cloneStrings(in.Capture.IgnoreURLs)

	out.Tracking.Mode = cloneStringPtr(in.Tracking.Mode)
	out.Tracking.KeepLastRun = cloneBoolPtr(in.Tracking.KeepLastRun)
	out.Tracking.RemoteControl = cloneBoolPtr(in.Tracking.RemoteControl)
	out.Tracking.TimeZone = cloneStringPtr(in.Tracking.TimeZone)
	out.Tracking.Title = cloneStringPtr(in.Tracking.Title)

	out.UI.ShowButton = cloneBoolPtr(in.UI.ShowButton)
	out.UI.Title = cloneStringPtr(in.UI.Title)
	out.UI.FollowAppTheme = cloneBoolPtr(in.UI.FollowAppTheme)
	out.UI.OpenWithTwoFingerHold = cloneBoolPtr(in.UI.OpenWithTwoFingerHold)
	out.UI.Button.Label = cloneStringPtr(in.UI.Button.Label)
	out.UI.Button.Size = cloneFloatPtr(in.UI.Button.Size)
	out.UI.Button.IdleOpacity = cloneFloatPtr(in.UI.Button.IdleOpacity)
	out.UI.Button.Alignment = cloneStringPtr(in.UI.Button.Alignment)
	if in.UI.Tabs != nil {
		tabs := cloneStrings(*in.UI.Tabs)
		out.UI.Tabs = &tabs
	}
	out.UI.HiddenMenuItems = cloneStrings(in.UI.HiddenMenuItems)

	out.Theme.Preset = cloneStringPtr(in.Theme.Preset)
	out.Theme.Accent = cloneStringPtr(in.Theme.Accent)
	for k, v := range in.Theme.Colors {
		out.Theme.Colors[k] = v
	}
	out.Theme.Radius = cloneFloatPtr(in.Theme.Radius)
	out.Theme.FontFamily = cloneStringPtr(in.Theme.FontFamily)
	out.Theme.MonoFontFamily = cloneStringPtr(in.Theme.MonoFontFamily)

	out.Strings.TextDirection = cloneStringPtr(in.Strings.TextDirection)
	for k, v := range in.Strings.Overrides {
		out.Strings.Overrides[k] = v
	}
	for k, v := range in.Strings.Terms {
		out.Strings.Terms[k] = v
	}
	out.Reports = cloneReports(in.Reports)
	return out
}

func cloneReports(in RemoteReportsSettings) RemoteReportsSettings {
	return RemoteReportsSettings{
		Errors:         cloneBoolPtr(in.Errors),
		Requests:       cloneBoolPtr(in.Requests),
		AutoScreenshot: cloneBoolPtr(in.AutoScreenshot),
		Breadcrumbs:    cloneIntPtr(in.Breadcrumbs),
	}
}

func cloneProjects(in map[string]RemoteSettingsData) map[string]RemoteSettingsData {
	out := map[string]RemoteSettingsData{}
	for k, v := range in {
		out[k] = cloneSettingsData(v)
	}
	return out
}

func unionNamesCI(a, b []string) []string {
	out := []string{}
	seen := map[string]bool{}
	for _, list := range [][]string{a, b} {
		for _, item := range list {
			lower := strings.ToLower(item)
			if !seen[lower] {
				seen[lower] = true
				out = append(out, item)
			}
		}
	}
	return out
}

func unionStrings(a, b []string) []string {
	out := []string{}
	seen := map[string]bool{}
	for _, list := range [][]string{a, b} {
		for _, item := range list {
			if !seen[item] {
				seen[item] = true
				out = append(out, item)
			}
		}
	}
	return out
}

func minNullableInt(a, b *int) *int {
	if a == nil && b == nil {
		return nil
	}
	if a == nil {
		return intPtr(*b)
	}
	if b == nil {
		return intPtr(*a)
	}
	if *b < *a {
		return intPtr(*b)
	}
	return intPtr(*a)
}

func falseWinsBool(global, override *bool) *bool {
	if (global != nil && !*global) || (override != nil && !*override) {
		return boolPtr(false)
	}
	if override != nil {
		return boolPtr(*override)
	}
	if global != nil {
		return boolPtr(*global)
	}
	return nil
}

func overrideBool(global, override *bool) *bool {
	if override != nil {
		return boolPtr(*override)
	}
	return cloneBoolPtr(global)
}

func overrideString(global, override *string) *string {
	if override != nil {
		return stringPtr(*override)
	}
	return cloneStringPtr(global)
}

func overrideFloat(global, override *float64) *float64 {
	if override != nil {
		return floatPtr(*override)
	}
	return cloneFloatPtr(global)
}

func intPtr(v int) *int           { return &v }
func boolPtr(v bool) *bool        { return &v }
func stringPtr(v string) *string  { return &v }
func floatPtr(v float64) *float64 { return &v }
func cloneIntPtr(p *int) *int {
	if p == nil {
		return nil
	}
	return intPtr(*p)
}
func cloneBoolPtr(p *bool) *bool {
	if p == nil {
		return nil
	}
	return boolPtr(*p)
}
func cloneStringPtr(p *string) *string {
	if p == nil {
		return nil
	}
	return stringPtr(*p)
}
func cloneFloatPtr(p *float64) *float64 {
	if p == nil {
		return nil
	}
	return floatPtr(*p)
}
func cloneStrings(s []string) []string {
	out := make([]string, len(s))
	copy(out, s)
	return out
}

// stageFile writes data next to path. Renaming the result over path replaces the
// file in one step, so a reader sees the old or the new one.
func stageFile(path, prefix string, data []byte) (string, error) {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	tmp, err := os.CreateTemp(dir, prefix+"-*.tmp")
	if err != nil {
		return "", err
	}
	_, err = tmp.Write(data)
	if err == nil {
		err = tmp.Sync()
	}
	if closeErr := tmp.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		os.Remove(tmp.Name())
		return "", err
	}
	return tmp.Name(), nil
}

type settingsStore struct {
	path        string
	historyPath string
	privacyPath string
	mu          sync.RWMutex
	rename      func(from, to string) error
	hub         settingsHub // nil: nobody to tell
}

func newSettingsStore(path, historyPath, privacyPath string) *settingsStore {
	return &settingsStore{
		path:        path,
		historyPath: historyPath,
		privacyPath: privacyPath,
		rename:      os.Rename,
	}
}

func (s *settingsStore) loadLocked() (settingsDocument, error) {
	data, err := os.ReadFile(s.path)
	if errors.Is(err, fs.ErrNotExist) {
		if s.privacyPath != "" {
			legacy := &policyStore{path: s.privacyPath}
			p, perr := legacy.load()
			if perr != nil {
				return defaultSettingsDocument(), perr
			}
			if p.Version > 0 {
				doc := defaultSettingsDocument()
				doc.Version = p.Version
				doc.Settings.Privacy.Headers = cloneStrings(p.Headers)
				doc.Settings.Privacy.Keys = cloneStrings(p.Keys)
				doc.Settings.Privacy.Patterns = cloneStrings(p.Patterns)
				doc.Settings.Privacy.MaxBodyBytes = cloneIntPtr(p.MaxBodyBytes)
				return doc, nil
			}
		}
		return defaultSettingsDocument(), nil
	}
	if err != nil {
		return defaultSettingsDocument(), err
	}
	var in storedSettingsInput
	if err := json.Unmarshal(data, &in); err != nil {
		return defaultSettingsDocument(), err
	}
	if in.Version == nil || *in.Version < 1 || in.Settings == nil {
		return defaultSettingsDocument(), errors.New("stored settings must include version >= 1 and settings")
	}
	if err := validateNote(in.Note); err != nil {
		return defaultSettingsDocument(), err
	}
	cleanSettings, err := normalizeSettingsData(*in.Settings)
	if err != nil {
		return defaultSettingsDocument(), err
	}
	cleanProjects, err := normalizeProjects(in.Projects)
	if err != nil {
		return defaultSettingsDocument(), err
	}
	return settingsDocument{
		Version:   *in.Version,
		UpdatedAt: in.UpdatedAt,
		Note:      in.Note,
		Settings:  cleanSettings,
		Projects:  cleanProjects,
	}, nil
}

func (s *settingsStore) load() (settingsDocument, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadLocked()
}

func (s *settingsStore) loadHistoryLocked() ([]settingsRevision, error) {
	if s.historyPath == "" {
		return []settingsRevision{}, nil
	}
	data, err := os.ReadFile(s.historyPath)
	if errors.Is(err, fs.ErrNotExist) {
		return []settingsRevision{}, nil
	}
	if err != nil {
		return nil, err
	}
	var raw []settingsRevision
	if err := json.Unmarshal(data, &raw); err != nil {
		return nil, err
	}
	if raw == nil {
		return nil, errors.New("stored history must be a JSON array")
	}
	out := make([]settingsRevision, 0, len(raw))
	for _, item := range raw {
		cleanSettings, err := normalizeSettingsData(item.Settings)
		if err != nil {
			return nil, err
		}
		cleanProjects, err := normalizeProjects(item.Projects)
		if err != nil {
			return nil, err
		}
		out = append(out, settingsRevision{
			Version:   item.Version,
			UpdatedAt: item.UpdatedAt,
			Note:      item.Note,
			Settings:  cleanSettings,
			Projects:  cleanProjects,
		})
	}
	return out, nil
}

func (s *settingsStore) loadHistory() ([]settingsRevision, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.loadHistoryLocked()
}

func (s *settingsStore) loadWithHistoryCount() (settingsDocument, int, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	doc, err := s.loadLocked()
	if err != nil {
		return doc, 0, err
	}
	history, herr := s.loadHistoryLocked()
	if herr != nil {
		return doc, 0, nil
	}
	return doc, len(history), nil
}

func (s *settingsStore) persistLocked(doc settingsDocument) (int, error) {
	if err := checkJoinedLimits(doc.Settings, doc.Projects); err != nil {
		return 0, err
	}

	var history []settingsRevision
	if s.historyPath != "" {
		var err error
		history, err = s.loadHistoryLocked()
		if err != nil {
			return 0, fmt.Errorf("%w: %v", errHistoryUnreadable, err)
		}
	}

	// settings.json is the record. Everything is written out before it is
	// replaced, so a full disk changes nothing, and a copy that cannot be put in
	// place afterwards is logged without failing the save.
	type file struct {
		path, prefix, staged string
		value                any
	}
	files := []file{{path: s.path, prefix: "settings", value: doc}}
	if s.privacyPath != "" {
		files = append(files, file{path: s.privacyPath, prefix: "privacy-policy", value: doc.privacyPolicy()})
	}
	count := len(history)
	if s.historyPath != "" {
		rev := settingsRevision{
			Version:   doc.Version,
			UpdatedAt: doc.UpdatedAt,
			Note:      doc.Note,
			Settings:  cloneSettingsData(doc.Settings),
			Projects:  cloneProjects(doc.Projects),
		}
		updated := append([]settingsRevision{rev}, history...)
		if len(updated) > maxSettingsHistory {
			updated = updated[:maxSettingsHistory]
		}
		count = len(updated)
		files = append(files, file{path: s.historyPath, prefix: "settings-history", value: updated})
	}
	defer func() {
		for _, f := range files {
			if f.staged != "" {
				os.Remove(f.staged) // gone already when the rename worked
			}
		}
	}()
	for i := range files {
		raw, err := json.Marshal(files[i].value)
		if err == nil {
			files[i].staged, err = stageFile(files[i].path, files[i].prefix, raw)
		}
		if err != nil {
			return 0, fmt.Errorf("%w: %v", errSettingsNotSaved, err)
		}
	}
	for i, f := range files {
		if err := s.rename(f.staged, f.path); err != nil {
			if i == 0 {
				return 0, fmt.Errorf("%w: %v", errSettingsNotSaved, err)
			}
			log.Printf("settings: version %d is saved, but %s is not updated: %v", doc.Version, f.path, err)
			if f.path == s.historyPath {
				count = len(history)
			}
		}
	}
	return count, nil
}

// reportsKept marks where a save left the reports group out. Panels and CLIs
// from before it existed do that, and must not wipe it.
type reportsKept struct {
	global   bool
	projects map[string]bool
}

func omittedReports(body []byte) reportsKept {
	type group struct {
		Reports *json.RawMessage `json:"reports"`
	}
	var in struct {
		Settings group            `json:"settings"`
		Projects map[string]group `json:"projects"`
	}
	// The body was already parsed; null counts as left out.
	_ = json.Unmarshal(body, &in)
	kept := reportsKept{global: in.Settings.Reports == nil, projects: map[string]bool{}}
	for name, p := range in.Projects {
		kept.projects[name] = p.Reports == nil
	}
	return kept
}

func (s *settingsStore) save(expectedVersion int, note string, settings RemoteSettingsData, projects map[string]RemoteSettingsData, kept ...reportsKept) (settingsDocument, int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	current, err := s.loadLocked()
	if err != nil {
		return settingsDocument{}, 0, fmt.Errorf("%w: %v", errSettingsUnreadable, err)
	}
	if expectedVersion != current.Version {
		return settingsDocument{}, 0, errVersionConflict
	}

	for _, k := range kept {
		if k.global {
			settings.Reports = cloneReports(current.Settings.Reports)
		}
		for name, p := range projects {
			if old, ok := current.Projects[name]; ok && k.projects[name] {
				p.Reports = cloneReports(old.Reports)
				projects[name] = p
			}
		}
	}

	next := settingsDocument{
		Version:   current.Version + 1,
		UpdatedAt: time.Now().UTC().Format(time.RFC3339),
		Note:      note,
		Settings:  settings,
		Projects:  projects,
	}
	count, err := s.persistLocked(next)
	if err != nil {
		return settingsDocument{}, 0, err
	}
	broadcastSettings(s.hub, next.Version, changedProjects(current, next))
	return next, count, nil
}

func (s *settingsStore) rollback(expectedVersion, targetVersion int, note string) (settingsDocument, int, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	current, err := s.loadLocked()
	if err != nil {
		return settingsDocument{}, 0, fmt.Errorf("%w: %v", errSettingsUnreadable, err)
	}
	if expectedVersion != current.Version {
		return settingsDocument{}, 0, errVersionConflict
	}

	history, err := s.loadHistoryLocked()
	if err != nil {
		return settingsDocument{}, 0, fmt.Errorf("%w: %v", errHistoryUnreadable, err)
	}

	var target *settingsRevision
	for i := range history {
		if history[i].Version == targetVersion {
			target = &history[i]
			break
		}
	}
	if target == nil {
		return settingsDocument{}, 0, errVersionNotFound
	}

	resolvedNote := note
	if resolvedNote == "" {
		resolvedNote = fmt.Sprintf("Rolled back to version %d", target.Version)
	}
	next := settingsDocument{
		Version:   current.Version + 1,
		UpdatedAt: time.Now().UTC().Format(time.RFC3339),
		Note:      resolvedNote,
		Settings:  cloneSettingsData(target.Settings),
		Projects:  cloneProjects(target.Projects),
	}
	count, err := s.persistLocked(next)
	if err != nil {
		return settingsDocument{}, 0, err
	}
	broadcastSettings(s.hub, next.Version, changedProjects(current, next))
	return next, count, nil
}

func (s *settingsStore) updatePrivacy(next privacyPolicy) (privacyPolicy, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	current, err := s.loadLocked()
	if err != nil {
		return privacyPolicy{}, fmt.Errorf("%w: %v", errSettingsUnreadable, err)
	}
	if next.Version != current.Version {
		return privacyPolicy{}, errVersionConflict
	}

	updated := settingsDocument{
		Version:   current.Version + 1,
		UpdatedAt: time.Now().UTC().Format(time.RFC3339),
		Note:      "Updated via privacy-policy",
		Settings:  cloneSettingsData(current.Settings),
		Projects:  cloneProjects(current.Projects),
	}
	updated.Settings.Privacy.Headers = cloneStrings(next.Headers)
	updated.Settings.Privacy.Keys = cloneStrings(next.Keys)
	updated.Settings.Privacy.Patterns = cloneStrings(next.Patterns)
	updated.Settings.Privacy.MaxBodyBytes = cloneIntPtr(next.MaxBodyBytes)

	if _, err := s.persistLocked(updated); err != nil {
		return privacyPolicy{}, err
	}
	broadcastSettings(s.hub, updated.Version, changedProjects(current, updated))
	return updated.privacyPolicy(), nil
}

func settingsError(c echo.Context, status int, code, message string) error {
	return c.JSON(status, common.NewErrorResponseWithCode(message, code))
}

func requireSettingsPassword(cfg *config.Config) echo.MiddlewareFunc {
	return func(next echo.HandlerFunc) echo.HandlerFunc {
		return func(c echo.Context) error {
			if !selfMiddleware.IsPasswordSet(cfg) {
				return settingsError(c, http.StatusForbidden, "PASSWORD_REQUIRED",
					"Set a panel password to change settings")
			}
			return next(c)
		}
	}
}

func registerSettings(e *echo.Echo, cfg *config.Config, store *settingsStore) {
	registerSettingsWithIngest(e, cfg, store, ingestAuth{})
}

func registerSettingsWithIngest(e *echo.Echo, cfg *config.Config, store *settingsStore, ingest ingestAuth) {
	requirePassword := requireSettingsPassword(cfg)

	readSettings := func(c echo.Context) error {
		doc, historyCount, err := store.loadWithHistoryCount()
		if err != nil {
			c.Logger().Errorf("settings: %v", err)
			return settingsError(c, http.StatusInternalServerError, "SETTINGS_UNREADABLE",
				"The saved settings cannot be read")
		}
		c.Response().Header().Set("Cache-Control", "no-store")

		project := strings.TrimSpace(c.QueryParam("project"))
		if project != "" {
			merged := doc.Settings
			if override, ok := doc.Projects[project]; ok {
				merged = mergeSettings(doc.Settings, override)
			}
			return c.JSON(http.StatusOK, common.NewSuccessResponse(projectView{
				Version:  doc.Version,
				Settings: merged,
			}))
		}

		return c.JSON(http.StatusOK, common.NewSuccessResponse(settingsView{
			Version:      doc.Version,
			UpdatedAt:    doc.UpdatedAt,
			Note:         doc.Note,
			Settings:     doc.Settings,
			Projects:     doc.Projects,
			Editable:     selfMiddleware.IsPasswordSet(cfg),
			HistoryCount: historyCount,
		}))
	}
	// The upstream Auth lets everyone through when no password is set.
	readWithLogin := selfMiddleware.Auth(cfg)(readSettings)
	e.GET(settingsRoute, func(c echo.Context) error {
		project := strings.TrimSpace(c.QueryParam("project"))
		if project != "" {
			if ingest.enabledFor(project) {
				if !ingest.allowed(project, c.Request().Header.Get("X-LogSpy-Key")) {
					if c.Request().Header.Get("Authorization") != "" {
						return readWithLogin(c)
					}
					return settingsError(c, http.StatusUnauthorized, "INGEST_KEY_REQUIRED",
						"A valid X-LogSpy-Key header is required for this project")
				}
			}
			return readSettings(c)
		}
		return readWithLogin(c)
	})

	e.PUT(settingsRoute, func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxSettingsRequestBytes+1))
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", "Could not read the request")
		}
		if len(body) > maxSettingsRequestBytes {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", "The request is larger than 256 KB")
		}
		var in settingsInput
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", "The request is not valid settings JSON")
		}
		if in.Version == nil || *in.Version < 0 || in.Settings == nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", "version and settings are required")
		}
		if err := validateNote(in.Note); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", err.Error())
		}
		if err := checkSaveShape(body); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", err.Error())
		}
		cleanSettings, err := normalizeSettingsData(*in.Settings)
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", err.Error())
		}
		cleanProjects, err := normalizeProjects(in.Projects)
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", err.Error())
		}
		if err := checkTextNames(cleanSettings, cleanProjects); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", err.Error())
		}

		saved, historyCount, err := store.save(*in.Version, in.Note, cleanSettings, cleanProjects, omittedReports(body))
		if err != nil {
			var limit limitError
			switch {
			case errors.As(err, &limit):
				return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", limit.Error())
			case errors.Is(err, errVersionConflict):
				return settingsError(c, http.StatusConflict, "VERSION_CONFLICT",
					"The settings changed since you loaded them")
			case errors.Is(err, errSettingsUnreadable):
				c.Logger().Errorf("settings: %v", err)
				return settingsError(c, http.StatusInternalServerError, "SETTINGS_UNREADABLE",
					"The saved settings cannot be read")
			case errors.Is(err, errHistoryUnreadable):
				c.Logger().Errorf("settings history: %v", err)
				return settingsError(c, http.StatusInternalServerError, "HISTORY_UNREADABLE",
					"The settings history cannot be read")
			default:
				c.Logger().Errorf("settings: %v", err)
				return settingsError(c, http.StatusInternalServerError, "SETTINGS_NOT_SAVED",
					"The settings could not be saved")
			}
		}

		return c.JSON(http.StatusOK, common.NewSuccessResponse(settingsView{
			Version:      saved.Version,
			UpdatedAt:    saved.UpdatedAt,
			Note:         saved.Note,
			Settings:     saved.Settings,
			Projects:     saved.Projects,
			Editable:     true,
			HistoryCount: historyCount,
		}))
	}, requirePassword, selfMiddleware.Auth(cfg))

	e.GET(settingsHistoryRoute, func(c echo.Context) error {
		revisions, err := store.loadHistory()
		if err != nil {
			c.Logger().Errorf("settings history: %v", err)
			return settingsError(c, http.StatusInternalServerError, "HISTORY_UNREADABLE",
				"The settings history cannot be read")
		}
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(revisions))
	}, selfMiddleware.Auth(cfg))

	e.POST(settingsRollbackRoute, func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxSettingsRequestBytes+1))
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", "Could not read the request")
		}
		if len(body) > maxSettingsRequestBytes {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", "The request is larger than 256 KB")
		}
		var in settingsRollbackInput
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", "The request is not valid rollback JSON")
		}
		if in.Version == nil || *in.Version < 0 || in.TargetVersion == nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", "version and targetVersion are required")
		}
		if err := validateNote(in.Note); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", err.Error())
		}

		saved, historyCount, err := store.rollback(*in.Version, *in.TargetVersion, in.Note)
		if err != nil {
			var limit limitError
			switch {
			case errors.As(err, &limit):
				return settingsError(c, http.StatusBadRequest, "INVALID_SETTINGS", limit.Error())
			case errors.Is(err, errVersionConflict):
				return settingsError(c, http.StatusConflict, "VERSION_CONFLICT",
					"The settings changed since you loaded them")
			case errors.Is(err, errVersionNotFound):
				return settingsError(c, http.StatusNotFound, "VERSION_NOT_FOUND",
					"The requested settings version was not found in history")
			case errors.Is(err, errSettingsUnreadable):
				c.Logger().Errorf("settings: %v", err)
				return settingsError(c, http.StatusInternalServerError, "SETTINGS_UNREADABLE",
					"The saved settings cannot be read")
			case errors.Is(err, errHistoryUnreadable):
				c.Logger().Errorf("settings history: %v", err)
				return settingsError(c, http.StatusInternalServerError, "HISTORY_UNREADABLE",
					"The settings history cannot be read")
			default:
				c.Logger().Errorf("settings rollback: %v", err)
				return settingsError(c, http.StatusInternalServerError, "SETTINGS_NOT_SAVED",
					"The settings could not be saved")
			}
		}

		return c.JSON(http.StatusOK, common.NewSuccessResponse(settingsView{
			Version:      saved.Version,
			UpdatedAt:    saved.UpdatedAt,
			Note:         saved.Note,
			Settings:     saved.Settings,
			Projects:     saved.Projects,
			Editable:     true,
			HistoryCount: historyCount,
		}))
	}, requirePassword, selfMiddleware.Auth(cfg))
}
