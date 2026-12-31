package logspy

import (
	"regexp"
	"strings"
)

// Pattern is a kind of secret LOGSPY finds by its shape in any text.
type Pattern string

const (
	// PatternJWT matches JSON web tokens, signed or not.
	PatternJWT Pattern = "jwt"
	// PatternAuthScheme matches the credential after `Bearer` or `Basic`.
	PatternAuthScheme Pattern = "auth_scheme"
	// PatternNamedValue matches the value in `name=value`, `name: value` or
	// `"name":"value"`, where the name is one of the secret names.
	PatternNamedValue Pattern = "named_value"
	// PatternURLUserinfo matches the password in `scheme://user:password@host`.
	PatternURLUserinfo Pattern = "url_userinfo"
	// PatternCard matches payment card numbers, checked with the Luhn sum.
	PatternCard Pattern = "card"
	// PatternPhone matches phone numbers. Off by default.
	PatternPhone Pattern = "phone"
	// PatternIranNationalID matches Iranian national ids. Off by default.
	PatternIranNationalID Pattern = "iran_national_id"
)

// DefaultPatterns is what is hidden by its shape unless the app says otherwise.
func DefaultPatterns() []Pattern {
	return []Pattern{PatternJWT, PatternAuthScheme, PatternNamedValue, PatternURLUserinfo, PatternCard}
}

type patternSet map[Pattern]bool

func newPatternSet(list []Pattern) patternSet {
	s := patternSet{}
	for _, p := range list {
		s[p] = true
	}
	return s
}

// nameSet holds normalized secret names.
type nameSet map[string]struct{}

func newNameSet(lists ...[]string) nameSet {
	s := nameSet{}
	for _, list := range lists {
		for _, n := range list {
			s[normalizeKey(n)] = struct{}{}
		}
	}
	return s
}

func (n nameSet) has(name string) bool {
	_, ok := n[name]
	return ok
}

func normalizeKey(key string) string {
	key = strings.ToLower(key)
	key = strings.ReplaceAll(key, "_", "")
	return strings.ReplaceAll(key, "-", "")
}

// isSecretName also accepts `auth.token`: the last part of a dotted name counts.
func isSecretName(name string, names nameSet) bool {
	if names.has(normalizeKey(name)) {
		return true
	}
	dot := strings.LastIndexByte(name, '.')
	return dot >= 0 && names.has(normalizeKey(name[dot+1:]))
}

// This is a port of the patterns of the Swift and JS SDKs, tested with
// packages/logspy/test/format/vectors.json. The text is read as bytes: every
// character that matters is ASCII, and UTF-8 never holds one inside another.

const (
	redacted      = "<redacted>"
	redactedInURL = "%3Credacted%3E"
)

var (
	dataURLRe  = regexp.MustCompile(`data:[\w/+.-]{0,100};base64,[A-Za-z0-9+/=]*`)
	schemeRe   = regexp.MustCompile(`(?i)(bearer|basic)( +)([A-Za-z0-9._~+/=-]+)`)
	userInfoRe = regexp.MustCompile(`://([^:/?#\s@"'<>]*):[^/?#\s"']*@`)
)

// replaceRe replaces each match of re in text by what fn makes of its groups.
func replaceRe(re *regexp.Regexp, text string, fn func(groups []string) string) string {
	locs := re.FindAllStringSubmatchIndex(text, -1)
	if len(locs) == 0 {
		return text
	}
	var b strings.Builder
	from := 0
	for _, loc := range locs {
		b.WriteString(text[from:loc[0]])
		groups := make([]string, len(loc)/2)
		for g := range groups {
			if loc[2*g] >= 0 {
				groups[g] = text[loc[2*g]:loc[2*g+1]]
			}
		}
		b.WriteString(fn(groups))
		from = loc[1]
	}
	b.WriteString(text[from:])
	return b.String()
}

// applyPatterns is `text` with what `patterns` find replaced. `names` are
// normalized secret names. A `data:` URL is left as it is.
func applyPatterns(text string, patterns patternSet, names nameSet) string {
	if text == "" || len(patterns) == 0 || strings.HasPrefix(text, "data:") {
		return text
	}
	if !strings.Contains(text, ";base64,") {
		return applyAll(text, patterns, names)
	}
	var b strings.Builder
	from := 0
	for _, loc := range dataURLRe.FindAllStringIndex(text, -1) {
		b.WriteString(applyAll(text[from:loc[0]], patterns, names))
		b.WriteString(text[loc[0]:loc[1]])
		from = loc[1]
	}
	b.WriteString(applyAll(text[from:], patterns, names))
	return b.String()
}

func applyAll(text string, patterns patternSet, names nameSet) string {
	out := text
	if patterns[PatternJWT] && strings.Contains(out, "eyJ") {
		out = hideJWT(out)
	}
	if patterns[PatternAuthScheme] {
		out = hideAuthScheme(out)
	}
	if patterns[PatternNamedValue] {
		out = hideNamedValues(out, names)
	}
	if patterns[PatternURLUserinfo] && strings.Contains(out, "://") {
		out = userInfoRe.ReplaceAllString(out, "://${1}:"+redacted+"@")
	}
	return hideNumbers(out, patterns)
}

// edit splices replacements into a text.
type edit struct {
	text   string
	out    []byte
	copied int
	any    bool
}

func (e *edit) replace(start, end int) {
	e.out = append(e.out, e.text[e.copied:start]...)
	e.out = append(e.out, redacted...)
	e.copied = end
	e.any = true
}

func (e *edit) result() string {
	if !e.any {
		return e.text
	}
	return string(e.out) + e.text[e.copied:]
}

func isBlank(c byte) bool  { return c == 0x20 || c == 0x09 }
func isDigit(c byte) bool  { return c >= '0' && c <= '9' }
func isLetter(c byte) bool { return (c|0x20) >= 'a' && (c|0x20) <= 'z' }
func isAlnum(c byte) bool  { return isDigit(c) || isLetter(c) }

// isToken is a base64url character.
func isToken(c byte) bool    { return isAlnum(c) || c == '_' || c == '-' }
func isNameChar(c byte) bool { return isToken(c) || c == '.' }

func tokenEnd(s string, from int) int {
	i := from
	for i < len(s) && isToken(s[i]) {
		i++
	}
	return i
}

func hideJWT(s string) string {
	e := &edit{text: s}
	i := 0
	for i+3 <= len(s) {
		if !strings.HasPrefix(s[i:], "eyJ") {
			i++
			continue
		}
		start := i
		i = tokenEnd(s, start)
		if !strings.HasPrefix(s[i:], ".eyJ") {
			continue
		}
		end := tokenEnd(s, i+1)
		more := 0
		// The signature, which may be empty, or the other parts of a JWE.
		for more < 3 && end < len(s) && s[end] == '.' {
			end = tokenEnd(s, end+1)
			more++
		}
		if more == 0 {
			continue
		}
		e.replace(start, end)
		i = end
	}
	return e.result()
}

func hideAuthScheme(s string) string {
	return replaceRe(schemeRe, s, func(g []string) string {
		// A full stop ends the sentence, not the credential.
		value := strings.TrimRight(g[3], ".")
		if len(value) < 8 {
			return g[0]
		}
		rest := value[1:]
		// Prose such as `Bearer authentication failed` stays.
		secret := false
		for i := 0; i < len(value); i++ {
			if !isLetter(value[i]) {
				secret = true
				break
			}
		}
		if !secret {
			hasUpper, hasLower := false, false
			for i := 0; i < len(rest); i++ {
				hasUpper = hasUpper || (rest[i] >= 'A' && rest[i] <= 'Z')
				hasLower = hasLower || (rest[i] >= 'a' && rest[i] <= 'z')
			}
			secret = hasUpper && hasLower
		}
		if !secret {
			return g[0]
		}
		return g[1] + g[2] + redacted + g[3][len(value):]
	})
}

// endsBare: what ends a value without quotes: space, `,` `;` `&` `}` `]` `)`.
func endsBare(c byte) bool {
	switch c {
	case ' ', ',', ';', '&', '}', ']', ')':
		return true
	}
	return c >= 0x09 && c <= 0x0d
}

// wholeLine names have the whole line as their value.
var wholeLine = map[string]bool{"authorization": true, "proxyauthorization": true, "cookie": true, "setcookie": true}
var keptValues = map[string]bool{"null": true, "true": true, "false": true}

func hideNamedValues(s string, names nameSet) string {
	e := &edit{text: s}
	length := len(s)
	i := -1
	for i+1 < length {
		i++
		sep := s[i]
		if sep != ':' && sep != '=' {
			continue
		}
		// The scheme of a URL.
		if sep == ':' && strings.HasPrefix(s[i+1:], "//") {
			continue
		}
		// The name, backwards: `name=`, `name :`, `"name":`, `\"name\":`.
		j := i - 1
		for j >= 0 && isBlank(s[j]) {
			j--
		}
		if j >= 0 && (s[j] == '"' || s[j] == '\'') {
			j--
			for j >= 0 && s[j] == '\\' {
				j--
			}
		}
		nameEnd := j + 1
		for j >= 0 && nameEnd-j <= 128 && isNameChar(s[j]) {
			j--
		}
		nameStart := j + 1
		if nameStart >= nameEnd {
			continue
		}
		name := s[nameStart:nameEnd]
		if !isSecretName(name, names) {
			continue
		}
		if dot := strings.LastIndexByte(name, '.'); dot >= 0 {
			name = name[dot+1:]
		}

		start := i + 1
		for start < length && isBlank(s[start]) {
			start++
		}
		quote := start
		for quote < length && s[quote] == '\\' {
			quote++
		}
		if quote < length && (s[quote] == '"' || s[quote] == '\'') {
			from := quote + 1
			end := closingQuote(s, from, s[quote], quote-start)
			if end > from && !strings.HasPrefix(s[from:], redacted) {
				e.replace(from, end)
				i = end - 1
			}
			continue
		}
		if start >= length {
			continue
		}
		if strings.HasPrefix(s[start:], redacted) || strings.HasPrefix(s[start:], redactedInURL) {
			continue
		}

		end := start
		// `?cookie=a&page=1` is a query, where the value ends at the `&`.
		inQuery := sep == '=' && nameStart > 0 && (s[nameStart-1] == '?' || s[nameStart-1] == '&')
		switch {
		case s[start] == '{' || s[start] == '[':
			end = blockEnd(s, start)
			// Nothing in it.
			if end-start <= 2 {
				continue
			}
		case !inQuery && wholeLine[normalizeKey(name)]:
			for end < length && s[end] != '\n' && s[end] != '\r' {
				end++
			}
			for end > start && isBlank(s[end-1]) {
				end--
			}
		default:
			for end < length && !endsBare(s[end]) {
				end++
			}
		}
		if end <= start {
			continue
		}
		if end-start <= 5 && keptValues[s[start:end]] {
			continue
		}
		e.replace(start, end)
		i = end - 1
	}
	return e.result()
}

// closingQuote is where the quoted value that starts at `from` ends. With
// `escapes` backslashes before its quote, as in JSON inside a string, it ends
// at a quote with that many; a quote inside the value has more.
func closingQuote(s string, from int, quote byte, escapes int) int {
	slashes := 0
	for i := from; i < len(s); i++ {
		if s[i] == '\\' {
			slashes++
			continue
		}
		if s[i] == quote && slashes%(2*escapes+2) == escapes {
			return i - escapes
		}
		slashes = 0
	}
	return len(s)
}

// blockEnd is the index after the `{…}` or `[…]` that opens at `start`.
func blockEnd(s string, start int) int {
	depth := 0
	for i := start; i < len(s); i++ {
		switch s[i] {
		case '"':
			i = closingQuote(s, i+1, '"', 0)
		case '{', '[':
			depth++
		case '}', ']':
			depth--
			if depth == 0 {
				return i + 1
			}
		}
	}
	return len(s)
}

// hideNumbers hides card numbers, phone numbers and national ids.
func hideNumbers(s string, patterns patternSet) string {
	card, phone, national := patterns[PatternCard], patterns[PatternPhone], patterns[PatternIranNationalID]
	if !card && !phone && !national {
		return s
	}
	e := &edit{text: s}
	length := len(s)
	letterBefore := func(start int) bool {
		return start > 0 && (isLetter(s[start-1]) || s[start-1] == '.')
	}
	// A full stop at the end of a sentence is not a decimal point.
	letterAfter := func(end int) bool {
		return end < length && (isLetter(s[end]) || s[end] == '.' && end+1 < length && isAlnum(s[end+1]))
	}
	isMobile := func(at int) bool { return strings.HasPrefix(s[at:], "09") }

	i := 0
	for i < length {
		if !isDigit(s[i]) {
			i++
			continue
		}
		// Digits with single spaces or dashes between them, as groups.
		start := i
		var groups [][2]int
		digits := 0
		group := i
		for {
			for i < length && isDigit(s[i]) {
				i++
			}
			groups = append(groups, [2]int{group, i})
			digits += i - group
			if !(i+1 < length && (s[i] == ' ' || s[i] == '-') && isDigit(s[i+1])) {
				break
			}
			i++
			group = i
		}
		if digits < 9 {
			continue
		}
		end := i
		glued := letterBefore(start) || letterAfter(end)
		if card && !glued && isCard(s, start, end, digits) {
			e.replace(start, end)
			continue
		}
		if phone && !letterAfter(end) {
			if start > 0 && s[start-1] == '+' && digits <= 15 {
				e.replace(start-1, end)
				continue
			}
			if !glued && digits == 11 && isMobile(start) {
				e.replace(start, end)
				continue
			}
		}
		// One group on its own, next to other numbers.
		for _, g := range groups {
			from, to := g[0], g[1]
			if letterBefore(from) || letterAfter(to) {
				continue
			}
			size := to - from
			if card && len(groups) > 1 && isCard(s, from, to, size) ||
				phone && size == 11 && isMobile(from) ||
				national && size == 10 && isNationalID(s, from) {
				e.replace(from, to)
			}
		}
	}
	return e.result()
}

// isCard: 13 to 19 digits that start with 2 to 6 and pass the Luhn sum. A time
// in milliseconds starts with 1.
func isCard(s string, start, end, digits int) bool {
	if digits < 13 || digits > 19 || s[start] < '2' || s[start] > '6' {
		return false
	}
	sum, odd := 0, false
	for k := end - 1; k >= start; k-- {
		if !isDigit(s[k]) {
			continue
		}
		d := int(s[k] - '0')
		if odd {
			d *= 2
			if d > 9 {
				d -= 9
			}
		}
		sum += d
		odd = !odd
	}
	return sum%10 == 0
}

func isNationalID(s string, start int) bool {
	var d [10]int
	same := true
	for k := 0; k < 10; k++ {
		d[k] = int(s[start+k] - '0')
		same = same && d[k] == d[0]
	}
	if same {
		return false
	}
	sum := 0
	for k := 0; k < 9; k++ {
		sum += d[k] * (10 - k)
	}
	rest := sum % 11
	check := rest
	if rest >= 2 {
		check = 11 - rest
	}
	return d[9] == check
}

// hideSplitParts is the parts of one log call with the value after a secret
// name replaced, as in `Log(LevelLog, "token:", token)`. Nothing, `true`,
// `false` and "" stay.
func hideSplitParts(parts []any, patterns patternSet, names nameSet) []any {
	out := make([]any, len(parts))
	copy(out, parts)
	if len(parts) < 2 || !patterns[PatternNamedValue] {
		return out
	}
	for i := 1; i < len(parts); i++ {
		if !saysNothing(parts[i]) && namesNext(parts[i-1], names) {
			out[i] = redacted
		}
	}
	return out
}

func saysNothing(v any) bool {
	switch x := v.(type) {
	case nil, bool:
		return true
	case string:
		return x == ""
	}
	return false
}

// namesNext: `token`, `my password =`, `got accessToken: `.
func namesNext(part any, names nameSet) bool {
	str, ok := part.(string)
	if !ok {
		return false
	}
	text := strings.TrimSpace(str)
	end := len(text)
	if end == 0 {
		return false
	}
	last := text[end-1]
	separated := last == ':' || last == '='
	if separated {
		end = nameEndBefore(text, end-1)
	}
	start := end
	for start > 0 && end-start <= 128 && isNameChar(text[start-1]) {
		start--
	}
	if start == end {
		return false
	}
	// Without a `:` or `=`, only the name on its own: not `refresh the token`.
	if !separated && start > 0 {
		return false
	}
	return isSecretName(text[start:end], names)
}

// nameEndBefore is where the name before the separator ends: before blanks and
// the quote of `"name":` or `\"name\":`.
func nameEndBefore(s string, separator int) int {
	j := separator - 1
	for j >= 0 && isBlank(s[j]) {
		j--
	}
	if j >= 0 && (s[j] == '"' || s[j] == '\'') {
		j--
		for j >= 0 && s[j] == '\\' {
			j--
		}
	}
	return j + 1
}
