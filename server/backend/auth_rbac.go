package main

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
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
	tokensRoute     = "/api/v1/tokens"
	auditRoute      = "/api/v1/audit"
	authWhoamiRoute = "/api/v1/auth/whoami"
	tokensFile      = "data/tokens.json"
	auditFile       = "data/audit.json"
	maxAuditEntries = 200
	maxApiTokens    = 50
)

var validRoles = map[string]bool{
	"admin":     true,
	"developer": true,
	"viewer":    true,
}

var validScopes = map[string]bool{
	"read":    true,
	"control": true,
	"symbols": true,
	"admin":   true,
}

type apiTokenRecord struct {
	ID         string   `json:"id"`
	Name       string   `json:"name"`
	Role       string   `json:"role"`
	Scopes     []string `json:"scopes"`
	TokenHash  string   `json:"tokenHash"`
	Prefix     string   `json:"prefix"`
	CreatedAt  int64    `json:"createdAt"`
	LastUsedAt int64    `json:"lastUsedAt,omitempty"`
	ExpiresAt  int64    `json:"expiresAt,omitempty"`
}

type apiTokenPublicView struct {
	ID         string   `json:"id"`
	Name       string   `json:"name"`
	Role       string   `json:"role"`
	Scopes     []string `json:"scopes"`
	Prefix     string   `json:"prefix"`
	CreatedAt  int64    `json:"createdAt"`
	LastUsedAt int64    `json:"lastUsedAt,omitempty"`
	ExpiresAt  int64    `json:"expiresAt,omitempty"`
}

func (t apiTokenRecord) publicView() apiTokenPublicView {
	return apiTokenPublicView{
		ID:         t.ID,
		Name:       t.Name,
		Role:       t.Role,
		Scopes:     append([]string{}, t.Scopes...),
		Prefix:     t.Prefix,
		CreatedAt:  t.CreatedAt,
		LastUsedAt: t.LastUsedAt,
		ExpiresAt:  t.ExpiresAt,
	}
}

type auditEntry struct {
	ID     string `json:"id"`
	Time   int64  `json:"time"`
	Actor  string `json:"actor"`
	Role   string `json:"role"`
	Action string `json:"action"`
	Target string `json:"target,omitempty"`
	Detail string `json:"detail,omitempty"`
}

type rbacUser struct {
	Username string
	Password string
	Role     string
}

func parseUsersEnv(raw string) []rbacUser {
	var users []rbacUser
	for _, entry := range strings.Split(raw, ",") {
		entry = strings.TrimSpace(entry)
		if entry == "" {
			continue
		}
		parts := strings.Split(entry, ":")
		if len(parts) < 3 {
			continue
		}
		user := strings.TrimSpace(parts[0])
		pass := strings.TrimSpace(parts[1])
		role := strings.TrimSpace(strings.ToLower(parts[2]))
		if user != "" && pass != "" && validRoles[role] {
			users = append(users, rbacUser{Username: user, Password: pass, Role: role})
		}
	}
	return users
}

func hashToken(raw string) string {
	sum := sha256.Sum256([]byte(raw))
	return hex.EncodeToString(sum[:])
}

func generateApiToken() (raw, prefix, hash string, err error) {
	var buf [24]byte
	if _, err = rand.Read(buf[:]); err != nil {
		return "", "", "", err
	}
	raw = "lspy_" + hex.EncodeToString(buf[:])
	prefix = raw[:12]
	return raw, prefix, hashToken(raw), nil
}

type rbacStore struct {
	tokensPath string
	auditPath  string
	now        func() time.Time

	mu     sync.Mutex
	tokens []apiTokenRecord
	audit  []auditEntry
	loaded bool
	// tokensErr is set when the tokens file cannot be parsed. Then no token is
	// accepted and the file is not written.
	tokensErr error
}

var (
	errTokenUnknown  = errors.New("unknown API token")
	errTokenExpired  = errors.New("expired API token")
	errTokensStorage = errors.New("could not read or save the tokens file")
)

func newRBACStore(tokensPath, auditPath string) *rbacStore {
	return &rbacStore{
		tokensPath: tokensPath,
		auditPath:  auditPath,
		now:        time.Now,
	}
}

func (s *rbacStore) loadLocked() error {
	if s.loaded {
		return nil
	}
	if data, err := os.ReadFile(s.tokensPath); err == nil {
		if err := json.Unmarshal(data, &s.tokens); err != nil {
			s.tokens = nil
			s.tokensErr = fmt.Errorf("%w: %v", errTokensStorage, err)
		}
	} else if !errors.Is(err, os.ErrNotExist) {
		return err
	}
	if s.tokens == nil {
		s.tokens = []apiTokenRecord{}
	}
	if data, err := os.ReadFile(s.auditPath); err == nil {
		_ = json.Unmarshal(data, &s.audit)
	} else if !errors.Is(err, os.ErrNotExist) {
		return err
	}
	if s.audit == nil {
		s.audit = []auditEntry{}
	}
	s.loaded = true
	return nil
}

func writeJSONAtomic(path string, v any) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	raw, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, raw, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func (s *rbacStore) createToken(name, role string, scopes []string, expiresInDays int) (apiTokenPublicView, string, error) {
	name = strings.TrimSpace(name)
	if name == "" || len(name) > 80 {
		return apiTokenPublicView{}, "", errors.New("name must be 1 to 80 characters")
	}
	role = strings.TrimSpace(strings.ToLower(role))
	if !validRoles[role] {
		return apiTokenPublicView{}, "", errors.New("role must be admin, developer, or viewer")
	}
	cleanScopes := make([]string, 0, len(scopes))
	seen := map[string]bool{}
	for _, sc := range scopes {
		sc = strings.TrimSpace(strings.ToLower(sc))
		if !validScopes[sc] {
			return apiTokenPublicView{}, "", errors.New("invalid scope: " + sc)
		}
		if !seen[sc] {
			seen[sc] = true
			cleanScopes = append(cleanScopes, sc)
		}
	}
	if len(cleanScopes) == 0 {
		cleanScopes = []string{"read"}
	}
	raw, prefix, hash, err := generateApiToken()
	if err != nil {
		return apiTokenPublicView{}, "", err
	}
	nowMs := s.now().UnixMilli()
	var expMs int64
	if expiresInDays > 0 {
		expMs = s.now().Add(time.Duration(expiresInDays) * 24 * time.Hour).UnixMilli()
	}

	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.loadTokensLocked(); err != nil {
		return apiTokenPublicView{}, "", err
	}
	if len(s.tokens) >= maxApiTokens {
		return apiTokenPublicView{}, "", errors.New("at most 50 API tokens are allowed")
	}
	rec := apiTokenRecord{
		ID:        randomHexID(),
		Name:      name,
		Role:      role,
		Scopes:    cleanScopes,
		TokenHash: hash,
		Prefix:    prefix,
		CreatedAt: nowMs,
		ExpiresAt: expMs,
	}
	if err := s.saveTokensLocked(append(s.tokens[:len(s.tokens):len(s.tokens)], rec)); err != nil {
		return apiTokenPublicView{}, "", err
	}
	return rec.publicView(), raw, nil
}

// loadTokensLocked is loadLocked for work that needs the tokens.
func (s *rbacStore) loadTokensLocked() error {
	if err := s.loadLocked(); err != nil {
		return fmt.Errorf("%w: %v", errTokensStorage, err)
	}
	return s.tokensErr
}

// saveTokensLocked writes the file first, so memory and file stay the same.
func (s *rbacStore) saveTokensLocked(tokens []apiTokenRecord) error {
	if err := writeJSONAtomic(s.tokensPath, tokens); err != nil {
		return fmt.Errorf("%w: %v", errTokensStorage, err)
	}
	s.tokens = tokens
	return nil
}

// revokeToken reports whether the token was found.
func (s *rbacStore) revokeToken(id string) (bool, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.loadTokensLocked(); err != nil {
		return false, err
	}
	for i := range s.tokens {
		if s.tokens[i].ID == id {
			rest := append(append([]apiTokenRecord{}, s.tokens[:i]...), s.tokens[i+1:]...)
			return true, s.saveTokensLocked(rest)
		}
	}
	return false, nil
}

// lookupToken finds the record of a raw token. It does not check scopes.
func (s *rbacStore) lookupToken(raw string) (apiTokenRecord, error) {
	if raw == "" {
		return apiTokenRecord{}, errTokenUnknown
	}
	gotHash := hashToken(raw)
	nowMs := s.now().UnixMilli()
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.loadTokensLocked(); err != nil {
		return apiTokenRecord{}, err
	}
	for i := range s.tokens {
		tok := &s.tokens[i]
		if subtle.ConstantTimeCompare([]byte(tok.TokenHash), []byte(gotHash)) != 1 {
			continue
		}
		if tok.ExpiresAt > 0 && nowMs > tok.ExpiresAt {
			return apiTokenRecord{}, errTokenExpired
		}
		tok.LastUsedAt = nowMs
		return *tok, nil
	}
	return apiTokenRecord{}, errTokenUnknown
}

func (s *rbacStore) verifyToken(raw, requiredScope string) (apiTokenRecord, bool) {
	rec, err := s.lookupToken(raw)
	if err != nil || (requiredScope != "" && !tokenAllows(rec, requiredScope)) {
		return apiTokenRecord{}, false
	}
	return rec, true
}

func (s *rbacStore) listTokens() ([]apiTokenPublicView, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.loadTokensLocked(); err != nil {
		return nil, err
	}
	out := make([]apiTokenPublicView, 0, len(s.tokens))
	for _, t := range s.tokens {
		out = append(out, t.publicView())
	}
	return out, nil
}

func (s *rbacStore) recordAudit(actor, role, action, target, detail string) {
	if s == nil {
		return
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.loadLocked(); err != nil {
		return
	}
	entry := auditEntry{
		ID:     randomHexID(),
		Time:   s.now().UnixMilli(),
		Actor:  actor,
		Role:   role,
		Action: action,
		Target: target,
		Detail: detail,
	}
	s.audit = append([]auditEntry{entry}, s.audit...)
	if len(s.audit) > maxAuditEntries {
		s.audit = s.audit[:maxAuditEntries]
	}
	_ = writeJSONAtomic(s.auditPath, s.audit)
}

func (s *rbacStore) listAudit() ([]auditEntry, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if err := s.loadLocked(); err != nil {
		return nil, err
	}
	out := make([]auditEntry, len(s.audit))
	copy(out, s.audit)
	return out, nil
}

func registerRBAC(e *echo.Echo, cfg *config.Config, store *rbacStore) {
	readAuth := selfMiddleware.Auth(cfg)
	requirePassword := requireSettingsPassword(cfg)
	users := parseUsersEnv(os.Getenv("LOGSPY_USERS"))

	e.GET(authWhoamiRoute, func(c echo.Context) error {
		actor, role := "admin", "admin"
		if rec, ok := c.Get(apiTokenContextKey).(apiTokenRecord); ok {
			actor, role = rec.Name, rec.Role
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"actor":            actor,
			"role":             role,
			"multiUserEnabled": len(users) > 0,
		}))
	}, readAuth)

	e.GET(tokensRoute, func(c echo.Context) error {
		items, err := store.listTokens()
		if err != nil {
			return settingsError(c, http.StatusInternalServerError, "TOKENS_UNREADABLE", "Could not read tokens")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"tokens":   items,
			"editable": selfMiddleware.IsPasswordSet(cfg),
		}))
	}, readAuth)

	e.POST(tokensRoute, func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, 16*1024))
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_TOKEN", "Could not read request")
		}
		var in struct {
			Name          string   `json:"name"`
			Role          string   `json:"role"`
			Scopes        []string `json:"scopes"`
			ExpiresInDays int      `json:"expiresInDays"`
		}
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_TOKEN", "Invalid JSON")
		}
		view, raw, err := store.createToken(in.Name, in.Role, in.Scopes, in.ExpiresInDays)
		if errors.Is(err, errTokensStorage) {
			c.Logger().Errorf("tokens: %v", err)
			return settingsError(c, http.StatusInternalServerError, "TOKENS_NOT_SAVED", "Could not save tokens")
		}
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_TOKEN", err.Error())
		}
		store.recordAudit("admin", "admin", "token.create", view.ID, view.Name)
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"meta":  view,
			"token": raw,
		}))
	}, requirePassword, readAuth)

	e.DELETE(tokensRoute+"/:id", func(c echo.Context) error {
		id := c.Param("id")
		found, err := store.revokeToken(id)
		if err != nil {
			c.Logger().Errorf("tokens: %v", err)
			return settingsError(c, http.StatusInternalServerError, "TOKENS_NOT_SAVED", "Could not revoke the token")
		}
		if !found {
			return settingsError(c, http.StatusNotFound, "TOKEN_NOT_FOUND", "Token not found")
		}
		store.recordAudit("admin", "admin", "token.revoke", id, "")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]bool{"deleted": true}))
	}, requirePassword, readAuth)

	e.GET(auditRoute, func(c echo.Context) error {
		items, err := store.listAudit()
		if err != nil {
			return settingsError(c, http.StatusInternalServerError, "AUDIT_UNREADABLE", "Could not read audit log")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"entries": items,
		}))
	}, readAuth)
}
