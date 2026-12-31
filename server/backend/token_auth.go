package main

import (
	"net/http"
	"strings"

	"github.com/HuolalaTech/page-spy-api/config"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

const (
	apiTokenContextKey = "apiToken"
	apiTokenHeader     = "Bearer lspy_"

	// What a route asks of an API token. "a|b" means either scope is enough.
	needPublic  = "public" // no login needed: the token is ignored
	needNever   = "never"  // never with a token
	needRead    = "read"
	needSymbols = "symbols"
	needControl = "control"
	needAdmin   = "admin"
)

// tokenRouteScopes is keyed by method and route pattern. A route that is not
// listed is refused. A test fails when a route is missing here.
var tokenRouteScopes = map[string]string{
	"POST /api/v1/auth/verify":     needPublic,
	"POST /api/v1/room/create":     needPublic,
	"GET /api/v1/ws/room/join":     needPublic,
	"GET /api/v1/room/check":       needPublic,
	"POST /api/v1/logGroup/upload": needPublic,
	"POST /api/v1/jsonLog/upload":  needPublic,
	"POST /api/v1/log/upload":      needPublic,
	"POST /api/v1/reports/events":  needPublic,
	"POST /api/:project/envelope": needPublic, // Sentry SDK ingest, keyed by the DSN key
	"POST /api/:project/envelope/": needPublic, // Sentry SDK ingest, keyed by the DSN key
	"POST /api/:project/store": needPublic, // Sentry SDK ingest, keyed by the DSN key
	"POST /api/:project/store/": needPublic, // Sentry SDK ingest, keyed by the DSN key
	"GET /api/v1/privacy-policy":   needPublic,
	"GET /*":                       needPublic,

	"GET /api/v1/auth/status":                            needRead,
	"GET /api/v1/auth/whoami":                            needRead,
	"GET /api/v1/room/list":                              needRead,
	"GET /api/v1/log/count":                              needRead,
	"GET /api/v1/log/download":                           needRead,
	"GET /api/v1/log/list":                               needRead,
	"GET /api/v1/logGroup/list":                          needRead,
	"GET /api/v1/logGroup/files":                         needRead,
	"GET /api/v1/settings":                               needRead,
	"GET /api/v1/settings/history":                       needRead,
	"GET /api/v1/system/health":                          needRead,
	"GET /api/v1/reports/summary":                        needRead,
	"GET /api/v1/reports/releases":                       needRead,
	"GET /api/v1/reports/issues":                         needRead,
	"GET /api/v1/reports/issues/:id":                     needRead,
	"GET /api/v1/reports/issues/:id/events/:eventId":     needRead,
	"GET /api/v1/reports/issues/:id/notes":               needRead,
	"GET /api/v1/reports/issues/:id/screenshots":         needRead,
	"GET /api/v1/reports/screenshots/:shotId":            needRead,
	"GET /api/v1/symbols":                                needRead + "|" + needSymbols,
	"POST /api/v1/symbols":                               needSymbols,
	"DELETE /api/v1/symbols/:project/:version/:platform": needSymbols,

	"POST /api/v1/reports/issues/status":                    needControl,
	"POST /api/v1/reports/issues/merge":                     needControl,
	"POST /api/v1/reports/issues/:id/notes":                 needControl,
	"DELETE /api/v1/reports/issues/:id/notes/:noteId":       needControl,
	"PUT /api/v1/reports/issues/:id/meta":                   needControl,
	"POST /api/v1/reports/issues/:id/screenshots":           needControl,
	"DELETE /api/v1/reports/issues/:id/screenshots/:shotId": needControl,

	"DELETE /api/v1/reports/issues":  needAdmin,
	"DELETE /api/v1/log/delete":      needAdmin,
	"DELETE /api/v1/logGroup/delete": needAdmin,
	"POST /api/v1/recordings/prune":  needAdmin,
	"PUT /api/v1/settings":           needAdmin,
	"POST /api/v1/settings/rollback": needAdmin,
	"PUT /api/v1/privacy-policy":     needAdmin,
	// Webhook URLs often hold a secret, so reading them is an admin task.
	"GET /api/v1/webhooks":            needAdmin,
	"GET /api/v1/webhooks/deliveries": needAdmin,
	"POST /api/v1/webhooks":           needAdmin,
	"PUT /api/v1/webhooks/:id":        needAdmin,
	"DELETE /api/v1/webhooks/:id":     needAdmin,
	"POST /api/v1/webhooks/:id/test":  needAdmin,
	"GET /api/v1/audit":               needAdmin,
	"GET /api/v1/tokens":              needAdmin,

	"POST /api/v1/tokens":       needNever,
	"DELETE /api/v1/tokens/:id": needNever,
}

// roleScopes is the most a role may do, whatever the token record says.
var roleScopes = map[string]map[string]bool{
	"viewer":    {needRead: true},
	"developer": {needRead: true, needControl: true, needSymbols: true},
	"admin":     {needRead: true, needControl: true, needSymbols: true, needAdmin: true},
}

// tokenAllows reports whether the record may do what need asks. The admin
// scope covers every other scope, but only for the admin role.
func tokenAllows(rec apiTokenRecord, need string) bool {
	for _, want := range strings.Split(need, "|") {
		if !roleScopes[rec.Role][want] {
			continue
		}
		for _, sc := range rec.Scopes {
			if sc == want || (sc == needAdmin && rec.Role == "admin") {
				return true
			}
		}
	}
	return false
}

// tokenAuth lets "Authorization: Bearer lspy_..." requests in. It does nothing
// when no password is set or for any other header.
func tokenAuth(cfg *config.Config, store *rbacStore) echo.MiddlewareFunc {
	// The upstream code sets the JWT secret on first use without a lock. Set it
	// now, so the JWT made below and its check always use the same secret.
	if selfMiddleware.IsPasswordSet(cfg) {
		selfMiddleware.InitJWTSecret(cfg)
	}
	return func(next echo.HandlerFunc) echo.HandlerFunc {
		return func(c echo.Context) error {
			req := c.Request()
			header := req.Header.Get("Authorization")
			if !selfMiddleware.IsPasswordSet(cfg) || !strings.HasPrefix(header, apiTokenHeader) {
				return next(c)
			}
			need := tokenRouteScopes[req.Method+" "+c.Path()]
			if need == needPublic {
				req.Header.Del("Authorization")
				return next(c)
			}
			rec, err := store.lookupToken(strings.TrimPrefix(header, "Bearer "))
			if err == errTokenExpired {
				return settingsError(c, http.StatusUnauthorized, "API_TOKEN_EXPIRED", "This API token has expired")
			}
			if err != nil {
				return settingsError(c, http.StatusUnauthorized, "API_TOKEN_INVALID", "This API token is not valid")
			}
			if need == "" || need == needNever {
				return settingsError(c, http.StatusForbidden, "API_TOKEN_NOT_ALLOWED",
					"API tokens cannot be used here. Log in with the password")
			}
			if !tokenAllows(rec, need) {
				return settingsError(c, http.StatusForbidden, "API_TOKEN_SCOPE",
					"This API token needs the "+strings.ReplaceAll(need, "|", " or ")+" scope and a role that allows it")
			}

			// The upstream Auth only takes a JWT. It stays inside this request.
			jwt, _, err := selfMiddleware.GenerateToken(cfg)
			if err != nil {
				return settingsError(c, http.StatusInternalServerError, "API_TOKEN_FAILED", "Could not check the API token")
			}
			req.Header.Set("Authorization", "Bearer "+jwt)
			defer req.Header.Del("Authorization")
			c.Set(apiTokenContextKey, rec)

			err = next(c)
			status := c.Response().Status
			if err == nil && req.Method != http.MethodGet && status >= 200 && status < 300 {
				store.recordAudit("token:"+rec.Name, rec.Role, req.Method+" "+c.Path(), req.URL.Path, "")
			}
			return err
		}
	}
}
