package main

// The privacy policy: rules a panel owner adds on top of what each app already
// hides. Devices read it without a password; changing it needs one.

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"sync"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/HuolalaTech/page-spy-api/serve/common"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

const (
	privacyPolicyRoute = "/api/v1/privacy-policy"
	privacyPolicyFile  = "data/privacy-policy.json"

	maxPolicyRequestBytes = 64 * 1024
	maxPolicyNames        = 100
	maxPolicyBodyBytes    = 2 * 1024 * 1024
)

var policyName = regexp.MustCompile(`^[A-Za-z0-9_.-]{1,64}$`)

var policyPatterns = map[string]bool{
	"jwt":              true,
	"auth_scheme":      true,
	"named_value":      true,
	"url_userinfo":     true,
	"card":             true,
	"phone":            true,
	"iran_national_id": true,
}

type privacyPolicy struct {
	Version      int      `json:"version"`
	Headers      []string `json:"headers"`
	Keys         []string `json:"keys"`
	Patterns     []string `json:"patterns"`
	MaxBodyBytes *int     `json:"maxBodyBytes"`
}

type privacyPolicyView struct {
	privacyPolicy
	Editable bool `json:"editable"`
}

// privacyPolicyInput tells a missing field from an empty one, so that a partial
// body cannot wipe a list.
type privacyPolicyInput struct {
	Version      *int      `json:"version"`
	Headers      *[]string `json:"headers"`
	Keys         *[]string `json:"keys"`
	Patterns     *[]string `json:"patterns"`
	MaxBodyBytes *int      `json:"maxBodyBytes"`
}

func (in privacyPolicyInput) policy() (privacyPolicy, error) {
	p := privacyPolicy{MaxBodyBytes: in.MaxBodyBytes}
	if in.Version == nil || in.Headers == nil || in.Keys == nil || in.Patterns == nil {
		return p, errors.New("version, headers, keys and patterns are required")
	}
	p.Version = *in.Version

	var err error
	if p.Headers, err = cleanNames("headers", *in.Headers); err != nil {
		return p, err
	}
	if p.Keys, err = cleanNames("keys", *in.Keys); err != nil {
		return p, err
	}

	p.Patterns = []string{}
	seen := map[string]bool{}
	for _, id := range *in.Patterns {
		if !policyPatterns[id] {
			return p, errors.New("patterns has an unknown id")
		}
		if !seen[id] {
			seen[id] = true
			p.Patterns = append(p.Patterns, id)
		}
	}

	if p.MaxBodyBytes != nil && (*p.MaxBodyBytes < 0 || *p.MaxBodyBytes > maxPolicyBodyBytes) {
		return p, fmt.Errorf("maxBodyBytes must be from 0 to %d, or null", maxPolicyBodyBytes)
	}
	return p, nil
}

// cleanNames checks a list and drops repeats that differ only in case.
func cleanNames(field string, names []string) ([]string, error) {
	out := []string{}
	seen := map[string]bool{}
	for _, name := range names {
		if !policyName.MatchString(name) {
			return nil, fmt.Errorf("%s: a name is 1 to 64 letters, digits, _ . or -", field)
		}
		lower := strings.ToLower(name)
		if !seen[lower] {
			seen[lower] = true
			out = append(out, name)
		}
	}
	if len(out) > maxPolicyNames {
		return nil, fmt.Errorf("%s: at most %d names", field, maxPolicyNames)
	}
	return out, nil
}

type policyStore struct {
	path string
	// Held from reading the version until the new file is in place.
	mu sync.Mutex
}

// load returns version 0 when nothing was ever saved. A file that cannot be
// read or is not a valid policy is an error, never an empty policy.
func (s *policyStore) load() (privacyPolicy, error) {
	empty := privacyPolicy{Headers: []string{}, Keys: []string{}, Patterns: []string{}}
	data, err := os.ReadFile(s.path)
	if errors.Is(err, fs.ErrNotExist) {
		return empty, nil
	}
	if err != nil {
		return empty, err
	}
	var in privacyPolicyInput
	if err := json.Unmarshal(data, &in); err != nil {
		return empty, err
	}
	p, err := in.policy()
	if err != nil {
		return empty, err
	}
	if p.Version < 1 {
		return empty, errors.New("stored version must be 1 or more")
	}
	return p, nil
}

// write replaces the file in one step, so a reader sees the old or the new one.
func (s *policyStore) write(p privacyPolicy) error {
	data, err := json.Marshal(p)
	if err != nil {
		return err
	}
	dir := filepath.Dir(s.path)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, "privacy-policy-*.tmp")
	if err != nil {
		return err
	}
	// Fails harmlessly once the file has been renamed.
	defer os.Remove(tmp.Name())
	_, err = tmp.Write(data)
	if err == nil {
		err = tmp.Sync()
	}
	if closeErr := tmp.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return err
	}
	return os.Rename(tmp.Name(), s.path)
}

func policyError(c echo.Context, status int, code, message string) error {
	return c.JSON(status, common.NewErrorResponseWithCode(message, code))
}

func registerPrivacyPolicy(e *echo.Echo, cfg *config.Config, path string) {
	store := &policyStore{path: path}

	// The upstream Auth lets everyone through when no password is set.
	requirePassword := func(next echo.HandlerFunc) echo.HandlerFunc {
		return func(c echo.Context) error {
			if !selfMiddleware.IsPasswordSet(cfg) {
				return policyError(c, http.StatusForbidden, "PASSWORD_REQUIRED",
					"Set a panel password to change the privacy rules")
			}
			return next(c)
		}
	}

	e.GET(privacyPolicyRoute, func(c echo.Context) error {
		p, err := store.load()
		if err != nil {
			c.Logger().Errorf("privacy policy: %v", err)
			return policyError(c, http.StatusInternalServerError, "POLICY_UNREADABLE",
				"The saved privacy rules cannot be read")
		}
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(privacyPolicyView{
			privacyPolicy: p,
			Editable:      selfMiddleware.IsPasswordSet(cfg),
		}))
	})

	e.PUT(privacyPolicyRoute, func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxPolicyRequestBytes+1))
		if err != nil {
			return policyError(c, http.StatusBadRequest, "INVALID_POLICY", "Could not read the request")
		}
		if len(body) > maxPolicyRequestBytes {
			return policyError(c, http.StatusBadRequest, "INVALID_POLICY", "The request is larger than 64 KB")
		}
		var in privacyPolicyInput
		if err := json.Unmarshal(body, &in); err != nil {
			return policyError(c, http.StatusBadRequest, "INVALID_POLICY", "The request is not a valid policy")
		}
		next, err := in.policy()
		if err != nil {
			return policyError(c, http.StatusBadRequest, "INVALID_POLICY", err.Error())
		}

		store.mu.Lock()
		defer store.mu.Unlock()
		current, err := store.load()
		if err != nil {
			c.Logger().Errorf("privacy policy: %v", err)
			return policyError(c, http.StatusInternalServerError, "POLICY_UNREADABLE",
				"The saved privacy rules cannot be read")
		}
		if next.Version != current.Version {
			return policyError(c, http.StatusConflict, "VERSION_CONFLICT",
				"The rules changed since you loaded them")
		}
		next.Version++
		if err := store.write(next); err != nil {
			c.Logger().Errorf("privacy policy: %v", err)
			return policyError(c, http.StatusInternalServerError, "POLICY_NOT_SAVED",
				"The rules could not be saved")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(privacyPolicyView{
			privacyPolicy: next,
			Editable:      true,
		}))
	}, requirePassword, selfMiddleware.Auth(cfg))
}
