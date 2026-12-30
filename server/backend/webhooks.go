package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"html"
	"io"
	"net"
	"net/http"
	"net/netip"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/HuolalaTech/page-spy-api/serve/common"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

const (
	webhooksRoute           = "/api/v1/webhooks"
	webhooksDeliveriesRoute = "/api/v1/webhooks/deliveries"
	webhooksFile            = "data/webhooks.json"

	maxWebhooks            = 25
	maxWebhookBodyBytes    = 64 * 1024
	maxWebhookDeliveries   = 50
	maxWebhookQueueSize    = 128
	maxWebhookWorkers      = 2
	maxWebhookCooldownSec  = 86400
	defaultWebhookCooldown = 60
)

var validWebhookProviders = map[string]bool{
	"generic":  true,
	"slack":    true,
	"discord":  true,
	"telegram": true,
}

var validWebhookEvents = map[string]bool{
	"issue.new":          true,
	"issue.regressed":    true,
	"issue.threshold":    true,
	"recording.uploaded": true,
}

type issueAlert struct {
	Event              string `json:"event"`
	IssueID            string `json:"id"`
	Project            string `json:"project"`
	Kind               string `json:"kind"`
	Title              string `json:"title"`
	Message            string `json:"message"`
	Version            string `json:"version"`
	ThresholdCount     int    `json:"thresholdCount,omitempty"`
	ThresholdWindowMin int    `json:"thresholdWindowMin,omitempty"`
}

type recordingAlert struct {
	Project string `json:"project"`
	Title   string `json:"title"`
	Remark  string `json:"remark"`
}

type webhookRecord struct {
	ID                 string   `json:"id"`
	Name               string   `json:"name"`
	Enabled            bool     `json:"enabled"`
	Provider           string   `json:"provider"`
	URL                string   `json:"url"`
	TelegramChatID     string   `json:"telegramChatId,omitempty"`
	Secret             string   `json:"secret,omitempty"`
	Events             []string `json:"events"`
	Projects           []string `json:"projects"`
	CooldownSec        int      `json:"cooldownSec"`
	ThresholdCount     int      `json:"thresholdCount,omitempty"`
	ThresholdWindowMin int      `json:"thresholdWindowMin,omitempty"`
	CreatedAt          int64    `json:"createdAt"`
	UpdatedAt          int64    `json:"updatedAt"`
}

type webhookPublicView struct {
	ID                 string   `json:"id"`
	Name               string   `json:"name"`
	Enabled            bool     `json:"enabled"`
	Provider           string   `json:"provider"`
	URL                string   `json:"url"`
	TelegramChatID     string   `json:"telegramChatId,omitempty"`
	HasSecret          bool     `json:"hasSecret"`
	Events             []string `json:"events"`
	Projects           []string `json:"projects"`
	CooldownSec        int      `json:"cooldownSec"`
	ThresholdCount     int      `json:"thresholdCount,omitempty"`
	ThresholdWindowMin int      `json:"thresholdWindowMin,omitempty"`
	CreatedAt          int64    `json:"createdAt"`
	UpdatedAt          int64    `json:"updatedAt"`
}

func (w webhookRecord) publicView() webhookPublicView {
	return webhookPublicView{
		ID:                 w.ID,
		Name:               w.Name,
		Enabled:            w.Enabled,
		Provider:           w.Provider,
		URL:                w.URL,
		TelegramChatID:     w.TelegramChatID,
		HasSecret:          w.Secret != "",
		Events:             append([]string{}, w.Events...),
		Projects:           append([]string{}, w.Projects...),
		CooldownSec:        w.CooldownSec,
		ThresholdCount:     w.ThresholdCount,
		ThresholdWindowMin: w.ThresholdWindowMin,
		CreatedAt:          w.CreatedAt,
		UpdatedAt:          w.UpdatedAt,
	}
}

type webhookInput struct {
	Name               string   `json:"name"`
	Enabled            *bool    `json:"enabled"`
	Provider           string   `json:"provider"`
	URL                string   `json:"url"`
	TelegramChatID     string   `json:"telegramChatId"`
	Secret             string   `json:"secret"`
	ClearSecret        bool     `json:"clearSecret"`
	Events             []string `json:"events"`
	Projects           []string `json:"projects"`
	CooldownSec        *int     `json:"cooldownSec"`
	ThresholdCount     *int     `json:"thresholdCount"`
	ThresholdWindowMin *int     `json:"thresholdWindowMin"`
}

type webhookDelivery struct {
	ID          string `json:"id"`
	WebhookID   string `json:"webhookId"`
	WebhookName string `json:"webhookName"`
	Event       string `json:"event"`
	Project     string `json:"project,omitempty"`
	Status      int    `json:"status"`
	OK          bool   `json:"ok"`
	Error       string `json:"error,omitempty"`
	DurationMs  int64  `json:"durationMs"`
	Time        int64  `json:"time"`
}

type webhookPayload struct {
	Event     string          `json:"event"`
	Timestamp int64           `json:"timestamp"`
	Project   string          `json:"project,omitempty"`
	Issue     *issueAlert     `json:"issue,omitempty"`
	Recording *recordingAlert `json:"recording,omitempty"`
	Test      bool            `json:"test,omitempty"`
}

type webhookJob struct {
	hook    webhookRecord
	payload webhookPayload
}

type webhookManager struct {
	path         string
	client       *http.Client
	allowPrivate bool
	now          func() time.Time

	mu         sync.Mutex
	hooks      []webhookRecord
	loaded     bool
	cooldowns  map[string]time.Time
	deliveries []webhookDelivery

	queue chan webhookJob
	once  sync.Once
}

var cgnatPrefix = netip.MustParsePrefix("100.64.0.0/10")

func parseBoolEnv(raw string) bool {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "1", "true", "yes":
		return true
	default:
		return false
	}
}

func isBlockedWebhookIP(ip net.IP) bool {
	addr, ok := netip.AddrFromSlice(ip)
	if !ok {
		return true
	}
	addr = addr.Unmap()
	return addr.IsLoopback() ||
		addr.IsPrivate() ||
		addr.IsLinkLocalUnicast() ||
		addr.IsLinkLocalMulticast() ||
		addr.IsMulticast() ||
		addr.IsUnspecified() ||
		cgnatPrefix.Contains(addr)
}

func validateWebhookHost(host string, allowPrivate bool) error {
	h := strings.TrimSuffix(strings.ToLower(strings.TrimSpace(host)), ".")
	if h == "" {
		return errors.New("url host is required")
	}
	if allowPrivate {
		return nil
	}
	if h == "localhost" || strings.HasSuffix(h, ".localhost") ||
		strings.HasSuffix(h, ".local") || strings.HasSuffix(h, ".internal") {
		return errors.New("webhook URL must not target a local or internal host")
	}
	if ip := net.ParseIP(h); ip != nil && isBlockedWebhookIP(ip) {
		return errors.New("webhook URL must not target a private, loopback, or link-local address")
	}
	return nil
}

func newWebhookHTTPClient(allowPrivate bool) *http.Client {
	dialer := &net.Dialer{Timeout: 5 * time.Second, KeepAlive: 30 * time.Second}
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.DialContext = func(ctx context.Context, network, addr string) (net.Conn, error) {
		if allowPrivate {
			return dialer.DialContext(ctx, network, addr)
		}
		host, port, err := net.SplitHostPort(addr)
		if err != nil {
			return nil, err
		}
		if err := validateWebhookHost(host, false); err != nil {
			return nil, err
		}
		if ip := net.ParseIP(host); ip != nil {
			if isBlockedWebhookIP(ip) {
				return nil, errors.New("webhook destination IP is blocked")
			}
			return dialer.DialContext(ctx, network, net.JoinHostPort(ip.String(), port))
		}
		ips, err := net.DefaultResolver.LookupIPAddr(ctx, host)
		if err != nil {
			return nil, err
		}
		if len(ips) == 0 {
			return nil, errors.New("webhook host resolved to no IP addresses")
		}
		for _, ip := range ips {
			if isBlockedWebhookIP(ip.IP) {
				return nil, errors.New("webhook host resolved to a blocked IP address")
			}
		}
		return dialer.DialContext(ctx, network, net.JoinHostPort(ips[0].IP.String(), port))
	}
	return &http.Client{
		Timeout:   10 * time.Second,
		Transport: transport,
		CheckRedirect: func(req *http.Request, via []*http.Request) error {
			return errors.New("webhook redirects are not allowed")
		},
	}
}

func newWebhookManager(path string) *webhookManager {
	allowPrivate := parseBoolEnv(os.Getenv("WEBHOOKS_ALLOW_PRIVATE"))
	return &webhookManager{
		path:         path,
		client:       newWebhookHTTPClient(allowPrivate),
		allowPrivate: allowPrivate,
		now:          time.Now,
		cooldowns:    map[string]time.Time{},
		queue:        make(chan webhookJob, maxWebhookQueueSize),
	}
}

func (m *webhookManager) start() {
	m.once.Do(func() {
		for i := 0; i < maxWebhookWorkers; i++ {
			go func() {
				for job := range m.queue {
					m.deliver(job.hook, job.payload)
				}
			}()
		}
	})
}

func randomHexID() string {
	var b [8]byte
	if _, err := rand.Read(b[:]); err != nil {
		return fmt.Sprintf("%d", time.Now().UnixNano())
	}
	return hex.EncodeToString(b[:])
}

func (m *webhookManager) loadLocked() error {
	if m.loaded {
		return nil
	}
	data, err := os.ReadFile(m.path)
	if errors.Is(err, os.ErrNotExist) {
		m.hooks = []webhookRecord{}
		m.loaded = true
		return nil
	}
	if err != nil {
		return err
	}
	var hooks []webhookRecord
	if err := json.Unmarshal(data, &hooks); err != nil {
		return err
	}
	if hooks == nil {
		hooks = []webhookRecord{}
	}
	m.hooks = hooks
	m.loaded = true
	return nil
}

func (m *webhookManager) saveLocked() error {
	if err := os.MkdirAll(filepath.Dir(m.path), 0o755); err != nil {
		return err
	}
	raw, err := json.MarshalIndent(m.hooks, "", "  ")
	if err != nil {
		return err
	}
	tmp := m.path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, m.path)
}

func (m *webhookManager) list() ([]webhookPublicView, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if err := m.loadLocked(); err != nil {
		return nil, err
	}
	out := make([]webhookPublicView, 0, len(m.hooks))
	for _, h := range m.hooks {
		out = append(out, h.publicView())
	}
	return out, nil
}

func (m *webhookManager) listDeliveries() []webhookDelivery {
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make([]webhookDelivery, len(m.deliveries))
	copy(out, m.deliveries)
	return out
}

func (m *webhookManager) recordDelivery(d webhookDelivery) {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.deliveries = append([]webhookDelivery{d}, m.deliveries...)
	if len(m.deliveries) > maxWebhookDeliveries {
		m.deliveries = m.deliveries[:maxWebhookDeliveries]
	}
}

func cleanWebhookURL(raw string, allowPrivate ...bool) (string, error) {
	trimmed := strings.TrimSpace(raw)
	u, err := url.Parse(trimmed)
	if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" {
		return "", errors.New("url must be a valid http or https URL")
	}
	allow := len(allowPrivate) > 0 && allowPrivate[0]
	if err := validateWebhookHost(u.Hostname(), allow); err != nil {
		return "", err
	}
	return trimmed, nil
}

func normalizeWebhookInput(in webhookInput, existing *webhookRecord, allowPrivate ...bool) (webhookRecord, error) {
	name := strings.TrimSpace(in.Name)
	if name == "" || len(name) > 80 {
		return webhookRecord{}, errors.New("name must be 1 to 80 characters")
	}
	provider := strings.TrimSpace(strings.ToLower(in.Provider))
	if !validWebhookProviders[provider] {
		return webhookRecord{}, errors.New("provider must be generic, slack, discord, or telegram")
	}
	allow := len(allowPrivate) > 0 && allowPrivate[0]
	cleanURL, err := cleanWebhookURL(in.URL, allow)
	if err != nil {
		return webhookRecord{}, err
	}
	chatID := strings.TrimSpace(in.TelegramChatID)
	if provider == "telegram" && chatID == "" {
		return webhookRecord{}, errors.New("telegramChatId is required for telegram webhooks")
	}
	events := make([]string, 0, len(in.Events))
	seenEvents := map[string]bool{}
	for _, ev := range in.Events {
		ev = strings.TrimSpace(ev)
		if !validWebhookEvents[ev] {
			return webhookRecord{}, errors.New("unknown event: " + ev)
		}
		if !seenEvents[ev] {
			seenEvents[ev] = true
			events = append(events, ev)
		}
	}
	if len(events) == 0 {
		return webhookRecord{}, errors.New("select at least one event")
	}
	projects := make([]string, 0, len(in.Projects))
	seenProjects := map[string]bool{}
	for _, p := range in.Projects {
		p = strings.TrimSpace(p)
		if p != "" && !seenProjects[p] {
			seenProjects[p] = true
			projects = append(projects, p)
		}
	}
	cooldown := defaultWebhookCooldown
	if in.CooldownSec != nil {
		cooldown = *in.CooldownSec
	} else if existing != nil {
		cooldown = existing.CooldownSec
	}
	if cooldown < 0 || cooldown > maxWebhookCooldownSec {
		return webhookRecord{}, errors.New("cooldownSec must be between 0 and 86400")
	}
	enabled := true
	if in.Enabled != nil {
		enabled = *in.Enabled
	} else if existing != nil {
		enabled = existing.Enabled
	}
	secret := strings.TrimSpace(in.Secret)
	if existing != nil {
		if in.ClearSecret {
			secret = ""
		} else if secret == "" {
			secret = existing.Secret
		}
	}
	if len(secret) > 256 {
		return webhookRecord{}, errors.New("secret must be at most 256 characters")
	}

	thresholdCount := 0
	thresholdWindow := 0
	if seenEvents["issue.threshold"] {
		thresholdCount = 10
		thresholdWindow = 5
		if in.ThresholdCount != nil {
			thresholdCount = *in.ThresholdCount
		} else if existing != nil && existing.ThresholdCount > 0 {
			thresholdCount = existing.ThresholdCount
		}
		if in.ThresholdWindowMin != nil {
			thresholdWindow = *in.ThresholdWindowMin
		} else if existing != nil && existing.ThresholdWindowMin > 0 {
			thresholdWindow = existing.ThresholdWindowMin
		}
		if thresholdCount < 1 || thresholdCount > 100000 {
			return webhookRecord{}, errors.New("thresholdCount must be between 1 and 100000")
		}
		if thresholdWindow < 1 || thresholdWindow > 1440 {
			return webhookRecord{}, errors.New("thresholdWindowMin must be between 1 and 1440")
		}
	}

	now := time.Now().UnixMilli()
	rec := webhookRecord{
		ID:                 randomHexID(),
		Name:               name,
		Enabled:            enabled,
		Provider:           provider,
		URL:                cleanURL,
		TelegramChatID:     chatID,
		Secret:             secret,
		Events:             events,
		Projects:           projects,
		CooldownSec:        cooldown,
		ThresholdCount:     thresholdCount,
		ThresholdWindowMin: thresholdWindow,
		CreatedAt:          now,
		UpdatedAt:          now,
	}
	if existing != nil {
		rec.ID = existing.ID
		rec.CreatedAt = existing.CreatedAt
	}
	return rec, nil
}

func (m *webhookManager) emitIssue(alert issueAlert) {
	if m == nil {
		return
	}
	m.emit(webhookPayload{
		Event:     alert.Event,
		Timestamp: m.now().UnixMilli(),
		Project:   alert.Project,
		Issue:     &alert,
	}, alert.Event+":"+alert.IssueID)
}

func (m *webhookManager) evaluateThresholds(
	issueIDs []string,
	project string,
	lookup func(issueID string, windowMin int) (int, reportIssue, error),
) {
	if m == nil || len(issueIDs) == 0 || lookup == nil {
		return
	}
	m.mu.Lock()
	if err := m.loadLocked(); err != nil {
		m.mu.Unlock()
		return
	}
	var matching []webhookRecord
	for _, h := range m.hooks {
		if matchesWebhook(h, "issue.threshold", project) {
			matching = append(matching, h)
		}
	}
	m.mu.Unlock()
	if len(matching) == 0 {
		return
	}
	type cacheKey struct {
		issueID string
		window  int
	}
	type cacheVal struct {
		total int
		issue reportIssue
		err   error
	}
	cache := map[cacheKey]cacheVal{}
	for _, issueID := range issueIDs {
		for _, h := range matching {
			cnt, win := h.ThresholdCount, h.ThresholdWindowMin
			if cnt <= 0 {
				cnt = 10
			}
			if win <= 0 {
				win = 5
			}
			ck := cacheKey{issueID, win}
			val, ok := cache[ck]
			if !ok {
				total, issue, err := lookup(issueID, win)
				val = cacheVal{total, issue, err}
				cache[ck] = val
			}
			if val.err != nil || val.total < cnt {
				continue
			}
			m.start()
			m.mu.Lock()
			now := m.now()
			skip := false
			if h.CooldownSec > 0 {
				dedupe := h.ID + "|issue.threshold:" + val.issue.ID
				if last, exists := m.cooldowns[dedupe]; exists && now.Sub(last) < time.Duration(h.CooldownSec)*time.Second {
					skip = true
				} else {
					if len(m.cooldowns) > 2000 {
						m.cooldowns = map[string]time.Time{}
					}
					m.cooldowns[dedupe] = now
				}
			}
			m.mu.Unlock()
			if skip {
				continue
			}
			job := webhookJob{
				hook: h,
				payload: webhookPayload{
					Event:     "issue.threshold",
					Timestamp: now.UnixMilli(),
					Project:   val.issue.Project,
					Issue: &issueAlert{
						Event:              "issue.threshold",
						IssueID:            val.issue.ID,
						Project:            val.issue.Project,
						Kind:               val.issue.Kind,
						Title:              val.issue.Title,
						Message:            val.issue.Message,
						Version:            val.issue.LastVersion,
						ThresholdCount:     val.total,
						ThresholdWindowMin: win,
					},
				},
			}
			select {
			case m.queue <- job:
			default:
				m.recordDelivery(webhookDelivery{
					ID:          randomHexID(),
					WebhookID:   h.ID,
					WebhookName: h.Name,
					Event:       "issue.threshold",
					Project:     val.issue.Project,
					OK:          false,
					Error:       "webhook queue full, dropped",
					Time:        now.UnixMilli(),
				})
			}
		}
	}
}

func (m *webhookManager) emitRecording(alert recordingAlert) {
	if m == nil {
		return
	}
	m.emit(webhookPayload{
		Event:     "recording.uploaded",
		Timestamp: m.now().UnixMilli(),
		Project:   alert.Project,
		Recording: &alert,
	}, "recording.uploaded:"+alert.Project+":"+alert.Title)
}

func matchesWebhook(h webhookRecord, event, project string) bool {
	if !h.Enabled {
		return false
	}
	eventOK := false
	for _, ev := range h.Events {
		if ev == event {
			eventOK = true
			break
		}
	}
	if !eventOK {
		return false
	}
	if len(h.Projects) == 0 {
		return true
	}
	for _, p := range h.Projects {
		if p == project {
			return true
		}
	}
	return false
}

func (m *webhookManager) emit(payload webhookPayload, dedupeKey string) {
	m.start()
	m.mu.Lock()
	if err := m.loadLocked(); err != nil {
		m.mu.Unlock()
		return
	}
	now := m.now()
	var jobs []webhookJob
	for _, h := range m.hooks {
		if !matchesWebhook(h, payload.Event, payload.Project) {
			continue
		}
		if h.CooldownSec > 0 && dedupeKey != "" {
			ck := h.ID + "|" + dedupeKey
			if last, ok := m.cooldowns[ck]; ok && now.Sub(last) < time.Duration(h.CooldownSec)*time.Second {
				continue
			}
			if len(m.cooldowns) > 2000 {
				m.cooldowns = map[string]time.Time{}
			}
			m.cooldowns[ck] = now
		}
		jobs = append(jobs, webhookJob{hook: h, payload: payload})
	}
	m.mu.Unlock()

	for _, job := range jobs {
		select {
		case m.queue <- job:
		default:
			m.recordDelivery(webhookDelivery{
				ID:          randomHexID(),
				WebhookID:   job.hook.ID,
				WebhookName: job.hook.Name,
				Event:       job.payload.Event,
				Project:     job.payload.Project,
				OK:          false,
				Error:       "webhook queue full, dropped",
				Time:        m.now().UnixMilli(),
			})
		}
	}
}

func formatWebhookSummary(p webhookPayload) (title, body string, color int) {
	if p.Test {
		return "LOGSPY Test Notification", "Webhook delivery test succeeded.", 0x8B5CF6
	}
	switch p.Event {
	case "issue.new", "issue.regressed", "issue.threshold":
		if p.Issue == nil {
			return "LOGSPY Issue Event", p.Event, 0xEF4444
		}
		label := "New issue"
		color = 0xEF4444
		if p.Event == "issue.regressed" {
			label = "Issue came back"
			color = 0xF59E0B
		} else if p.Event == "issue.threshold" {
			label = fmt.Sprintf("Spike alert (%d events in %dm)", p.Issue.ThresholdCount, p.Issue.ThresholdWindowMin)
			color = 0xF43F5E
		}
		title = fmt.Sprintf("[%s] %s: %s", p.Project, label, p.Issue.Title)
		body = strings.TrimSpace(p.Issue.Message)
		if len(body) > 500 {
			body = body[:500] + "…"
		}
		return title, body, color
	case "recording.uploaded":
		recTitle := "Recording"
		remark := ""
		if p.Recording != nil {
			if p.Recording.Title != "" {
				recTitle = p.Recording.Title
			}
			remark = p.Recording.Remark
		}
		return fmt.Sprintf("[%s] Recording uploaded: %s", p.Project, recTitle), remark, 0x3B82F6
	default:
		return "LOGSPY Event: " + p.Event, "", 0x8B5CF6
	}
}

func formatWebhookBody(h webhookRecord, p webhookPayload) ([]byte, error) {
	title, body, color := formatWebhookSummary(p)
	switch h.Provider {
	case "slack":
		text := title
		if body != "" {
			text = title + "\n" + body
		}
		return json.Marshal(map[string]any{
			"text": text,
			"attachments": []map[string]any{
				{
					"color": fmt.Sprintf("#%06x", color),
					"title": title,
					"text":  body,
				},
			},
		})
	case "discord":
		return json.Marshal(map[string]any{
			"embeds": []map[string]any{
				{
					"title":       title,
					"description": body,
					"color":       color,
				},
			},
		})
	case "telegram":
		msg := "<b>" + html.EscapeString(title) + "</b>"
		if body != "" {
			msg += "\n" + html.EscapeString(body)
		}
		return json.Marshal(map[string]any{
			"chat_id":    h.TelegramChatID,
			"text":       msg,
			"parse_mode": "HTML",
		})
	default:
		return json.Marshal(p)
	}
}

func signWebhookPayload(secret string, body []byte) string {
	mac := hmac.New(sha256.New, []byte(secret))
	mac.Write(body)
	return "sha256=" + hex.EncodeToString(mac.Sum(nil))
}

func (m *webhookManager) deliver(h webhookRecord, p webhookPayload) webhookDelivery {
	started := m.now()
	d := webhookDelivery{
		ID:          randomHexID(),
		WebhookID:   h.ID,
		WebhookName: h.Name,
		Event:       p.Event,
		Project:     p.Project,
		Time:        started.UnixMilli(),
	}
	if _, err := cleanWebhookURL(h.URL, m.allowPrivate); err != nil {
		d.Error = err.Error()
		m.recordDelivery(d)
		return d
	}
	raw, err := formatWebhookBody(h, p)
	if err != nil {
		d.Error = err.Error()
		m.recordDelivery(d)
		return d
	}
	req, err := http.NewRequest(http.MethodPost, h.URL, bytes.NewReader(raw))
	if err != nil {
		d.Error = err.Error()
		m.recordDelivery(d)
		return d
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("X-LogSpy-Event", p.Event)
	if h.Provider == "generic" && h.Secret != "" {
		req.Header.Set("X-LogSpy-Signature", signWebhookPayload(h.Secret, raw))
	}
	resp, err := m.client.Do(req)
	d.DurationMs = m.now().Sub(started).Milliseconds()
	if err != nil {
		d.Error = err.Error()
		m.recordDelivery(d)
		return d
	}
	defer resp.Body.Close()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	d.Status = resp.StatusCode
	d.OK = resp.StatusCode >= 200 && resp.StatusCode < 300
	if !d.OK {
		d.Error = fmt.Sprintf("HTTP %d", resp.StatusCode)
	}
	m.recordDelivery(d)
	return d
}

func registerWebhooks(e *echo.Echo, cfg *config.Config, mgr *webhookManager) {
	readAuth := selfMiddleware.Auth(cfg)
	requirePassword := requireSettingsPassword(cfg)

	e.GET(webhooksRoute, func(c echo.Context) error {
		hooks, err := mgr.list()
		if err != nil {
			return settingsError(c, http.StatusInternalServerError, "WEBHOOKS_UNREADABLE",
				"The saved webhooks cannot be read")
		}
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"webhooks": hooks,
			"editable": selfMiddleware.IsPasswordSet(cfg),
		}))
	}, readAuth)

	e.GET(webhooksDeliveriesRoute, func(c echo.Context) error {
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"deliveries": mgr.listDeliveries(),
		}))
	}, readAuth)

	e.POST(webhooksRoute, func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxWebhookBodyBytes+1))
		if err != nil || len(body) > maxWebhookBodyBytes {
			return settingsError(c, http.StatusBadRequest, "INVALID_WEBHOOK", "Invalid request body")
		}
		var in webhookInput
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_WEBHOOK", "Request is not valid JSON")
		}
		rec, err := normalizeWebhookInput(in, nil, mgr.allowPrivate)
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_WEBHOOK", err.Error())
		}
		mgr.mu.Lock()
		defer mgr.mu.Unlock()
		if err := mgr.loadLocked(); err != nil {
			return settingsError(c, http.StatusInternalServerError, "WEBHOOKS_UNREADABLE", "Could not load webhooks")
		}
		if len(mgr.hooks) >= maxWebhooks {
			return settingsError(c, http.StatusBadRequest, "INVALID_WEBHOOK", "At most 25 webhooks are supported")
		}
		mgr.hooks = append(mgr.hooks, rec)
		if err := mgr.saveLocked(); err != nil {
			return settingsError(c, http.StatusInternalServerError, "WEBHOOKS_NOT_SAVED", "Could not save webhooks")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(rec.publicView()))
	}, requirePassword, readAuth)

	e.PUT(webhooksRoute+"/:id", func(c echo.Context) error {
		id := c.Param("id")
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxWebhookBodyBytes+1))
		if err != nil || len(body) > maxWebhookBodyBytes {
			return settingsError(c, http.StatusBadRequest, "INVALID_WEBHOOK", "Invalid request body")
		}
		var in webhookInput
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_WEBHOOK", "Request is not valid JSON")
		}
		mgr.mu.Lock()
		defer mgr.mu.Unlock()
		if err := mgr.loadLocked(); err != nil {
			return settingsError(c, http.StatusInternalServerError, "WEBHOOKS_UNREADABLE", "Could not load webhooks")
		}
		idx := -1
		for i := range mgr.hooks {
			if mgr.hooks[i].ID == id {
				idx = i
				break
			}
		}
		if idx < 0 {
			return settingsError(c, http.StatusNotFound, "WEBHOOK_NOT_FOUND", "Webhook not found")
		}
		rec, err := normalizeWebhookInput(in, &mgr.hooks[idx], mgr.allowPrivate)
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_WEBHOOK", err.Error())
		}
		mgr.hooks[idx] = rec
		if err := mgr.saveLocked(); err != nil {
			return settingsError(c, http.StatusInternalServerError, "WEBHOOKS_NOT_SAVED", "Could not save webhooks")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(rec.publicView()))
	}, requirePassword, readAuth)

	e.DELETE(webhooksRoute+"/:id", func(c echo.Context) error {
		id := c.Param("id")
		mgr.mu.Lock()
		defer mgr.mu.Unlock()
		if err := mgr.loadLocked(); err != nil {
			return settingsError(c, http.StatusInternalServerError, "WEBHOOKS_UNREADABLE", "Could not load webhooks")
		}
		idx := -1
		for i := range mgr.hooks {
			if mgr.hooks[i].ID == id {
				idx = i
				break
			}
		}
		if idx < 0 {
			return settingsError(c, http.StatusNotFound, "WEBHOOK_NOT_FOUND", "Webhook not found")
		}
		mgr.hooks = append(mgr.hooks[:idx], mgr.hooks[idx+1:]...)
		if err := mgr.saveLocked(); err != nil {
			return settingsError(c, http.StatusInternalServerError, "WEBHOOKS_NOT_SAVED", "Could not save webhooks")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]bool{"deleted": true}))
	}, requirePassword, readAuth)

	e.POST(webhooksRoute+"/:id/test", func(c echo.Context) error {
		id := c.Param("id")
		mgr.mu.Lock()
		if err := mgr.loadLocked(); err != nil {
			mgr.mu.Unlock()
			return settingsError(c, http.StatusInternalServerError, "WEBHOOKS_UNREADABLE", "Could not load webhooks")
		}
		var target *webhookRecord
		for i := range mgr.hooks {
			if mgr.hooks[i].ID == id {
				h := mgr.hooks[i]
				target = &h
				break
			}
		}
		mgr.mu.Unlock()
		if target == nil {
			return settingsError(c, http.StatusNotFound, "WEBHOOK_NOT_FOUND", "Webhook not found")
		}
		delivery := mgr.deliver(*target, webhookPayload{
			Event:     "issue.new",
			Timestamp: mgr.now().UnixMilli(),
			Project:   "test",
			Test:      true,
		})
		return c.JSON(http.StatusOK, common.NewSuccessResponse(delivery))
	}, requirePassword, readAuth)
}
