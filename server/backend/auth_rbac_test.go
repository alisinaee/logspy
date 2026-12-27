package main

import (
	"path/filepath"
	"testing"
)

func TestRBACTokensAndAudit(t *testing.T) {
	dir := t.TempDir()
	store := newRBACStore(filepath.Join(dir, "tokens.json"), filepath.Join(dir, "audit.json"))

	view, raw, err := store.createToken("CI uploader", "developer", []string{"read", "symbols"}, 30)
	if err != nil {
		t.Fatal(err)
	}
	if raw == "" || view.Prefix == "" {
		t.Fatal("expected generated token and prefix")
	}

	if _, ok := store.verifyToken(raw, "symbols"); !ok {
		t.Fatal("expected token to allow symbols scope")
	}
	if _, ok := store.verifyToken(raw, "admin"); ok {
		t.Fatal("expected token to deny admin scope")
	}
	if _, ok := store.verifyToken("wrong-token", "read"); ok {
		t.Fatal("expected wrong token to fail")
	}

	store.recordAudit("alice", "admin", "token.create", view.ID, view.Name)
	entries, err := store.listAudit()
	if err != nil || len(entries) != 1 || entries[0].Actor != "alice" {
		t.Fatalf("unexpected audit entries: %+v err=%v", entries, err)
	}

	if found, err := store.revokeToken(view.ID); !found || err != nil {
		t.Fatal("expected revoke to succeed")
	}
	if _, ok := store.verifyToken(raw, "read"); ok {
		t.Fatal("revoked token must be rejected")
	}

	users := parseUsersEnv("alice:pw1:admin,bob:pw2:viewer,bad")
	if len(users) != 2 || users[0].Role != "admin" || users[1].Role != "viewer" {
		t.Fatalf("unexpected parsed users: %+v", users)
	}
}
