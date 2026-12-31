package logspy

import (
	"context"
	"log/slog"
	"time"
)

// Handler is a slog.Handler that records each record in LOGSPY and passes it
// on to the next handler.
type Handler struct {
	client *Client // nil: the default client
	next   slog.Handler
	groups []string
	attrs  map[string]any
}

// NewHandler returns a handler that records to the default client, then calls
// next. With a nil next it only records.
func NewHandler(next slog.Handler) *Handler {
	return &Handler{next: next}
}

// Handler is like NewHandler, for this client.
func (c *Client) Handler(next slog.Handler) *Handler {
	return &Handler{client: c, next: next}
}

func (h *Handler) target() *Client {
	if h.client != nil {
		return h.client
	}
	return Default()
}

// Enabled follows the next handler: LOGSPY records what the app logs.
func (h *Handler) Enabled(ctx context.Context, level slog.Level) bool {
	if h.next != nil {
		return h.next.Enabled(ctx, level)
	}
	return true
}

// Handle records r, and never fails because of it.
func (h *Handler) Handle(ctx context.Context, r slog.Record) error {
	h.capture(r)
	if h.next != nil {
		return h.next.Handle(ctx, r)
	}
	return nil
}

func (h *Handler) capture(r slog.Record) {
	defer func() { _ = recover() }()
	c := h.target()
	if !c.recording() {
		return
	}
	fields := map[string]any{}
	copyMap(fields, h.attrs)
	var into map[string]any = fields
	for _, g := range h.groups {
		into = subMap(into, g)
	}
	r.Attrs(func(a slog.Attr) bool {
		addAttr(into, a)
		return true
	})
	logs := []atom{c.atoms.toAtom(r.Message)}
	if len(fields) > 0 {
		logs = append(logs, c.atoms.toAtom(fields))
	}
	at := r.Time
	if at.IsZero() {
		at = time.Now()
	}
	c.console(levelOf(r.Level), logs, "", at)
}

// WithAttrs returns a handler with attrs on every record.
func (h *Handler) WithAttrs(attrs []slog.Attr) slog.Handler {
	if len(attrs) == 0 {
		return h
	}
	n := h.clone()
	into := n.attrs
	for _, g := range n.groups {
		into = subMap(into, g)
	}
	for _, a := range attrs {
		addAttr(into, a)
	}
	if h.next != nil {
		n.next = h.next.WithAttrs(attrs)
	}
	return n
}

// WithGroup returns a handler that puts the attributes after it in a group.
func (h *Handler) WithGroup(name string) slog.Handler {
	if name == "" {
		return h
	}
	n := h.clone()
	n.groups = append(n.groups, name)
	if h.next != nil {
		n.next = h.next.WithGroup(name)
	}
	return n
}

func (h *Handler) clone() *Handler {
	n := &Handler{client: h.client, next: h.next, groups: append([]string(nil), h.groups...), attrs: map[string]any{}}
	copyMap(n.attrs, h.attrs)
	return n
}

func copyMap(dst, src map[string]any) {
	for k, v := range src {
		if m, ok := v.(map[string]any); ok {
			c := map[string]any{}
			copyMap(c, m)
			v = c
		}
		dst[k] = v
	}
}

func subMap(parent map[string]any, name string) map[string]any {
	if m, ok := parent[name].(map[string]any); ok {
		return m
	}
	m := map[string]any{}
	parent[name] = m
	return m
}

func addAttr(into map[string]any, a slog.Attr) {
	v := a.Value.Resolve()
	if v.Kind() == slog.KindGroup {
		group := into
		if a.Key != "" {
			group = subMap(into, a.Key)
		}
		for _, inner := range v.Group() {
			addAttr(group, inner)
		}
		return
	}
	if a.Equal(slog.Attr{}) {
		return
	}
	into[a.Key] = valueOf(v)
}

func valueOf(v slog.Value) any {
	switch v.Kind() {
	case slog.KindString:
		return v.String()
	case slog.KindInt64:
		return v.Int64()
	case slog.KindUint64:
		return v.Uint64()
	case slog.KindFloat64:
		return v.Float64()
	case slog.KindBool:
		return v.Bool()
	case slog.KindDuration:
		return v.Duration()
	case slog.KindTime:
		return v.Time()
	}
	return v.Any()
}

func levelOf(l slog.Level) Level {
	switch {
	case l < slog.LevelInfo:
		return LevelDebug
	case l < slog.LevelWarn:
		return LevelInfo
	case l < slog.LevelError:
		return LevelWarn
	}
	return LevelError
}
