package main

import (
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
)

func TestWebhookFormatAndSignature(t *testing.T) {
	p := webhookPayload{
		Event:     "issue.new",
		Timestamp: 123456,
		Project:   "shop",
		Issue: &issueAlert{
			Event:   "issue.new",
			IssueID: "abc",
			Project: "shop",
			Kind:    "error",
			Title:   "StateError <bad>",
			Message: "oops & stuff",
		},
	}

	slack, err := formatWebhookBody(webhookRecord{Provider: "slack"}, p)
	if err != nil || !strings.Contains(string(slack), "attachments") {
		t.Fatalf("unexpected slack body: %s err=%v", slack, err)
	}
	discord, err := formatWebhookBody(webhookRecord{Provider: "discord"}, p)
	if err != nil || !strings.Contains(string(discord), "embeds") {
		t.Fatalf("unexpected discord body: %s err=%v", discord, err)
	}
	tg, err := formatWebhookBody(webhookRecord{Provider: "telegram", TelegramChatID: "42"}, p)
	if err != nil {
		t.Fatalf("unexpected telegram error: %v", err)
	}
	var tgObj struct {
		Text string `json:"text"`
	}
	if err := json.Unmarshal(tg, &tgObj); err != nil {
		t.Fatalf("invalid telegram json: %v", err)
	}
	if !strings.Contains(tgObj.Text, "&lt;bad&gt;") || !strings.Contains(tgObj.Text, "&amp;") {
		t.Fatalf("telegram output must HTML-escape untrusted text: %s", tgObj.Text)
	}
}

func TestWebhookDeliveryAndHMAC(t *testing.T) {
	var gotSig, gotEvent string
	var gotBody []byte
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotSig = r.Header.Get("X-LogSpy-Signature")
		gotEvent = r.Header.Get("X-LogSpy-Event")
		gotBody, _ = io.ReadAll(r.Body)
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	t.Setenv("WEBHOOKS_ALLOW_PRIVATE", "1")
	mgr := newWebhookManager(filepath.Join(t.TempDir(), "webhooks.json"))
	h := webhookRecord{
		ID:       "w1",
		Name:     "Ops",
		Enabled:  true,
		Provider: "generic",
		URL:      srv.URL,
		Secret:   "top-secret",
		Events:   []string{"issue.new"},
	}
	d := mgr.deliver(h, webhookPayload{Event: "issue.new", Project: "shop", Test: true})
	if !d.OK || d.Status != 200 {
		t.Fatalf("expected OK delivery, got %+v", d)
	}
	if gotEvent != "issue.new" {
		t.Fatalf("unexpected event header: %s", gotEvent)
	}
	mac := hmac.New(sha256.New, []byte("top-secret"))
	mac.Write(gotBody)
	want := "sha256=" + hex.EncodeToString(mac.Sum(nil))
	if gotSig != want {
		t.Fatalf("signature mismatch: got %s want %s", gotSig, want)
	}
}

func TestWebhookSSRFBlocked(t *testing.T) {
	blocked := []string{
		"http://127.0.0.1:6752/api/v1/system/health",
		"http://[::1]:6752/hook",
		"http://[::ffff:127.0.0.1]:6752/hook",
		"http://169.254.169.254/latest/meta-data/",
		"http://10.0.0.1/hook",
		"http://192.168.1.10/hook",
		"http://100.64.0.1/hook",
		"http://localhost:8080/hook",
		"http://service.internal/hook",
	}
	for _, raw := range blocked {
		if _, err := cleanWebhookURL(raw, false); err == nil {
			t.Errorf("expected SSRF URL to be rejected: %s", raw)
		}
	}
	if _, err := cleanWebhookURL("https://hooks.example.com/notify", false); err != nil {
		t.Fatalf("expected public webhook URL to be allowed: %v", err)
	}

	hits := 0
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits++
		w.WriteHeader(http.StatusOK)
	}))
	defer srv.Close()

	t.Setenv("WEBHOOKS_ALLOW_PRIVATE", "")
	mgr := newWebhookManager(filepath.Join(t.TempDir(), "webhooks.json"))
	d := mgr.deliver(webhookRecord{
		ID:       "w-ssrf",
		Name:     "Blocked",
		Enabled:  true,
		Provider: "generic",
		URL:      srv.URL,
		Events:   []string{"issue.new"},
	}, webhookPayload{Event: "issue.new", Project: "shop", Test: true})
	if d.OK || d.Status != 0 || hits != 0 {
		t.Fatalf("expected loopback delivery to be blocked, got delivery=%+v hits=%d", d, hits)
	}

	redirSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, srv.URL, http.StatusFound)
	}))
	defer redirSrv.Close()

	t.Setenv("WEBHOOKS_ALLOW_PRIVATE", "1")
	mgrAllow := newWebhookManager(filepath.Join(t.TempDir(), "webhooks.json"))
	dr := mgrAllow.deliver(webhookRecord{
		ID:       "w-redir",
		Name:     "Redirect",
		Enabled:  true,
		Provider: "generic",
		URL:      redirSrv.URL,
		Events:   []string{"issue.new"},
	}, webhookPayload{Event: "issue.new", Project: "shop", Test: true})
	if dr.OK || hits != 0 {
		t.Fatalf("expected redirect not to be followed, got delivery=%+v hits=%d", dr, hits)
	}
}
