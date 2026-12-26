package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"image"
	"image/color"
	"image/png"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/labstack/echo/v4"
)

func makeTestPNGDataURL(t *testing.T) (string, []byte) {
	t.Helper()
	img := image.NewRGBA(image.Rect(0, 0, 8, 8))
	img.Set(0, 0, color.RGBA{R: 139, G: 92, B: 246, A: 255})
	var buf bytes.Buffer
	if err := png.Encode(&buf, img); err != nil {
		t.Fatal(err)
	}
	raw := buf.Bytes()
	return "data:image/png;base64," + base64.StdEncoding.EncodeToString(raw), raw
}

func TestReportsAutoScreenshotSettingMerge(t *testing.T) {
	on := true
	off := false
	g := defaultRemoteSettings()
	g.Reports.AutoScreenshot = &on
	o := defaultRemoteSettings()
	merged := mergeSettings(g, o)
	if merged.Reports.AutoScreenshot == nil || !*merged.Reports.AutoScreenshot {
		t.Fatalf("expected inherited autoScreenshot=true, got %v", merged.Reports.AutoScreenshot)
	}
	o.Reports.AutoScreenshot = &off
	merged = mergeSettings(g, o)
	if merged.Reports.AutoScreenshot == nil || *merged.Reports.AutoScreenshot {
		t.Fatalf("expected overridden autoScreenshot=false, got %v", merged.Reports.AutoScreenshot)
	}
	cleaned, err := normalizeSettingsData(merged)
	if err != nil {
		t.Fatalf("normalizeSettingsData failed: %v", err)
	}
	if cleaned.Reports.AutoScreenshot == nil || *cleaned.Reports.AutoScreenshot {
		t.Fatalf("expected normalized autoScreenshot=false, got %v", cleaned.Reports.AutoScreenshot)
	}
}

func TestIssueScreenshotsLifecycleAndManualReport(t *testing.T) {
	dir := t.TempDir()
	settings := newSettingsStore(filepath.Join(dir, "settings.json"), filepath.Join(dir, "history.json"), filepath.Join(dir, "privacy.json"))
	reports := newReportStore(filepath.Join(dir, "reports.db"), 30)
	defer reports.close()

	cfg := &config.Config{AuthConfig: &config.AuthConfig{Password: ""}}
	e := echo.New()
	registerReportsWithDeps(e, cfg, settings, reports, ingestAuth{}, proxyTrust{}, nil)

	dataURL, pngBytes := makeTestPNGDataURL(t)

	// 1. Manual report with screenshot succeeds even when reports.errors is OFF.
	manualPayload := map[string]any{
		"v":       1,
		"project": "shop",
		"sdk":     map[string]string{"name": "logspy-flutter", "version": "1.6.0"},
		"app":     map[string]string{"name": "Shop", "version": "2.0.0", "build": "10"},
		"device":  map[string]string{"id": "dev-1", "name": "iPhone", "os": "iOS", "osVersion": "18.1"},
		"events": []map[string]any{
			{
				"id":                "ev-manual-1",
				"time":              reports.now().UnixMilli(),
				"count":             1,
				"kind":              "error",
				"source":            "manual",
				"type":              "ManualReport:HIGH",
				"message":           "Checkout button broken\n\nTapped twice on iOS",
				"route":             "/checkout",
				"screenshot":        dataURL,
				"screenshotSource":  "manual",
				"screenshotCaption": "Red box on broken button",
				"crumbs":            []any{},
			},
		},
	}
	rawBody, _ := json.Marshal(manualPayload)
	req := httptest.NewRequest(http.MethodPost, reportsEventsRoute, bytes.NewReader(rawBody))
	rec := httptest.NewRecorder()
	e.ServeHTTP(rec, req)
	if rec.Code != http.StatusOK {
		t.Fatalf("expected 200 for manual report, got %d: %s", rec.Code, rec.Body.String())
	}
	var postResp struct {
		Data struct {
			Accepted int      `json:"accepted"`
			IssueIDs []string `json:"issueIds"`
		} `json:"data"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &postResp); err != nil {
		t.Fatal(err)
	}
	if postResp.Data.Accepted != 1 || len(postResp.Data.IssueIDs) != 1 {
		t.Fatalf("unexpected post response: %s", rec.Body.String())
	}
	issueID := postResp.Data.IssueIDs[0]

	// 2. Stored event payload must NOT contain raw base64 data URL.
	evRaw, err := reports.event(issueID, "ev-manual-1")
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(string(evRaw), "data:image/png;base64") {
		t.Fatalf("event payload should not store raw screenshot base64")
	}

	// 3. List issues returns screenshots count == 1.
	listReq := httptest.NewRequest(http.MethodGet, reportsIssuesRoute+"?range=7d", nil)
	listRec := httptest.NewRecorder()
	e.ServeHTTP(listRec, listReq)
	if listRec.Code != http.StatusOK {
		t.Fatalf("list issues failed: %d %s", listRec.Code, listRec.Body.String())
	}
	var listResp struct {
		Data reportList `json:"data"`
	}
	if err := json.Unmarshal(listRec.Body.Bytes(), &listResp); err != nil {
		t.Fatal(err)
	}
	if len(listResp.Data.Items) != 1 || listResp.Data.Items[0].Screenshots != 1 {
		t.Fatalf("expected 1 issue with 1 screenshot, got %+v", listResp.Data.Items)
	}

	// 4. List screenshots inline returns dataUrl.
	shotsReq := httptest.NewRequest(http.MethodGet, reportsIssuesRoute+"/"+issueID+"/screenshots?inline=1", nil)
	shotsRec := httptest.NewRecorder()
	e.ServeHTTP(shotsRec, shotsReq)
	if shotsRec.Code != http.StatusOK {
		t.Fatalf("list shots failed: %d %s", shotsRec.Code, shotsRec.Body.String())
	}
	var shotsResp struct {
		Data []issueScreenshot `json:"data"`
	}
	if err := json.Unmarshal(shotsRec.Body.Bytes(), &shotsResp); err != nil {
		t.Fatal(err)
	}
	if len(shotsResp.Data) != 1 || shotsResp.Data[0].DataURL != dataURL || shotsResp.Data[0].Source != "manual" {
		t.Fatalf("unexpected screenshots: %+v", shotsResp.Data)
	}
	shotID := shotsResp.Data[0].ID

	// 5. Raw screenshot endpoint serves PNG bytes.
	rawReq := httptest.NewRequest(http.MethodGet, "/api/v1/reports/screenshots/"+shotID, nil)
	rawRec := httptest.NewRecorder()
	e.ServeHTTP(rawRec, rawReq)
	if rawRec.Code != http.StatusOK || rawRec.Header().Get("Content-Type") != "image/png" || !bytes.Equal(rawRec.Body.Bytes(), pngBytes) {
		t.Fatalf("unexpected raw image response: code=%d ct=%s len=%d", rawRec.Code, rawRec.Header().Get("Content-Type"), rawRec.Body.Len())
	}

	// 6. Upload an additional panel screenshot.
	upBody, _ := json.Marshal(map[string]string{"dataUrl": dataURL, "source": "panel", "caption": "Live capture"})
	upReq := httptest.NewRequest(http.MethodPost, reportsIssuesRoute+"/"+issueID+"/screenshots", bytes.NewReader(upBody))
	upRec := httptest.NewRecorder()
	e.ServeHTTP(upRec, upReq)
	if upRec.Code != http.StatusOK {
		t.Fatalf("upload shot failed: %d %s", upRec.Code, upRec.Body.String())
	}

	// 7. Invalid data URL returns 400.
	badBody, _ := json.Marshal(map[string]string{"dataUrl": "data:text/plain;base64,aGVsbG8="})
	badReq := httptest.NewRequest(http.MethodPost, reportsIssuesRoute+"/"+issueID+"/screenshots", bytes.NewReader(badBody))
	badRec := httptest.NewRecorder()
	e.ServeHTTP(badRec, badReq)
	if badRec.Code != http.StatusBadRequest {
		t.Fatalf("expected 400 for invalid data URL, got %d", badRec.Code)
	}

	// 8. Delete removes DB row and disk file.
	delReq := httptest.NewRequest(http.MethodDelete, reportsIssuesRoute+"/"+issueID+"/screenshots/"+shotID, nil)
	delRec := httptest.NewRecorder()
	e.ServeHTTP(delRec, delReq)
	if delRec.Code != http.StatusOK {
		t.Fatalf("delete shot failed: %d %s", delRec.Code, delRec.Body.String())
	}
	if _, statErr := os.Stat(filepath.Join(dir, "screenshots", shotID+".png")); !os.IsNotExist(statErr) {
		t.Fatalf("expected screenshot file to be deleted, statErr=%v", statErr)
	}
}
