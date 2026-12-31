package logspy

import (
	"fmt"
	"io"
	"net/http"
	"strings"
	"sync"
	"time"
	"unicode/utf8"
)

const bodyPreviewBytes = 200 * 1024

type bodyCut struct {
	Kept  int    `json:"kept"`
	Total *int64 `json:"total"`
}

type requestItem struct {
	ID                string      `json:"id"`
	Method            string      `json:"method"`
	URL               string      `json:"url"`
	RequestType       string      `json:"requestType"`
	RequestHeader     [][2]string `json:"requestHeader"`
	RequestPayload    any         `json:"requestPayload"`
	PostData          *string     `json:"postData"`
	WithCredentials   bool        `json:"withCredentials"`
	Status            int         `json:"status"`
	StatusText        string      `json:"statusText"`
	ReadyState        int         `json:"readyState"`
	Response          any         `json:"response"`
	ResponseReason    *string     `json:"responseReason"`
	ResponseType      string      `json:"responseType"`
	ResponseHeader    [][2]string `json:"responseHeader"`
	StartTime         int64       `json:"startTime"`
	EndTime           int64       `json:"endTime"`
	CostTime          int64       `json:"costTime"`
	RequestTruncated  *bodyCut    `json:"requestTruncated,omitempty"`
	ResponseTruncated *bodyCut    `json:"responseTruncated,omitempty"`
}

// Transport is an http.RoundTripper that records each call in LOGSPY. It sends
// the request as it is: it only reads a copy of the body, and the response
// body the app reads is the same bytes.
type Transport struct {
	client *Client // nil: the default client
	base   http.RoundTripper
}

// NewTransport wraps base, or http.DefaultTransport when base is nil. It
// records to the default client, which may start later.
func NewTransport(base http.RoundTripper) *Transport { return &Transport{base: base} }

// Transport is like NewTransport, for this client.
func (c *Client) Transport(base http.RoundTripper) *Transport {
	return &Transport{client: c, base: base}
}

// RoundTrip implements http.RoundTripper.
func (t *Transport) RoundTrip(req *http.Request) (*http.Response, error) {
	base := t.base
	if base == nil {
		base = http.DefaultTransport
	}
	var rec *recorder
	func() {
		defer func() { _ = recover() }()
		c := t.client
		if c == nil {
			c = Default()
		}
		if c.recording() {
			rec = newRecorder(c, req)
		}
	}()
	res, err := base.RoundTrip(req)
	if rec == nil {
		return res, err
	}
	func() {
		defer func() { _ = recover() }()
		if err != nil {
			rec.fail(err)
		} else if res != nil {
			res.Body = rec.watch(res)
		}
	}()
	return res, err
}

// recorder follows one call and sends its rows.
type recorder struct {
	c       *Client
	item    requestItem
	reqType string
	start   time.Time
	max     int
	mu      sync.Mutex
	done    bool
}

func newRecorder(c *Client, req *http.Request) *recorder {
	r := &recorder{c: c, start: time.Now(), max: c.cfg.maxBody()}
	s := c.scrubber()
	headers := make([][2]string, 0, len(req.Header)+1)
	for name, values := range req.Header {
		for _, v := range values {
			headers = append(headers, [2]string{name, v})
		}
	}
	if h := req.Host; h != "" {
		headers = append(headers, [2]string{"Host", h})
	}
	sortHeaders(headers)
	r.reqType = req.Header.Get("Content-Type")
	payload, cut := r.requestBody(req)
	r.item = requestItem{
		ID: randomID(), Method: req.Method, URL: s.url(req.URL.String()), RequestType: "fetch",
		RequestHeader: s.headerPairs(headers), WithCredentials: req.Header.Get("Cookie") != "" || req.Header.Get("Authorization") != "",
		ReadyState: 1, StartTime: r.start.UnixMilli(), RequestTruncated: cut,
	}
	if payload != "" {
		p := s.body(payload, r.reqType)
		r.item.RequestPayload, r.item.PostData = p, &p
	}
	r.send()
	return r
}

func sortHeaders(h [][2]string) {
	for i := 1; i < len(h); i++ {
		for j := i; j > 0 && strings.ToLower(h[j][0]) < strings.ToLower(h[j-1][0]); j-- {
			h[j], h[j-1] = h[j-1], h[j]
		}
	}
}

// isText tells whether a body of this type is read as text. A body with no
// type is text when it is valid UTF-8.
func isText(contentType string, sample []byte) bool {
	t := strings.ToLower(contentType)
	switch {
	case t == "":
		return utf8.Valid(sample) && !strings.ContainsRune(string(sample), 0)
	case strings.HasPrefix(t, "text/"), strings.Contains(t, "json"), strings.Contains(t, "xml"),
		strings.Contains(t, "javascript"), strings.Contains(t, "urlencoded"), strings.Contains(t, "yaml"),
		strings.Contains(t, "graphql"), strings.Contains(t, "csv"), strings.HasPrefix(t, "multipart/"):
		return true
	}
	return false
}

// requestBody reads a copy of the request body, never the body itself.
func (r *recorder) requestBody(req *http.Request) (string, *bodyCut) {
	if req.Body == nil || req.Body == http.NoBody {
		return "", nil
	}
	if req.GetBody == nil {
		return "(stream)", nil
	}
	rc, err := req.GetBody()
	if err != nil {
		return "(stream)", nil
	}
	defer rc.Close()
	data, _ := io.ReadAll(io.LimitReader(rc, int64(r.max)+1))
	var total *int64
	if req.ContentLength >= 0 {
		n := req.ContentLength
		total = &n
	}
	if len(data) > r.max {
		if !isText(r.reqType, data[:min(len(data), 512)]) {
			return fmt.Sprintf("(binary, %s)", sizeText(total, len(data))), nil
		}
		keep := textPrefix(data, min(r.max, bodyPreviewBytes))
		return string(keep), &bodyCut{Kept: len(keep), Total: total}
	}
	if !isText(r.reqType, data[:min(len(data), 512)]) {
		return fmt.Sprintf("(binary, %d B)", len(data)), nil
	}
	return string(data), nil
}

// textPrefix is the start of data, cut before a character that is cut in the
// middle.
func textPrefix(data []byte, n int) []byte {
	if n >= len(data) {
		return data
	}
	for n > 0 && !utf8.RuneStart(data[n]) {
		n--
	}
	return data[:n]
}

func sizeText(total *int64, seen int) string {
	n := int64(seen)
	if total != nil {
		n = *total
	}
	switch {
	case n >= 1<<20:
		return fmt.Sprintf("%.1f MB", float64(n)/(1<<20))
	case n >= 1<<10:
		return fmt.Sprintf("%.1f KB", float64(n)/(1<<10))
	}
	return fmt.Sprintf("%d B", n)
}

// send sends the row as it is now.
func (r *recorder) send() {
	r.item.EndTime = time.Now().UnixMilli()
	r.item.CostTime = time.Since(r.start).Milliseconds()
	id := r.item.ID
	r.c.broadcast(id, wireMessage{Role: "client", Type: "network", Data: r.item})
}

func (r *recorder) fail(err error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.done {
		return
	}
	r.done = true
	reason := r.c.scrubber().text(err.Error())
	r.item.Status, r.item.ReadyState, r.item.ResponseReason = 0, 4, &reason
	r.send()
}

// watch sends the headers row and returns a body that records what the app
// reads, without changing it.
func (r *recorder) watch(res *http.Response) io.ReadCloser {
	s := r.c.scrubber()
	headers := make([][2]string, 0, len(res.Header))
	for name, values := range res.Header {
		for _, v := range values {
			headers = append(headers, [2]string{name, v})
		}
	}
	sortHeaders(headers)
	r.mu.Lock()
	r.item.Status = res.StatusCode
	r.item.StatusText = strings.TrimSpace(strings.TrimPrefix(res.Status, fmt.Sprint(res.StatusCode)))
	r.item.ResponseHeader = s.headerPairs(headers)
	r.item.ResponseType = res.Header.Get("Content-Type")
	r.item.ReadyState = 2
	r.send()
	r.mu.Unlock()
	// A switch to another protocol (a WebSocket) hands over a body that is
	// written to too: leave it alone.
	if res.StatusCode == http.StatusSwitchingProtocols || res.Body == nil {
		r.finish(nil, 0, -1, endRead, "")
		return res.Body
	}
	return &watchedBody{src: res.Body, rec: r, length: res.ContentLength}
}

type endKind int

const (
	endRead    endKind = iota // The body was read to its end.
	endStopped                // The app closed the body before the end.
	endFailed                 // A read failed.
)

// finish sends the last row. `seen` is the bytes read, `kept` the start of them.
func (r *recorder) finish(kept []byte, seen, length int64, kind endKind, problem string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.done {
		return
	}
	r.done = true
	s := r.c.scrubber()
	r.item.ReadyState = 4
	var total *int64
	switch {
	case kind == endRead:
		total = &seen
	case length >= 0:
		total = &length
	}
	over := seen > int64(r.max)
	reason := ""
	switch {
	case len(kept) > 0 && !isText(r.item.ResponseType, kept[:min(len(kept), 512)]):
		if over {
			reason, r.item.Response = "Exceed maximum limit", ""
		} else {
			r.item.Response = fmt.Sprintf("(binary, %d B)", seen)
		}
	case over:
		keep := textPrefix(kept, min(r.max, bodyPreviewBytes))
		r.item.Response = s.body(string(keep), r.item.ResponseType)
		r.item.ResponseTruncated = &bodyCut{Kept: len(keep), Total: total}
		reason = fmt.Sprintf("First %d KB of %s", len(keep)/1024, sizeText(total, int(seen)))
	default:
		r.item.Response = s.body(string(kept), r.item.ResponseType)
	}
	switch kind {
	case endStopped:
		reason = "The app stopped reading the response"
	case endFailed:
		// A failed call has status 0, and the reason ends with what was answered.
		reason = fmt.Sprintf("%s (after %d %s)", s.text(problem), r.item.Status, r.item.StatusText)
		r.item.Status = 0
	}
	if reason != "" {
		r.item.ResponseReason = &reason
	}
	r.send()
}

// watchedBody passes every read through and keeps a copy of the start.
type watchedBody struct {
	src    io.ReadCloser
	rec    *recorder
	length int64
	mu     sync.Mutex
	kept   []byte
	seen   int64
	ended  bool
}

func (b *watchedBody) Read(p []byte) (n int, err error) {
	n, err = b.src.Read(p)
	func() {
		defer func() { _ = recover() }()
		b.mu.Lock()
		defer b.mu.Unlock()
		if n > 0 {
			b.seen += int64(n)
			if room := b.rec.max - len(b.kept); room > 0 {
				b.kept = append(b.kept, p[:min(n, room)]...)
			}
		}
		if err == nil || b.ended {
			return
		}
		b.ended = true
		if err == io.EOF {
			b.rec.finish(b.kept, b.seen, b.length, endRead, "")
		} else {
			b.rec.finish(b.kept, b.seen, b.length, endFailed, err.Error())
		}
	}()
	return n, err
}

func (b *watchedBody) Close() error {
	err := b.src.Close()
	func() {
		defer func() { _ = recover() }()
		b.mu.Lock()
		defer b.mu.Unlock()
		if !b.ended {
			b.ended = true
			b.rec.finish(b.kept, b.seen, b.length, endStopped, "")
		}
	}()
	return err
}
