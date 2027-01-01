package logspy

import (
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func readVectors(t *testing.T, name string, into any) {
	t.Helper()
	path := filepath.Join("..", "..", "packages", "logspy", "test", "format", name)
	b, err := os.ReadFile(path)
	if err != nil {
		t.Skipf("no shared cases here: %v", err)
	}
	if err := json.Unmarshal(b, into); err != nil {
		t.Fatal(err)
	}
}

func defaultNames() nameSet {
	return newNameSet(DefaultKeys(), DefaultHeaders())
}

func TestSharedTextVectors(t *testing.T) {
	var cases []struct {
		In     string   `json:"in"`
		Out    string   `json:"out"`
		Enable []string `json:"enable"`
	}
	readVectors(t, "vectors.json", &cases)
	if len(cases) < 20 {
		t.Fatalf("only %d cases", len(cases))
	}
	for _, c := range cases {
		patterns := newPatternSet(DefaultPatterns())
		for _, e := range c.Enable {
			patterns[Pattern(e)] = true
		}
		out := applyPatterns(c.In, patterns, defaultNames())
		if out != c.Out {
			t.Errorf("%q: got %q, want %q", c.In, out, c.Out)
		}
		if again := applyPatterns(out, patterns, defaultNames()); again != c.Out {
			t.Errorf("again %q: got %q", c.In, again)
		}
	}
}

func TestSharedPartsVectors(t *testing.T) {
	var cases []struct {
		In  []any `json:"in"`
		Out []any `json:"out"`
		Web bool  `json:"web"`
	}
	readVectors(t, "vectors_parts.json", &cases)
	patterns := newPatternSet(DefaultPatterns())
	names := defaultNames()
	ran := 0
	for _, c := range cases {
		if c.Web { // `%s` places are filled by the browser console only.
			continue
		}
		ran++
		got := hideSplitParts(c.In, patterns, names)
		for i, p := range got {
			if s, ok := p.(string); ok {
				got[i] = applyPatterns(s, patterns, names)
			}
		}
		if !reflect.DeepEqual(got, c.Out) {
			t.Errorf("%v: got %v, want %v", c.In, got, c.Out)
		}
	}
	if ran < 10 {
		t.Fatalf("only %d cases ran", ran)
	}
}

func TestScrubberURLsHeadersBodies(t *testing.T) {
	s := newScrubber(Config{}, nil, nil)
	urls := map[string]string{
		"https://bob:pw1@h.test/x?a=1&token=abc#access_token=z": "https://bob:%3Credacted%3E@h.test/x?a=1&token=%3Credacted%3E#access_token=%3Credacted%3E",
		"/reset?Api-Key=k1&page=2":                              "/reset?Api-Key=%3Credacted%3E&page=2",
		"/plain?page=2":                                         "/plain?page=2",
	}
	for in, want := range urls {
		if got := s.url(in); got != want {
			t.Errorf("url %q: got %q, want %q", in, got, want)
		}
	}
	h := s.headerPairs([][2]string{{"Authorization", "Bearer abcdefgh1"}, {"X-Custom-Token", "1"}, {"Accept", "text/plain"}, {"x-api-key", "k"}})
	if h[0][1] != redacted || h[3][1] != redacted || h[2][1] != "text/plain" {
		t.Errorf("headers: %v", h)
	}
	bodies := []struct{ in, kind, want string }{
		{`{"user":"a","Password":"s1","n":{"token":12}}`, "application/json", `{"user":"a","Password":"<redacted>","n":{"token":"<redacted>"}}`},
		{"a=1&password=2&pin=3", "application/x-www-form-urlencoded", "a=1&password=<redacted>&pin=<redacted>"},
		{"--b\r\nContent-Disposition: form-data; name=\"password\"\r\n\r\nhunter2\r\n--b\r\nContent-Disposition: form-data; name=\"n\"\r\n\r\nali\r\n--b--", "multipart/form-data; boundary=b",
			"--b\r\nContent-Disposition: form-data; name=\"password\"\r\n\r\n<redacted>\r\n--b\r\nContent-Disposition: form-data; name=\"n\"\r\n\r\nali\r\n--b--"},
		{"just text", "text/plain", "just text"},
	}
	for _, b := range bodies {
		if got := s.body(b.in, b.kind); got != b.want {
			t.Errorf("body %q: got %q, want %q", b.in, got, b.want)
		}
	}
	if got := s.text(`failed GET https://x.test/a?password=p1&n=1 for "ali"`); strings.Contains(got, "p1") {
		t.Errorf("url in text: %q", got)
	}
	f := s.fields(map[string]string{"token": "abc", "plan": "pro", "auth": "Bearer abcdefgh1"})
	if f["token"] != redacted || f["plan"] != "pro" || strings.Contains(f["auth"], "abcdefgh1") {
		t.Errorf("fields: %v", f)
	}
}

func TestCustomRulesReplaceDefaults(t *testing.T) {
	s := newScrubber(Config{RedactBodyKeys: []string{"ssn"}, RedactHeaders: []string{"x-mine"}, RedactQueryParams: []string{"ssn"}}, nil, nil)
	if got := s.body(`{"ssn":"1","password":"p"}`, "application/json"); got != `{"ssn":"<redacted>","password":"p"}` {
		t.Errorf("got %q", got)
	}
	if got := s.headerPairs([][2]string{{"X-Mine", "v"}, {"Authorization", "v"}}); got[0][1] != redacted || got[1][1] != "v" {
		t.Errorf("got %v", got)
	}
}
