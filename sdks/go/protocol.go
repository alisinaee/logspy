package logspy

import (
	"crypto/rand"
	"math/big"
	"net/url"
	"os"
	"regexp"
	"runtime"
	"strconv"
	"strings"
	"time"
)

// Level is the `logType` of a console message.
type Level string

// The levels of a console message.
const (
	LevelDebug Level = "debug"
	LevelLog   Level = "log"
	LevelInfo  Level = "info"
	LevelWarn  Level = "warn"
	LevelError Level = "error"
)

const idChars = "0123456789abcdefghijklmnopqrstuvwxyz"

// randomID is a short random base-36 string, 11 characters by default.
func randomID() string {
	b := make([]byte, 11)
	max := big.NewInt(int64(len(idChars)))
	for i := range b {
		n, err := rand.Int(rand.Reader, max)
		if err != nil {
			b[i] = idChars[time.Now().UnixNano()%int64(len(idChars))]
			continue
		}
		b[i] = idChars[n.Int64()]
	}
	return string(b)
}

// normalizeServer splits `server` into the address and whether it is secure.
func normalizeServer(server string, ssl *bool) (api string, secure bool) {
	s := strings.TrimSpace(server)
	s = strings.TrimRight(s, "/")
	pick := func(def bool) bool {
		if ssl != nil {
			return *ssl
		}
		return def
	}
	switch {
	case strings.HasPrefix(s, "https://"):
		return strings.TrimPrefix(s, "https://"), pick(true)
	case strings.HasPrefix(s, "http://"):
		return strings.TrimPrefix(s, "http://"), pick(false)
	}
	return s, pick(false)
}

// deviceName is `{os}/{osVersion} logspy-go/{version}`.
func deviceName(osName, osVersion string) string {
	osName = strings.ToLower(strings.TrimSpace(osName))
	osVersion = strings.TrimSpace(osVersion)
	if osVersion == "" {
		osVersion = "0"
	}
	return osName + "/" + osVersion + " " + SDKID + "/" + Version
}

func (c Config) httpBase() string {
	api, secure := normalizeServer(c.Server, c.SSL)
	if secure {
		return "https://" + api
	}
	return "http://" + api
}

func (c Config) wsBase() string {
	api, secure := normalizeServer(c.Server, c.SSL)
	if secure {
		return "wss://" + api
	}
	return "ws://" + api
}

func roomCreateURL(c Config, device string) string {
	title := c.Title
	if title == "" {
		title = device
	}
	q := url.Values{}
	q.Set("name", device)
	q.Set("group", c.project())
	q.Set("title", title)
	return c.httpBase() + "/api/v1/room/create?" + q.Encode()
}

func roomJoinURL(c Config, address, clientID string) string {
	q := url.Values{}
	q.Set("address", address)
	q.Set("name", "client:"+clientID)
	q.Set("userId", "Client")
	q.Set("forceCreate", "true")
	q.Set("useSecret", strconv.FormatBool(c.Secret != ""))
	q.Set("secret", c.Secret)
	return c.wsBase() + "/api/v1/ws/room/join?" + q.Encode()
}

func settingsURL(c Config) string {
	return c.httpBase() + "/api/v1/settings?project=" + url.QueryEscape(c.project())
}

// routeMarker is the console text the panel reads as a page change.
func routeMarker(operation, kind, name, address string, timeMs int64) string {
	return strings.Join([]string{"[ROUTE]", operation, kind, name, address, "", strconv.FormatInt(timeMs, 10)}, "\x1f")
}

// platform is the `os` of the room name, one of android, ios, macos, windows
// or linux, with the OS version when it can be read.
func platform() (string, string) {
	switch runtime.GOOS {
	case "darwin":
		return "macos", macVersion()
	case "ios":
		return "ios", "0"
	case "android":
		return "android", "0"
	case "windows":
		return "windows", windowsVersion()
	}
	return "linux", linuxVersion()
}

var (
	macVersionRe = regexp.MustCompile(`(?s)<key>ProductVersion</key>\s*<string>([^<]+)</string>`)
	linuxIDRe    = regexp.MustCompile(`(?m)^VERSION_ID=["']?([^"'\n]+)["']?$`)
)

func macVersion() string {
	b, err := os.ReadFile("/System/Library/CoreServices/SystemVersion.plist")
	if err != nil {
		return "0"
	}
	if m := macVersionRe.FindSubmatch(b); m != nil {
		return string(m[1])
	}
	return "0"
}

func linuxVersion() string {
	b, err := os.ReadFile("/etc/os-release")
	if err != nil {
		return "0"
	}
	if m := linuxIDRe.FindSubmatch(b); m != nil {
		return string(m[1])
	}
	return "0"
}
