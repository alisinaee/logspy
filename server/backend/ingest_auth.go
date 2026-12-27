package main

import (
	"crypto/subtle"
	"net"
	"net/http"
	"os"
	"strings"
)

// ingestAuth guards optional device-facing endpoints (reports ingestion and
// per-project settings reads) with X-LogSpy-Key. When neither global nor
// per-project keys are configured, all requests are allowed unchanged.
type ingestAuth struct {
	global     string
	perProject map[string]string
}

func loadIngestAuth() ingestAuth {
	return parseIngestAuth(os.Getenv("LOGSPY_INGEST_KEY"), os.Getenv("LOGSPY_INGEST_KEYS"))
}

func parseIngestAuth(global, perProjectRaw string) ingestAuth {
	auth := ingestAuth{
		global:     strings.TrimSpace(global),
		perProject: map[string]string{},
	}
	for _, pair := range strings.Split(perProjectRaw, ",") {
		pair = strings.TrimSpace(pair)
		if pair == "" {
			continue
		}
		k, v, ok := strings.Cut(pair, "=")
		if !ok {
			continue
		}
		project := strings.TrimSpace(k)
		secret := strings.TrimSpace(v)
		if project != "" && secret != "" {
			auth.perProject[project] = secret
		}
	}
	return auth
}

func (a ingestAuth) enabledFor(project string) bool {
	if _, ok := a.perProject[project]; ok {
		return true
	}
	return a.global != ""
}

func (a ingestAuth) allowed(project, provided string) bool {
	expected, ok := a.perProject[project]
	if !ok {
		expected = a.global
	}
	if expected == "" {
		return true
	}
	if provided == "" {
		return false
	}
	return subtle.ConstantTimeCompare([]byte(provided), []byte(expected)) == 1
}

// proxyTrust controls whether X-Forwarded-For / X-Real-IP are trusted when
// resolving the client IP for rate limiting.
type proxyTrust struct {
	trustAll bool
	ips      []net.IP
	cidrs    []*net.IPNet
}

func loadProxyTrust() proxyTrust {
	return parseTrustedProxies(os.Getenv("TRUST_PROXY"))
}

func parseTrustedProxies(raw string) proxyTrust {
	var t proxyTrust
	raw = strings.TrimSpace(raw)
	if raw == "" || strings.EqualFold(raw, "false") || raw == "0" {
		return t
	}
	if strings.EqualFold(raw, "true") || raw == "*" || raw == "1" {
		t.trustAll = true
		return t
	}
	for _, part := range strings.Split(raw, ",") {
		part = strings.TrimSpace(part)
		if part == "" {
			continue
		}
		if _, cidr, err := net.ParseCIDR(part); err == nil {
			t.cidrs = append(t.cidrs, cidr)
			continue
		}
		if ip := net.ParseIP(part); ip != nil {
			t.ips = append(t.ips, ip)
		}
	}
	return t
}

func (t proxyTrust) enabled() bool {
	return t.trustAll || len(t.ips) > 0 || len(t.cidrs) > 0
}

func (t proxyTrust) isTrusted(ipStr string) bool {
	if t.trustAll {
		return true
	}
	ip := net.ParseIP(strings.TrimSpace(ipStr))
	if ip == nil {
		return false
	}
	for _, trusted := range t.ips {
		if trusted.Equal(ip) {
			return true
		}
	}
	for _, cidr := range t.cidrs {
		if cidr.Contains(ip) {
			return true
		}
	}
	return false
}

// clientAddress returns the caller IP for rate limiting. When TRUST_PROXY is
// unset, it always returns the direct connection address.
func clientAddress(r *http.Request, trust proxyTrust) string {
	direct := remoteAddress(r)
	if !trust.enabled() || !trust.isTrusted(direct) {
		return direct
	}
	if xff := r.Header.Get("X-Forwarded-For"); xff != "" {
		parts := strings.Split(xff, ",")
		if trust.trustAll {
			for i := len(parts) - 1; i >= 0; i-- {
				ip := strings.TrimSpace(parts[i])
				if ip != "" && net.ParseIP(ip) != nil {
					return ip
				}
			}
		} else {
			// Walk right-to-left and stop at the first hop not in our trusted set.
			for i := len(parts) - 1; i >= 0; i-- {
				ip := strings.TrimSpace(parts[i])
				if ip == "" || net.ParseIP(ip) == nil {
					continue
				}
				if !trust.isTrusted(ip) {
					return ip
				}
			}
		}
	}
	if xri := strings.TrimSpace(r.Header.Get("X-Real-IP")); xri != "" && net.ParseIP(xri) != nil {
		return xri
	}
	return direct
}
