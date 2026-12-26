package main

import (
	"net/http/httptest"
	"testing"
)

func TestIngestAuth(t *testing.T) {
	open := parseIngestAuth("", "")
	if !open.allowed("shop", "") {
		t.Fatal("expected open mode to allow empty key")
	}

	global := parseIngestAuth("g-secret", "")
	if global.allowed("shop", "") || global.allowed("shop", "wrong") {
		t.Fatal("expected global key to reject missing or wrong key")
	}
	if !global.allowed("shop", "g-secret") {
		t.Fatal("expected global key to accept match")
	}

	scoped := parseIngestAuth("g-secret", "shop=s-key, ops = o-key ")
	if scoped.allowed("shop", "g-secret") {
		t.Fatal("expected per-project key to override global key")
	}
	if !scoped.allowed("shop", "s-key") || !scoped.allowed("ops", "o-key") {
		t.Fatal("expected per-project keys to match")
	}
	if !scoped.allowed("other", "g-secret") {
		t.Fatal("expected unknown project to fall back to global key")
	}
}

func TestClientAddressTrustProxy(t *testing.T) {
	req := httptest.NewRequest("POST", "/api/v1/reports/events", nil)
	req.RemoteAddr = "10.0.0.2:12345"
	req.Header.Set("X-Forwarded-For", "1.2.3.4, 203.0.113.9, 10.0.0.1")

	if got := clientAddress(req, parseTrustedProxies("")); got != "10.0.0.2" {
		t.Fatalf("untrusted should use direct addr, got %s", got)
	}
	if got := clientAddress(req, parseTrustedProxies("true")); got != "10.0.0.1" {
		t.Fatalf("trustAll should use rightmost valid hop, got %s", got)
	}
	if got := clientAddress(req, parseTrustedProxies("10.0.0.0/8")); got != "203.0.113.9" {
		t.Fatalf("trusted CIDR should stop at first untrusted hop, got %s", got)
	}

	untrustedDirect := httptest.NewRequest("POST", "/api/v1/reports/events", nil)
	untrustedDirect.RemoteAddr = "198.51.100.7:9999"
	untrustedDirect.Header.Set("X-Forwarded-For", "1.2.3.4")
	if got := clientAddress(untrustedDirect, parseTrustedProxies("10.0.0.0/8")); got != "198.51.100.7" {
		t.Fatalf("spoofed XFF from untrusted peer must be ignored, got %s", got)
	}
}
