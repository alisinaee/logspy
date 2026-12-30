package main

import (
	"testing"
)

func TestSymbolicateDartAndSourceMap(t *testing.T) {
	store := newSymbolStore(t.TempDir())

	// Dart symbol lookup map
	_, err := store.save("shop", "1.6.0", "android", "dart-symbols", []byte(`{"minified:AB":"CheckoutPage.submit (package:shop/checkout.dart:42)"}`))
	if err != nil {
		t.Fatal(err)
	}
	got := store.symbolicate("shop", "1.6.0", "android", "#0 minified:AB (main.dart:1:1)")
	if got != "#0 CheckoutPage.submit (package:shop/checkout.dart:42) (main.dart:1:1)" {
		t.Fatalf("unexpected dart symbolication: %s", got)
	}

	// SourceMap v3 ("AAAA" => genCol=0, src=0, line=0, col=0)
	sm := `{"version":3,"sources":["src/app.ts"],"names":["boom"],"mappings":"AAAAA"}`
	_, err = store.save("shop", "1.6.0", "web", "sourcemap", []byte(sm))
	if err != nil {
		t.Fatal(err)
	}
	gotWeb := store.symbolicate("shop", "1.6.0", "web", "at main.dart.js:1:1")
	if gotWeb != "at boom (src/app.ts:1:1)" {
		t.Fatalf("unexpected sourcemap symbolication: %s", gotWeb)
	}

	// Path traversal rejected
	if _, err := store.save("../evil", "1.0.0", "web", "dart-symbols", []byte(`{}`)); err == nil {
		t.Fatal("expected path traversal rejection")
	}

	items, err := store.list()
	if err != nil {
		t.Fatal(err)
	}
	if len(items) != 2 {
		t.Fatalf("expected 2 symbol bundles, got %d", len(items))
	}
	formats := map[string]string{}
	for _, it := range items {
		formats[it.Platform] = it.Format
	}
	if formats["android"] != "dart-symbols" || formats["web"] != "sourcemap" {
		t.Fatalf("expected populated formats, got %+v", formats)
	}
}
