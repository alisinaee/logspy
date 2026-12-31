package logspy

import "sync"

const (
	historyMaxItems = 5000
	historyMaxBytes = 24 * 1024 * 1024
)

type historyEntry struct {
	id   string
	json []byte
}

// ringBuffer keeps the last broadcast messages, up to a count and a size.
type ringBuffer struct {
	mu       sync.Mutex
	entries  []historyEntry
	bytes    int
	maxItems int
	maxBytes int
}

func newRingBuffer(maxItems, maxBytes int) *ringBuffer {
	return &ringBuffer{maxItems: maxItems, maxBytes: maxBytes}
}

func (r *ringBuffer) add(id string, raw []byte) {
	if r == nil || r.maxItems <= 0 {
		return
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	r.entries = append(r.entries, historyEntry{id: id, json: raw})
	r.bytes += len(raw)
	drop := 0
	// The newest message always stays.
	for len(r.entries)-drop > 1 && (len(r.entries)-drop > r.maxItems || r.bytes > r.maxBytes) {
		r.bytes -= len(r.entries[drop].json)
		r.entries[drop] = historyEntry{}
		drop++
	}
	if drop > 0 {
		r.entries = append([]historyEntry(nil), r.entries[drop:]...)
	}
}

// since is every entry after `latestID`; the whole buffer when it is empty or
// unknown.
func (r *ringBuffer) since(latestID string) []historyEntry {
	if r == nil {
		return nil
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	from := 0
	if latestID != "" {
		for i := len(r.entries) - 1; i >= 0; i-- {
			if r.entries[i].id == latestID {
				from = i + 1
				break
			}
		}
	}
	return append([]historyEntry(nil), r.entries[from:]...)
}

func (r *ringBuffer) count() int {
	if r == nil {
		return 0
	}
	r.mu.Lock()
	defer r.mu.Unlock()
	return len(r.entries)
}

func (r *ringBuffer) clear() {
	if r == nil {
		return
	}
	r.mu.Lock()
	r.entries, r.bytes = nil, 0
	r.mu.Unlock()
}
