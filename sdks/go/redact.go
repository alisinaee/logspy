package logspy

import (
	"encoding/json"
	"net/url"
	"regexp"
	"strings"
)

// DefaultHeaders are the header names hidden by default (case-insensitive).
func DefaultHeaders() []string {
	return []string{
		"authorization", "proxy-authorization", "cookie", "set-cookie", "x-api-key",
		"x-auth-token", "x-access-token", "x-csrf-token", "x-xsrf-token",
		"x-session-token", "x-session-id", "x-logspy-key",
	}
}

// DefaultKeys are the body keys and query parameters hidden by default. They
// are compared ignoring case, `_` and `-`.
func DefaultKeys() []string {
	return []string{
		"password", "passwd", "pwd", "new_password", "old_password",
		"current_password", "confirm_password", "secret", "client_secret",
		"client_assertion", "private_key", "authorization", "cookie", "set_cookie",
		"jwt", "bearer_token", "access_token", "refresh_token", "id_token",
		"auth_token", "session_id", "session_token", "csrf_token", "xsrf_token",
		"token", "api_key", "apikey", "otp", "pin", "cvv", "cvv2",
	}
}

// scrubber applies every rule of one config to what LOGSPY records. When a
// step panics, the whole value becomes `<redacted>`.
type scrubber struct {
	headers  map[string]struct{}
	keys     nameSet
	params   nameSet
	names    nameSet
	patterns patternSet
}

func newScrubber(cfg Config, extraHeaders, extraKeys []string) *scrubber {
	headers := cfg.RedactHeaders
	if headers == nil {
		headers = DefaultHeaders()
	}
	keys := cfg.RedactBodyKeys
	if keys == nil {
		keys = DefaultKeys()
	}
	params := cfg.RedactQueryParams
	if params == nil {
		params = DefaultKeys()
	}
	patterns := cfg.RedactPatterns
	if patterns == nil {
		patterns = DefaultPatterns()
	}
	headers = append(append([]string(nil), headers...), extraHeaders...)
	keys = append(append([]string(nil), keys...), extraKeys...)
	params = append(append([]string(nil), params...), extraKeys...)
	s := &scrubber{
		headers:  map[string]struct{}{},
		keys:     newNameSet(keys),
		params:   newNameSet(params),
		names:    newNameSet(keys, params, headers),
		patterns: newPatternSet(patterns),
	}
	for _, h := range headers {
		s.headers[strings.ToLower(h)] = struct{}{}
	}
	return s
}

func guarded(run func() string) (out string) {
	defer func() {
		if recover() != nil {
			out = redacted
		}
	}()
	return run()
}

// isSecret tells whether the value of `name` in an object or a store is secret.
func (s *scrubber) isSecret(name string) bool { return isSecretName(name, s.keys) }

func (s *scrubber) pattern(v string) string { return applyPatterns(v, s.patterns, s.names) }

var jsonStartRe = regexp.MustCompile(`^\s*[\[{]`)

// text is a text that is not a body: a log line, an error, a route.
func (s *scrubber) text(value string) string {
	return guarded(func() string {
		out := redactURLsInText(value, s.params)
		if jsonStartRe.MatchString(out) {
			out = redactBody(out, s.keys, "")
		}
		return s.pattern(out)
	})
}

// parts are the parts of one log call, with what a secret name before them
// hides.
func (s *scrubber) parts(values []any) (out []any) {
	defer func() {
		if recover() != nil {
			out = []any{redacted}
		}
	}()
	return hideSplitParts(values, s.patterns, s.names)
}

// body is a request or response body.
func (s *scrubber) body(value, contentType string) string {
	return guarded(func() string {
		return s.pattern(redactBody(value, s.keys, contentType))
	})
}

func decodeQuery(text string) string {
	if out, err := url.QueryUnescape(text); err == nil {
		return out
	}
	return text
}

var valueRe = regexp.MustCompile(`=([^&#]+)`)

// url is a URL, absolute or relative.
func (s *scrubber) url(value string) string {
	return guarded(func() string {
		out := redactURLParts(value, s.params)
		if cut := strings.IndexAny(out, "?#"); cut >= 0 {
			// As the server reads them: `q=password%3Dabc` is a secret too.
			out = out[:cut] + replaceRe(valueRe, out[cut:], func(g []string) string {
				plain := decodeQuery(g[1])
				if plain != redacted && s.pattern(plain) != plain {
					return "=" + redactedInURL
				}
				return g[0]
			})
		}
		return strings.ReplaceAll(s.pattern(out), redacted, redactedInURL)
	})
}

// headerPairs hides the values of secret headers.
func (s *scrubber) headerPairs(values [][2]string) [][2]string {
	out := make([][2]string, len(values))
	for i, h := range values {
		name, value := h[0], h[1]
		if _, ok := s.headers[strings.ToLower(name)]; ok || (value != "" && s.isSecret(name)) {
			value = redacted
		} else {
			v := value
			value = guarded(func() string { return s.pattern(redactURLsInText(v, s.params)) })
		}
		out[i] = [2]string{name, value}
	}
	return out
}

// fields are names with their values: the value of a secret name is hidden.
func (s *scrubber) fields(values map[string]string) map[string]string {
	out := make(map[string]string, len(values))
	for name, value := range values {
		if value != "" && s.isSecret(name) {
			out[name] = redacted
		} else {
			out[name] = s.text(value)
		}
	}
	return out
}

var (
	urlUserRe    = regexp.MustCompile(`(?i)^([a-z][a-z0-9+.-]*:)?//([^/?#]*)@`)
	urlPairRe    = regexp.MustCompile(`([?#&])([^?#&=]+)=([^&#]+)`)
	quotedUserRe = regexp.MustCompile(`(?i)(https?|wss?)://([^:/?#\s@]+):[^/?#\s@]+@`)
	quotedPairRe = regexp.MustCompile(`([?&#;]([^=?&#;\s'"<>,)]+)=)[^&#;\s'"<>,)]+`)
)

// redactURL is a URL, absolute or relative, without its password and secret
// parameters, in the query and in a `#a=b` fragment.
func redactURL(raw string, params []string) string {
	return redactURLParts(raw, newNameSet(params))
}

func redactURLParts(raw string, names nameSet) string {
	// The last `@` before the path, as browsers read it.
	out := replaceRe(urlUserRe, raw, func(g []string) string {
		colon := strings.IndexByte(g[2], ':')
		if colon < 0 {
			return g[0]
		}
		return g[1] + "//" + g[2][:colon] + ":" + redactedInURL + "@"
	})
	cut := strings.IndexAny(out, "?#")
	if cut < 0 {
		return out
	}
	return out[:cut] + replaceRe(urlPairRe, out[cut:], func(g []string) string {
		if names.has(normalizeKey(decodeQuery(g[2]))) {
			return g[1] + g[2] + "=" + redactedInURL
		}
		return g[0]
	})
}

// redactURLsInText is `text` with the secrets of the URLs quoted in it hidden.
func redactURLsInText(text string, names nameSet) string {
	out := text
	if strings.Contains(out, "://") && strings.Contains(out, "@") {
		out = replaceRe(quotedUserRe, out, func(g []string) string {
			return g[1] + "://" + g[2] + ":" + redacted + "@"
		})
	}
	if !strings.Contains(out, "=") {
		return out
	}
	return replaceRe(quotedPairRe, out, func(g []string) string {
		if names.has(normalizeKey(decodeQuery(g[2]))) {
			return g[1] + redacted
		}
		return g[0]
	})
}

var (
	bodyJSONRe = regexp.MustCompile(`^\x{FEFF}?\s*(?:\d+(?:/[^,\[{]*,)?\d*)?[\[{]`)
	bodyPairRe = regexp.MustCompile(`^[^=&\s<>{}\[\]"]*(?:\[[^\]=&\s]*\])*=`)
	lineNameRe = regexp.MustCompile(`^([^=\r\n]{1,128})=`)
	partNameRe = regexp.MustCompile(`\bname="([^"]*)"`)
)

// redactBody is `body` with the values of secret names replaced. Only JSON,
// form and multipart text is changed; everything else stays as it is.
func redactBody(body string, names nameSet, contentType string) string {
	if body == "" || len(names) == 0 || strings.HasPrefix(body, "data:") {
		return body
	}
	kind := strings.ToLower(contentType)
	if strings.HasPrefix(kind, "multipart/") {
		if strings.HasPrefix(body, "--") {
			return redactMultipart(body, names)
		}
		return redactLines(body, names, false)
	}
	// The text's own shape goes before the label. JSON may stand behind a
	// socket.io packet number, as in `42["auth",{…}]`.
	if bodyJSONRe.MatchString(body) {
		return redactJSONText(body, names)
	}
	if bodyPairRe.MatchString(body) {
		if strings.Contains(body, "\n") {
			return redactLines(body, names, true)
		}
		return redactPairs(body, names)
	}
	if strings.Contains(kind, "json") {
		return redactJSONText(body, names)
	}
	if strings.Contains(kind, "urlencoded") {
		return redactPairs(body, names)
	}
	return body
}

// redactPairs: `a=1&password=2`.
func redactPairs(text string, names nameSet) string {
	parts := strings.Split(text, "&")
	for i, pair := range parts {
		eq := strings.IndexByte(pair, '=')
		if eq < 0 || eq == len(pair)-1 {
			continue
		}
		if names.has(normalizeKey(decodeQuery(pair[:eq]))) {
			parts[i] = pair[:eq+1] + redacted
		}
	}
	return strings.Join(parts, "&")
}

// redactLines: `name=value` lines. A secret value with line breaks is dropped
// up to the next field. With `pairs` a line can hold more fields.
func redactLines(text string, names nameSet, pairs bool) string {
	var out []string
	hiding := false
	for _, line := range strings.Split(text, "\n") {
		if m := lineNameRe.FindStringSubmatch(line); m != nil {
			// A file line names the file, not its content.
			hiding = names.has(normalizeKey(m[1])) && !strings.HasPrefix(line[len(m[0]):], "@")
			if hiding {
				out = append(out, m[0]+redacted)
				continue
			}
		} else if hiding {
			continue
		}
		kept := line
		if pairs {
			kept = redactPairs(line, names)
		}
		// The value may go on in the next line.
		if kept != line {
			hiding = strings.HasSuffix(kept, redacted)
		}
		out = append(out, kept)
	}
	return strings.Join(out, "\n")
}

// redactMultipart reads a raw multipart body. File parts carry a `filename`
// and are not matched.
func redactMultipart(text string, names nameSet) string {
	lines := strings.Split(text, "\n")
	var out []string
	for i := 0; i < len(lines); {
		line := lines[i]
		out = append(out, line)
		i++
		low := strings.ToLower(line)
		if !strings.HasPrefix(low, "content-disposition:") || strings.Contains(low, "filename=") {
			continue
		}
		m := partNameRe.FindStringSubmatch(line)
		hide := m != nil && names.has(normalizeKey(m[1]))
		for i < len(lines) {
			l := lines[i]
			out = append(out, l)
			i++
			if strings.TrimRight(l, "\r") == "" {
				break
			}
		}
		if !hide {
			continue
		}
		j := i
		for j < len(lines) && !strings.HasPrefix(lines[j], "--") {
			j++
		}
		if j > i {
			value := redacted
			if strings.HasSuffix(lines[j-1], "\r") {
				value += "\r"
			}
			out = append(out, value)
			i = j
		}
	}
	return strings.Join(out, "\n")
}

func skipSpace(s string, from int) int {
	i := from
	for i < len(s) && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r') {
		i++
	}
	return i
}

// stringEnd is the index after the string that opens at `start`, or the end.
func stringEnd(s string, start int) int {
	for i := start + 1; i < len(s); i++ {
		if s[i] == '\\' {
			i++
		} else if s[i] == '"' {
			return i + 1
		}
	}
	return len(s)
}

// valueEnd is the index after the JSON value that starts at `start`.
func valueEnd(s string, start int) int {
	if s[start] == '"' {
		return stringEnd(s, start)
	}
	i := start
	if s[start] == '{' || s[start] == '[' {
		depth := 0
		for i < len(s) {
			c := s[i]
			if c == '"' {
				i = stringEnd(s, i)
				continue
			}
			if c == '{' || c == '[' {
				depth++
			}
			if c == '}' || c == ']' {
				depth--
				if depth == 0 {
					return i + 1
				}
			}
			i++
		}
		return len(s)
	}
	for i < len(s) && !strings.ContainsRune(" \t\r\n,}]", rune(s[i])) {
		i++
	}
	return i
}

// redactJSONText splices the text instead of parsing it, so key order,
// numbers and spacing survive, and cut-off JSON is still covered.
func redactJSONText(s string, names nameSet) string {
	var out []byte
	copied, i := 0, 0
	for i < len(s) {
		q := strings.IndexByte(s[i:], '"')
		if q < 0 {
			break
		}
		i += q
		end := stringEnd(s, i)
		colon := skipSpace(s, end)
		if colon >= len(s) || s[colon] != ':' {
			i = end
			continue
		}
		key := s[i+1 : max(i+1, end-1)]
		if strings.Contains(key, `\`) {
			if unq, err := unquoteJSON(s[i:end]); err == nil {
				key = unq
			}
		}
		value := skipSpace(s, colon+1)
		stop := value
		if names.has(normalizeKey(key)) && value < len(s) {
			stop = valueEnd(s, value)
		}
		if stop == value {
			i = colon + 1
			continue
		}
		out = append(out, s[copied:value]...)
		out = append(out, '"')
		out = append(out, redacted...)
		out = append(out, '"')
		copied = stop
		i = stop
	}
	if copied == 0 {
		return s
	}
	return string(out) + s[copied:]
}

func unquoteJSON(quoted string) (string, error) {
	var out string
	err := json.Unmarshal([]byte(quoted), &out)
	return out, err
}
