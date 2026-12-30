package main

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestPruneRecordings(t *testing.T) {
	dir := t.TempDir()
	now := time.Now()

	writeFile := func(name string, size int, age time.Duration) string {
		p := filepath.Join(dir, name)
		if err := os.WriteFile(p, make([]byte, size), 0o600); err != nil {
			t.Fatal(err)
		}
		mt := now.Add(-age)
		if err := os.Chtimes(p, mt, mt); err != nil {
			t.Fatal(err)
		}
		return p
	}

	old := writeFile("old.bin", 1024, 40*24*time.Hour)
	mid := writeFile("mid.bin", 2*1024*1024, 2*24*time.Hour)
	fresh := writeFile("fresh.bin", 1024, time.Hour)

	deleted, freed := pruneRecordings(dir, 30, 1, now)
	if deleted != 2 {
		t.Fatalf("expected 2 deleted, got %d (freed=%d)", deleted, freed)
	}
	if _, err := os.Stat(old); !os.IsNotExist(err) {
		t.Fatal("old file should be pruned by age")
	}
	if _, err := os.Stat(mid); !os.IsNotExist(err) {
		t.Fatal("mid file should be pruned by maxMB")
	}
	if _, err := os.Stat(fresh); err != nil {
		t.Fatal("fresh file should remain")
	}
	if recordingsDir != "log" {
		t.Fatalf("expected recordingsDir to be log, got %q", recordingsDir)
	}
}
