package main

import "testing"

func TestReportGrouping(t *testing.T) {
	errorOf := func(stack, message string) issueGroup {
		return groupEvent("shop", reportEvent{Kind: "error", Type: "StateError", Message: message, Stack: stack})
	}
	a := errorOf("#0 List.first (dart:core/list.dart:1:2)\n#1 Cart.total (package:shop/cart.dart:42:7)", "a")
	b := errorOf("#0 State.setState (package:flutter/src/x.dart:9:9)\n#1 LogSpy.run (package:logspy_flutter/a.dart:1:1)\n#2 Cart.total (package:shop/cart.dart:50:1)", "b")
	if a.id != b.id || len(a.id) != 16 {
		t.Errorf("lines and framework frames must not split: %v %v", a, b)
	}
	if errorOf("#1 Cart.clear (package:shop/cart.dart:42:7)", "a").id == a.id {
		t.Error("another function is another issue")
	}
	for _, pair := range [][2]string{
		{"order 12 of 'bob' failed", "order 9913 of 'alice' failed"},
		{`no key "a" at 0xdeadbeef99`, `no key "b" at 0xfeedface11`},
		{"id 0f8fad5b-d9cb-469f-a165-70867728950e gone", "id 7c9e6679-7425-40de-944b-e07fc1f90ae7 gone"},
	} {
		if errorOf("", pair[0]).id != errorOf("    at x (https://a.io/main.dart.js:1:2)", pair[1]).id {
			t.Errorf("not the same: %v (%s)", pair, normalizeMessage(pair[0]))
		}
	}
	if errorOf("", "can't open").id == errorOf("", "can't close").id {
		t.Error("apostrophes are not quotes")
	}
	for _, line := range []string{"package:shop/cart.dart 42:7  Cart.total", "    at Cart.total (https://a.io/shop/cart.js:4:2)", "Cart.total@https://a.io/shop/cart.js:4:2"} {
		if f := appFrames(line, 3); len(f) != 1 || f[0].function != "Cart.total" {
			t.Errorf("%q: %+v", line, f)
		}
	}

	request := func(project, url string, status int) issueGroup {
		return groupEvent(project, reportEvent{Kind: "request", Route: "/checkout", Request: &reportRequest{Method: "post", URL: url, Status: status}})
	}
	x := request("shop", "https://API.x.com/orders/123/items/abcdef1234?q=1", 503)
	if x.id != request("shop", "https://api.x.com/orders/9/items/0f8fad5b-d9cb-469f-a165-70867728950e", 503).id {
		t.Error("ids must not split")
	}
	if x.title != "POST /orders/:id/items/:id 503" || x.culprit != "/checkout" {
		t.Errorf("%+v", x)
	}
	if request("shop", "/v1/orders", 0).title != "POST /v1/orders no answer" {
		t.Error("no answer")
	}
	for _, other := range []issueGroup{request("other", "https://api.x.com/orders/1/items/12345678", 503), request("shop", "https://api.x.com/orders/1/items/12345678", 500)} {
		if other.id == x.id {
			t.Error("project and status split issues")
		}
	}
}

func TestTitleSaysTheTypeOnce(t *testing.T) {
	for _, c := range []struct{ kind, message, want string }{
		{"FormatException", "FormatException: Invalid double", "FormatException: Invalid double"},
		{"RangeError", "RangeError (index): Invalid value", "RangeError (index): Invalid value"},
		{"StateError", "Bad state: no", "StateError: Bad state: no"},
		{"StateError", "", "StateError"},
		{"", "went wrong", "went wrong"},
	} {
		got := groupEvent("p", reportEvent{Kind: "error", Type: c.kind, Message: c.message}).title
		if got != c.want {
			t.Errorf("title of %q, %q = %q, want %q", c.kind, c.message, got, c.want)
		}
	}
}
