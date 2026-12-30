package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/HuolalaTech/page-spy-api/serve/common"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

const (
	symbolsRoute   = "/api/v1/symbols"
	symbolsDir     = "data/symbols"
	maxSymbolBytes = 20 * 1024 * 1024
)

var safeSymbolSegRe = regexp.MustCompile(`^[A-Za-z0-9._+-]{1,64}$`)

func isSafeSymbolSegment(s string) bool {
	if s == "" || s == "." || s == ".." || strings.Contains(s, "..") {
		return false
	}
	return safeSymbolSegRe.MatchString(s)
}

type symbolBundleInfo struct {
	Project    string `json:"project"`
	Version    string `json:"version"`
	Platform   string `json:"platform"`
	Format     string `json:"format"`
	Size       int64  `json:"size"`
	UploadedAt int64  `json:"uploadedAt"`
}

type symbolStore struct {
	dir   string
	mu    sync.RWMutex
	cache map[string]*symbolBundle
}

type symbolBundle struct {
	format  string
	symbols map[string]string
	smap    *sourceMapV3
}

type sourceMapV3 struct {
	Version  int      `json:"version"`
	Sources  []string `json:"sources"`
	Names    []string `json:"names"`
	Mappings string   `json:"mappings"`
	decoded  [][]vlqSegment
}

type vlqSegment struct {
	genCol    int
	sourceIdx int
	origLine  int
	origCol   int
	nameIdx   int
	hasSource bool
	hasName   bool
}

func newSymbolStore(dir string) *symbolStore {
	return &symbolStore{dir: dir, cache: map[string]*symbolBundle{}}
}

func (s *symbolStore) key(project, version, platform string) string {
	return project + "/" + version + "/" + platform
}

func (s *symbolStore) filePath(project, version, platform string) string {
	return filepath.Join(s.dir, project, version, platform, "symbols.json")
}

func (s *symbolStore) save(project, version, platform, format string, raw []byte) (symbolBundleInfo, error) {
	if !isSafeSymbolSegment(project) || !isSafeSymbolSegment(version) || !isSafeSymbolSegment(platform) {
		return symbolBundleInfo{}, errors.New("project, version and platform must be 1-64 safe chars (no slashes or ..)")
	}
	if format != "sourcemap" && format != "dart-symbols" {
		return symbolBundleInfo{}, errors.New("format must be sourcemap or dart-symbols")
	}
	bundle, err := parseSymbolBundle(format, raw)
	if err != nil {
		return symbolBundleInfo{}, err
	}
	meta := map[string]any{
		"format":     format,
		"uploadedAt": time.Now().UnixMilli(),
		"data":       json.RawMessage(raw),
	}
	out, err := json.Marshal(meta)
	if err != nil {
		return symbolBundleInfo{}, err
	}
	target := s.filePath(project, version, platform)
	if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
		return symbolBundleInfo{}, err
	}
	tmp := target + ".tmp"
	if err := os.WriteFile(tmp, out, 0o600); err != nil {
		return symbolBundleInfo{}, err
	}
	if err := os.Rename(tmp, target); err != nil {
		return symbolBundleInfo{}, err
	}
	s.mu.Lock()
	s.cache[s.key(project, version, platform)] = bundle
	s.mu.Unlock()
	return symbolBundleInfo{
		Project:    project,
		Version:    version,
		Platform:   platform,
		Format:     format,
		Size:       int64(len(raw)),
		UploadedAt: time.Now().UnixMilli(),
	}, nil
}

func (s *symbolStore) remove(project, version, platform string) error {
	if !isSafeSymbolSegment(project) || !isSafeSymbolSegment(version) || !isSafeSymbolSegment(platform) {
		return errors.New("invalid symbol path segment")
	}
	s.mu.Lock()
	delete(s.cache, s.key(project, version, platform))
	s.mu.Unlock()
	err := os.Remove(s.filePath(project, version, platform))
	if errors.Is(err, os.ErrNotExist) {
		return nil
	}
	return err
}

func readSymbolFormat(path string) string {
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	var env struct {
		Format string `json:"format"`
	}
	if err := json.NewDecoder(f).Decode(&env); err != nil {
		return ""
	}
	return env.Format
}

func (s *symbolStore) list() ([]symbolBundleInfo, error) {
	items := []symbolBundleInfo{}
	_ = filepath.WalkDir(s.dir, func(path string, d os.DirEntry, err error) error {
		if err != nil || d.IsDir() || d.Name() != "symbols.json" {
			return nil
		}
		rel, err := filepath.Rel(s.dir, path)
		if err != nil {
			return nil
		}
		parts := strings.Split(filepath.ToSlash(rel), "/")
		if len(parts) != 4 {
			return nil
		}
		info, err := d.Info()
		if err != nil {
			return nil
		}
		items = append(items, symbolBundleInfo{
			Project:    parts[0],
			Version:    parts[1],
			Platform:   parts[2],
			Format:     readSymbolFormat(path),
			Size:       info.Size(),
			UploadedAt: info.ModTime().UnixMilli(),
		})
		return nil
	})
	return items, nil
}

func (s *symbolStore) load(project, version, platform string) *symbolBundle {
	if !isSafeSymbolSegment(project) || !isSafeSymbolSegment(version) || !isSafeSymbolSegment(platform) {
		return nil
	}
	k := s.key(project, version, platform)
	s.mu.RLock()
	if b, ok := s.cache[k]; ok {
		s.mu.RUnlock()
		return b
	}
	s.mu.RUnlock()

	raw, err := os.ReadFile(s.filePath(project, version, platform))
	if err != nil {
		return nil
	}
	var env struct {
		Format string          `json:"format"`
		Data   json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(raw, &env); err != nil {
		return nil
	}
	b, err := parseSymbolBundle(env.Format, env.Data)
	if err != nil {
		return nil
	}
	s.mu.Lock()
	s.cache[k] = b
	s.mu.Unlock()
	return b
}

func (s *symbolStore) symbolicate(project, version, platform, stack string) string {
	if s == nil || stack == "" {
		return stack
	}
	b := s.load(project, version, platform)
	if b == nil {
		return stack
	}
	return b.apply(stack)
}

func parseSymbolBundle(format string, raw []byte) (*symbolBundle, error) {
	switch format {
	case "dart-symbols":
		var m map[string]string
		if err := json.Unmarshal(raw, &m); err != nil {
			return nil, errors.New("dart-symbols must be a JSON object mapping symbol -> frame")
		}
		return &symbolBundle{format: format, symbols: m}, nil
	case "sourcemap":
		var sm sourceMapV3
		if err := json.Unmarshal(raw, &sm); err != nil {
			return nil, errors.New("invalid source map JSON")
		}
		sm.decoded = decodeVLQMappings(sm.Mappings)
		return &symbolBundle{format: format, smap: &sm}, nil
	default:
		return nil, errors.New("unsupported format")
	}
}

var jsPosRe = regexp.MustCompile(`(\S+):(\d+):(\d+)`)

func (b *symbolBundle) apply(stack string) string {
	lines := strings.Split(stack, "\n")
	for i, line := range lines {
		if b.format == "dart-symbols" {
			for k, v := range b.symbols {
				if strings.Contains(line, k) {
					lines[i] = strings.ReplaceAll(line, k, v)
				}
			}
		} else if b.smap != nil {
			if m := jsPosRe.FindStringSubmatchIndex(line); m != nil {
				ln, err1 := strconv.Atoi(line[m[4]:m[5]])
				col, err2 := strconv.Atoi(line[m[6]:m[7]])
				if err1 == nil && err2 == nil {
					if orig, ok := b.smap.lookup(ln, col); ok {
						lines[i] = line[:m[0]] + orig + line[m[1]:]
					}
				}
			}
		}
	}
	return strings.Join(lines, "\n")
}

func (sm *sourceMapV3) lookup(line1, col1 int) (string, bool) {
	lineIdx := line1 - 1
	if lineIdx < 0 || lineIdx >= len(sm.decoded) {
		return "", false
	}
	targetCol := col1 - 1
	if targetCol < 0 {
		targetCol = 0
	}
	segs := sm.decoded[lineIdx]
	var best *vlqSegment
	for i := range segs {
		if segs[i].genCol <= targetCol {
			best = &segs[i]
		} else {
			break
		}
	}
	if best == nil || !best.hasSource || best.sourceIdx < 0 || best.sourceIdx >= len(sm.Sources) {
		return "", false
	}
	src := sm.Sources[best.sourceIdx]
	pos := fmt.Sprintf("%s:%d:%d", src, best.origLine+1, best.origCol+1)
	if best.hasName && best.nameIdx >= 0 && best.nameIdx < len(sm.Names) {
		return fmt.Sprintf("%s (%s)", sm.Names[best.nameIdx], pos), true
	}
	return pos, true
}

const base64Chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

func decodeVLQValue(s string, idx *int) (int, bool) {
	result := 0
	shift := 0
	for {
		if *idx >= len(s) {
			return 0, false
		}
		digit := strings.IndexByte(base64Chars, s[*idx])
		*idx++
		if digit < 0 {
			return 0, false
		}
		cont := (digit & 32) != 0
		result += (digit & 31) << shift
		shift += 5
		if !cont {
			break
		}
	}
	if (result & 1) == 1 {
		return -(result >> 1), true
	}
	return result >> 1, true
}

func decodeVLQMappings(mappings string) [][]vlqSegment {
	rows := strings.Split(mappings, ";")
	out := make([][]vlqSegment, len(rows))
	var sourceIdx, origLine, origCol, nameIdx int
	for r, row := range rows {
		if row == "" {
			continue
		}
		genCol := 0
		for _, tok := range strings.Split(row, ",") {
			if tok == "" {
				continue
			}
			i := 0
			dc, ok := decodeVLQValue(tok, &i)
			if !ok {
				continue
			}
			genCol += dc
			seg := vlqSegment{genCol: genCol}
			if i < len(tok) {
				if ds, ok := decodeVLQValue(tok, &i); ok {
					sourceIdx += ds
					if dl, ok := decodeVLQValue(tok, &i); ok {
						origLine += dl
						if dcol, ok := decodeVLQValue(tok, &i); ok {
							origCol += dcol
							seg.hasSource = true
							seg.sourceIdx = sourceIdx
							seg.origLine = origLine
							seg.origCol = origCol
						}
					}
				}
			}
			if i < len(tok) {
				if dn, ok := decodeVLQValue(tok, &i); ok {
					nameIdx += dn
					seg.hasName = true
					seg.nameIdx = nameIdx
				}
			}
			out[r] = append(out[r], seg)
		}
	}
	return out
}

func registerSymbols(e *echo.Echo, cfg *config.Config, store *symbolStore) {
	readAuth := selfMiddleware.Auth(cfg)
	requirePassword := requireSettingsPassword(cfg)

	e.GET(symbolsRoute, func(c echo.Context) error {
		items, err := store.list()
		if err != nil {
			return settingsError(c, http.StatusInternalServerError, "SYMBOLS_UNREADABLE", "Could not list symbols")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{"symbols": items}))
	}, readAuth)

	e.POST(symbolsRoute, func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxSymbolBytes+1))
		if err != nil || len(body) > maxSymbolBytes {
			return settingsError(c, http.StatusBadRequest, "INVALID_SYMBOLS", "Invalid or oversized symbol payload")
		}
		var in struct {
			Project  string          `json:"project"`
			Version  string          `json:"version"`
			Platform string          `json:"platform"`
			Format   string          `json:"format"`
			Data     json.RawMessage `json:"data"`
		}
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SYMBOLS", "Payload must be valid JSON")
		}
		info, err := store.save(in.Project, in.Version, in.Platform, in.Format, in.Data)
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SYMBOLS", err.Error())
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(info))
	}, requirePassword, readAuth)

	e.DELETE(symbolsRoute+"/:project/:version/:platform", func(c echo.Context) error {
		if err := store.remove(c.Param("project"), c.Param("version"), c.Param("platform")); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SYMBOLS", err.Error())
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]bool{"deleted": true}))
	}, requirePassword, readAuth)
}
