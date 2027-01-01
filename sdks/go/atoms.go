package logspy

import (
	"fmt"
	"math"
	"math/big"
	"reflect"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	maxAtoms    = 5000
	maxChildren = 500
)

// atom is one value of a console line.
type atom struct {
	ID     string `json:"id"`
	Type   string `json:"type"`
	Value  any    `json:"value"`
	AtomID string `json:"__atomId,omitempty"`
}

// atomRegistry turns values into atoms and keeps the last expandable ones.
type atomRegistry struct {
	mu     sync.Mutex
	values map[string]reflect.Value
	order  []string
	scrub  func() *scrubber
}

func newAtomRegistry(scrub func() *scrubber) *atomRegistry {
	return &atomRegistry{values: map[string]reflect.Value{}, scrub: scrub}
}

func (r *atomRegistry) text(s string) string { return r.scrub().text(s) }

func (r *atomRegistry) child(key string, value any) atom {
	if value != nil && r.scrub().isSecret(key) {
		return r.toAtom(redacted)
	}
	return r.toAtom(value)
}

func (r *atomRegistry) toAtom(v any) atom {
	id := randomID()
	switch x := v.(type) {
	case nil:
		return atom{ID: id, Type: "null"}
	case bool:
		return atom{ID: id, Type: "boolean", Value: x}
	case string:
		return atom{ID: id, Type: "string", Value: r.text(x)}
	case []byte:
		return atom{ID: id, Type: "string", Value: fmt.Sprintf("(binary, %d B)", len(x))}
	case error:
		return atom{ID: id, Type: "error", Value: r.text(x.Error())}
	case *big.Int:
		if x == nil {
			return atom{ID: id, Type: "null"}
		}
		return atom{ID: id, Type: "bigint", Value: x.String() + "n"}
	case time.Time:
		return atom{ID: id, Type: "string", Value: x.Format(time.RFC3339Nano)}
	case time.Duration:
		return atom{ID: id, Type: "string", Value: x.String()}
	case fmt.Stringer:
		rv := reflect.ValueOf(v)
		if rv.Kind() == reflect.Ptr && rv.IsNil() {
			return atom{ID: id, Type: "null"}
		}
		return atom{ID: id, Type: "string", Value: r.text(x.String())}
	}
	rv := reflect.ValueOf(v)
	switch rv.Kind() {
	case reflect.Bool:
		return atom{ID: id, Type: "boolean", Value: rv.Bool()}
	case reflect.Int, reflect.Int8, reflect.Int16, reflect.Int32, reflect.Int64:
		return atom{ID: id, Type: "number", Value: rv.Int()}
	case reflect.Uint, reflect.Uint8, reflect.Uint16, reflect.Uint32, reflect.Uint64, reflect.Uintptr:
		return atom{ID: id, Type: "number", Value: rv.Uint()}
	case reflect.Float32, reflect.Float64:
		f := rv.Float()
		if math.IsNaN(f) || math.IsInf(f, 0) {
			return atom{ID: id, Type: "number", Value: strconv.FormatFloat(f, 'g', -1, 64)}
		}
		return atom{ID: id, Type: "number", Value: f}
	case reflect.String:
		return atom{ID: id, Type: "string", Value: r.text(rv.String())}
	case reflect.Ptr, reflect.Interface:
		if rv.IsNil() {
			return atom{ID: id, Type: "null"}
		}
		return r.toAtom(rv.Elem().Interface())
	case reflect.Map, reflect.Slice, reflect.Array, reflect.Struct:
		atomID := randomID()
		r.remember(atomID, rv)
		return atom{ID: id, Type: "atom", AtomID: atomID, Value: r.preview(rv)}
	}
	return atom{ID: id, Type: "string", Value: r.text(fmt.Sprint(v))}
}

func (r *atomRegistry) remember(id string, v reflect.Value) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.values[id] = v
	r.order = append(r.order, id)
	if len(r.order) > maxAtoms {
		delete(r.values, r.order[0])
		r.order = r.order[1:]
	}
}

type entry struct {
	key   string
	value any
}

// entries are the children of a map, slice or struct, without their values
// being read twice.
func entries(rv reflect.Value, limit int) (list []entry, total int) {
	switch rv.Kind() {
	case reflect.Slice, reflect.Array:
		total = rv.Len()
		for i := 0; i < total && i < limit; i++ {
			list = append(list, entry{strconv.Itoa(i), rv.Index(i).Interface()})
		}
	case reflect.Map:
		keys := rv.MapKeys()
		total = len(keys)
		names := make([]string, len(keys))
		byName := make(map[string]reflect.Value, len(keys))
		for i, k := range keys {
			names[i] = fmt.Sprint(k.Interface())
			byName[names[i]] = k
		}
		sort.Strings(names)
		for i, n := range names {
			if i >= limit {
				break
			}
			list = append(list, entry{n, rv.MapIndex(byName[n]).Interface()})
		}
	case reflect.Struct:
		t := rv.Type()
		for i := 0; i < t.NumField(); i++ {
			if !t.Field(i).IsExported() {
				continue
			}
			total++
			if len(list) < limit {
				list = append(list, entry{t.Field(i).Name, rv.Field(i).Interface()})
			}
		}
	}
	return list, total
}

func (r *atomRegistry) preview(rv reflect.Value) string {
	if rv.Kind() == reflect.Slice || rv.Kind() == reflect.Array {
		list, total := entries(rv, 5)
		parts := make([]string, len(list))
		for i, e := range list {
			parts[i] = r.scalarPreview(e.value)
		}
		suffix := ""
		if total > 5 {
			suffix = ", …"
		}
		return fmt.Sprintf("(%d) [%s%s]", total, strings.Join(parts, ", "), suffix)
	}
	list, total := entries(rv, 4)
	parts := make([]string, len(list))
	for i, e := range list {
		p := redacted
		if e.value == nil || !r.scrub().isSecret(e.key) {
			p = r.scalarPreview(e.value)
		}
		parts[i] = e.key + ": " + p
	}
	suffix := ""
	if total > 4 {
		suffix = ", …"
	}
	return "{" + strings.Join(parts, ", ") + suffix + "}"
}

func (r *atomRegistry) scalarPreview(v any) string {
	if v == nil {
		return "null"
	}
	rv := reflect.ValueOf(v)
	for rv.Kind() == reflect.Ptr || rv.Kind() == reflect.Interface {
		if rv.IsNil() {
			return "null"
		}
		rv = rv.Elem()
	}
	switch rv.Kind() {
	case reflect.String:
		return strconv.Quote(r.text(rv.String()))
	case reflect.Slice, reflect.Array:
		if _, ok := v.([]byte); !ok {
			return fmt.Sprintf("Array(%d)", rv.Len())
		}
	case reflect.Map, reflect.Struct:
		return "{…}"
	}
	return r.text(fmt.Sprint(rv.Interface()))
}

// resolveDetail is the children of an expandable value, up to 500.
func (r *atomRegistry) resolveDetail(atomID string) map[string]atom {
	r.mu.Lock()
	target, ok := r.values[atomID]
	r.mu.Unlock()
	out := map[string]atom{}
	if !ok {
		return out
	}
	list, _ := entries(target, maxChildren)
	for _, e := range list {
		out[e.key] = r.child(e.key, e.value)
	}
	return out
}
