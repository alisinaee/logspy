package main

// Which events are the same issue. Pure functions; the demo relay copies them.

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/url"
	"regexp"
	"strings"
)

const reportGroupFrames = 3

var (
	// "#0      Class.method (package:app/file.dart:1:2)"
	vmFrameRe = regexp.MustCompile(`^#\d+\s+(.+?) \((.+?)\)$`)
	// "at fn (file:1:2)"
	jsFrameRe = regexp.MustCompile(`^at (?:(.+?) \((.+)\)|(\S+))$`)
	// "fn@file:1:2"
	geckoFrameRe = regexp.MustCompile(`^([^@\s]*)@(\S+)$`)
	// "package:app/file.dart 1:2  Class.method"
	webFrameRe = regexp.MustCompile(`^(\S+\.(?:dart|js))[ :](\d+(?::\d+)?)\s+(.+)$`)
	positionRe = regexp.MustCompile(`(?::\d+){1,2}$`)

	uuidRe   = regexp.MustCompile(`(?i)[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}`)
	quotedRe = regexp.MustCompile(`"[^"\n]*"`)
	// A quote after a letter is an apostrophe.
	singleQuotedRe = regexp.MustCompile(`(^|[^A-Za-z0-9])'[^'\n]*'`)
	longHexRe      = regexp.MustCompile(`\b(?:0x)?[0-9a-fA-F]{8,}\b`)
	numberRe       = regexp.MustCompile(`\d+(?:\.\d+)?`)

	digitsRe  = regexp.MustCompile(`^\d+$`)
	hexPartRe = regexp.MustCompile(`^[0-9a-fA-F]{8,}$`)
)

type stackFrame struct{ function, file string }

func parseFrame(line string) (stackFrame, bool) {
	line = strings.TrimSpace(line)
	var f stackFrame
	if m := vmFrameRe.FindStringSubmatch(line); m != nil {
		f = stackFrame{m[1], m[2]}
	} else if m := jsFrameRe.FindStringSubmatch(line); m != nil {
		f = stackFrame{m[1], m[2] + m[3]}
	} else if m := geckoFrameRe.FindStringSubmatch(line); m != nil {
		f = stackFrame{m[1], m[2]}
	} else if m := webFrameRe.FindStringSubmatch(line); m != nil {
		f = stackFrame{m[3], m[1]}
	} else {
		return f, false
	}
	f.file = positionRe.ReplaceAllString(f.file, "")
	// The host differs between deployments of the same app.
	if u, err := url.Parse(f.file); err == nil && u.Host != "" {
		f.file = u.Path
	}
	return f, true
}

func isAppFrame(f stackFrame) bool {
	file := strings.TrimPrefix(f.file, "/")
	for _, prefix := range []string{"dart:", "dart-sdk/", "package:flutter/", "packages/flutter/", "package:logspy", "packages/logspy"} {
		if strings.HasPrefix(file, prefix) {
			return false
		}
	}
	return !strings.HasSuffix(file, "main.dart.js")
}

func appFrames(stack string, max int) []stackFrame {
	var out []stackFrame
	for _, line := range strings.Split(stack, "\n") {
		if f, ok := parseFrame(line); ok && isAppFrame(f) {
			out = append(out, f)
			if len(out) == max {
				break
			}
		}
	}
	return out
}

func normalizeMessage(s string) string {
	s = uuidRe.ReplaceAllString(s, "<uuid>")
	s = quotedRe.ReplaceAllString(s, "<str>")
	s = singleQuotedRe.ReplaceAllString(s, "${1}<str>")
	s = longHexRe.ReplaceAllString(s, "<hex>")
	return numberRe.ReplaceAllString(s, "<n>")
}

func isIDPart(p string) bool {
	if digitsRe.MatchString(p) || uuidRe.MatchString(p) || hexPartRe.MatchString(p) {
		return true
	}
	// Long tokens that mix letters and digits: "ord_8Fk2mQ91xZ".
	return len(p) >= 12 && strings.ContainsAny(p, "0123456789") &&
		strings.ContainsAny(strings.ToLower(p), "abcdefghijklmnopqrstuvwxyz")
}

// requestTarget splits a URL into host and a path with ids replaced.
func requestTarget(raw string) (host, path string) {
	raw, _, _ = strings.Cut(raw, "#")
	raw, _, _ = strings.Cut(raw, "?")
	path = raw
	if u, err := url.Parse(raw); err == nil {
		host, path = strings.ToLower(u.Host), u.Path
	}
	parts := strings.Split(path, "/")
	for i, p := range parts {
		if isIDPart(p) {
			parts[i] = ":id"
		}
	}
	path = strings.Join(parts, "/")
	if path == "" {
		path = "/"
	}
	return host, path
}

type issueGroup struct{ id, title, culprit string }

func groupEvent(project string, e reportEvent) issueGroup {
	var fingerprint string
	var g issueGroup
	if e.Kind == "request" && e.Request != nil {
		method := strings.ToUpper(e.Request.Method)
		host, path := requestTarget(e.Request.URL)
		status := fmt.Sprint(e.Request.Status)
		if e.Request.Status == 0 {
			status = "no answer"
		}
		fingerprint = fmt.Sprintf("%s %s%s %d", method, host, path, e.Request.Status)
		g.title = fmt.Sprintf("%s %s %s", method, path, status)
		g.culprit = e.Route
	} else {
		first, _, _ := strings.Cut(strings.TrimSpace(e.Message), "\n")
		switch {
		case first == "":
			g.title = e.Type
		// Many texts start with the name already: "FormatException: ...".
		case e.Type == "", strings.HasPrefix(first, e.Type):
			g.title = first
		default:
			g.title = e.Type + ": " + first
		}
		frames := appFrames(e.Stack, reportGroupFrames)
		if len(frames) == 0 {
			fingerprint = e.Type + "\n" + normalizeMessage(e.Message)
			g.culprit = e.Route
		} else {
			fingerprint = e.Type
			for _, f := range frames {
				fingerprint += "\n" + f.function + " " + f.file
			}
			g.culprit = strings.TrimSpace(frames[0].function + " (" + frames[0].file + ")")
		}
	}
	sum := sha256.Sum256([]byte(project + "\n" + e.Kind + "\n" + fingerprint))
	g.id = hex.EncodeToString(sum[:])[:16]
	return g
}
