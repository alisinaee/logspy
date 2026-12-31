package main

import (
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/HuolalaTech/page-spy-api/serve/common"
	"github.com/labstack/echo/v4"
)

const (
	reportsMergeRoute    = "/api/v1/reports/issues/merge"
	reportsReleasesRoute = "/api/v1/reports/releases"

	maxEventTags   = 20
	maxTagKeyLen   = 64
	maxTagValLen   = 200
	maxMergeIssues = 50
)

func cleanTags(raw map[string]string) map[string]string {
	if len(raw) == 0 {
		return nil
	}
	keys := make([]string, 0, len(raw))
	for k := range raw {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	out := map[string]string{}
	for _, k := range keys {
		if len(out) >= maxEventTags {
			break
		}
		ck := cut(strings.TrimSpace(k), maxTagKeyLen)
		cv := cut(strings.TrimSpace(raw[k]), maxTagValLen)
		if ck != "" && cv != "" {
			out[ck] = cv
		}
	}
	if len(out) == 0 {
		return nil
	}
	return out
}

// compareVersions compares dot-separated version strings numerically per segment
// (e.g. "2.4.10" > "2.4.2"). Strips leading "v" and build metadata ("+...").
func compareVersions(a, b string) int {
	clean := func(v string) []string {
		v = strings.TrimSpace(strings.TrimPrefix(strings.TrimPrefix(v, "v"), "V"))
		if idx := strings.IndexByte(v, '+'); idx >= 0 {
			v = v[:idx]
		}
		if idx := strings.IndexByte(v, '-'); idx >= 0 {
			v = v[:idx]
		}
		if v == "" {
			return nil
		}
		return strings.Split(v, ".")
	}
	pa, pb := clean(a), clean(b)
	n := len(pa)
	if len(pb) > n {
		n = len(pb)
	}
	for i := 0; i < n; i++ {
		sa, sb := "0", "0"
		if i < len(pa) {
			sa = pa[i]
		}
		if i < len(pb) {
			sb = pb[i]
		}
		na, errA := strconv.Atoi(sa)
		nb, errB := strconv.Atoi(sb)
		if errA == nil && errB == nil {
			if na < nb {
				return -1
			}
			if na > nb {
				return 1
			}
			continue
		}
		if sa < sb {
			return -1
		}
		if sa > sb {
			return 1
		}
	}
	return 0
}

// tokenizeQuery splits whitespace-separated tokens while keeping double-quoted phrases intact.
func tokenizeQuery(raw string) []string {
	var tokens []string
	var cur strings.Builder
	inQuote := false
	for i := 0; i < len(raw); i++ {
		ch := raw[i]
		if ch == '"' {
			inQuote = !inQuote
			continue
		}
		if !inQuote && (ch == ' ' || ch == '\t' || ch == '\n') {
			if cur.Len() > 0 {
				tokens = append(tokens, cur.String())
				cur.Reset()
			}
			continue
		}
		cur.WriteByte(ch)
	}
	if cur.Len() > 0 {
		tokens = append(tokens, cur.String())
	}
	return tokens
}

func setTagFilter(f *reportFilter, raw string) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return
	}
	k, v, hasColon := strings.Cut(raw, ":")
	f.tagKey = strings.TrimSpace(k)
	if hasColon {
		f.tagVal = strings.TrimSpace(v)
	}
}

// applyInlineQuery extracts Sentry-style tokens (user:, tag:, os:, version:, kind:, is:regressed)
// from f.q so both structured UI bars and raw API calls work identically.
func applyInlineQuery(f *reportFilter) {
	if f.q == "" {
		return
	}
	var free []string
	for _, tok := range tokenizeQuery(f.q) {
		k, v, ok := strings.Cut(tok, ":")
		if !ok || v == "" {
			free = append(free, tok)
			continue
		}
		switch strings.ToLower(k) {
		case "user":
			if f.user == "" {
				f.user = v
			}
		case "tag":
			if f.tagKey == "" {
				setTagFilter(f, v)
			}
		case "os":
			if f.os == "" {
				f.os = v
			}
		case "version", "release":
			if f.version == "" {
				f.version = v
			}
		case "kind":
			if v == "error" || v == "request" {
				if f.kind == "" {
					f.kind = v
				}
			} else {
				free = append(free, tok)
			}
		case "is":
			switch strings.ToLower(v) {
			case "regressed":
				f.regressedOnly = true
			case "open", "resolved", "ignored":
				f.status = strings.ToLower(v)
			default:
				free = append(free, tok)
			}
		default:
			free = append(free, tok)
		}
	}
	f.q = strings.TrimSpace(strings.Join(free, " "))
}

func upsertTagsTx(tx *sql.Tx, issueID string, tags map[string]string, count int) error {
	if len(tags) == 0 {
		return nil
	}
	if count < 1 {
		count = 1
	}
	for k, v := range tags {
		if utf8.RuneCountInString(k) == 0 || utf8.RuneCountInString(v) == 0 {
			continue
		}
		if _, err := tx.Exec(`INSERT INTO event_tags (issue_id, k, v, n)
			VALUES (?, ?, ?, ?)
			ON CONFLICT(issue_id, k, v) DO UPDATE SET n = n + excluded.n`,
			issueID, k, v, count); err != nil {
			return err
		}
	}
	return nil
}

func loadIssueTags(db *sql.DB, issueID string) (map[string][]nameCount, error) {
	rows := []struct {
		k, v string
		n    int
	}{}
	err := each(db, `SELECT k, v, n FROM event_tags WHERE issue_id = ? ORDER BY k, n DESC, v`,
		[]any{issueID}, func(r *sql.Rows) error {
			var item struct {
				k, v string
				n    int
			}
			if err := r.Scan(&item.k, &item.v, &item.n); err != nil {
				return err
			}
			rows = append(rows, item)
			return nil
		})
	if err != nil {
		return nil, err
	}
	if len(rows) == 0 {
		return nil, nil
	}
	out := map[string][]nameCount{}
	keyCount := 0
	for _, r := range rows {
		list, exists := out[r.k]
		if !exists {
			if keyCount >= 12 {
				continue
			}
			keyCount++
		}
		if len(list) >= 10 {
			continue
		}
		out[r.k] = append(list, nameCount{Name: r.v, Count: r.n})
	}
	return out, nil
}

func (s *reportStore) recentEventCount(issueID string, windowMin int) (int, reportIssue, error) {
	_, db, err := s.open()
	if err != nil {
		return 0, reportIssue{}, err
	}
	if windowMin < 1 {
		windowMin = 5
	}
	since := s.now().Add(-time.Duration(windowMin) * time.Minute).UnixMilli()
	var total int
	if err := db.QueryRow(`SELECT COALESCE(SUM(count), 0) FROM events WHERE issue_id = ? AND time >= ?`,
		issueID, since).Scan(&total); err != nil {
		return 0, reportIssue{}, err
	}
	var issue reportIssue
	if err := scanIssue(db.QueryRow("SELECT "+issueColumns+" FROM issues i WHERE i.id = ?", issueID), &issue); err != nil {
		return total, reportIssue{}, err
	}
	return total, issue, nil
}

// errMergeAcrossProjects stops a merge that would move events between projects.
var errMergeAcrossProjects = errors.New("issues belong to different projects")

func (s *reportStore) mergeIssues(primaryID string, mergeIDs []string) (int, error) {
	writer, _, err := s.open()
	if err != nil {
		return 0, err
	}
	unique := make([]string, 0, len(mergeIDs))
	seen := map[string]bool{primaryID: true}
	for _, id := range mergeIDs {
		id = strings.TrimSpace(id)
		if id != "" && !seen[id] {
			seen[id] = true
			unique = append(unique, id)
		}
	}
	if len(unique) == 0 {
		return 0, nil
	}
	merged := 0
	err = write(writer, func(tx *sql.Tx) error {
		var pFirst, pLast int64
		var pFirstVer, pLastVer, pProject string
		if err := tx.QueryRow(`SELECT first_seen, last_seen, first_version, last_version, project FROM issues WHERE id = ?`,
			primaryID).Scan(&pFirst, &pLast, &pFirstVer, &pLastVer, &pProject); err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return errIssueNotFound
			}
			return err
		}
		for _, id := range unique {
			var mFirst, mLast int64
			var mFirstVer, mLastVer, mProject string
			err := tx.QueryRow(`SELECT first_seen, last_seen, first_version, last_version, project FROM issues WHERE id = ?`,
				id).Scan(&mFirst, &mLast, &mFirstVer, &mLastVer, &mProject)
			if errors.Is(err, sql.ErrNoRows) {
				continue
			}
			if err != nil {
				return err
			}
			if mProject != pProject {
				return errMergeAcrossProjects
			}
			if mFirst < pFirst {
				pFirst = mFirst
				if mFirstVer != "" {
					pFirstVer = mFirstVer
				}
			}
			if mLast > pLast {
				pLast = mLast
				if mLastVer != "" {
					pLastVer = mLastVer
				}
			}
			for _, tbl := range []string{"events", "issue_notes", "issue_screenshots"} {
				if _, err := tx.Exec("UPDATE "+tbl+" SET issue_id = ? WHERE issue_id = ?", primaryID, id); err != nil {
					return err
				}
			}
			if _, err := tx.Exec(`INSERT INTO stats (issue_id, hour, version, os, device, device_id, n)
				SELECT ?, hour, version, os, device, device_id, n FROM stats WHERE issue_id = ?
				ON CONFLICT(issue_id, hour, version, os, device, device_id) DO UPDATE SET n = n + excluded.n`,
				primaryID, id); err != nil {
				return err
			}
			if _, err := tx.Exec(`INSERT INTO devices (issue_id, device_id, hour)
				SELECT ?, device_id, hour FROM devices WHERE issue_id = ?
				ON CONFLICT(issue_id, device_id) DO UPDATE SET hour = MAX(hour, excluded.hour)`,
				primaryID, id); err != nil {
				return err
			}
			if _, err := tx.Exec(`INSERT INTO event_tags (issue_id, k, v, n)
				SELECT ?, k, v, n FROM event_tags WHERE issue_id = ?
				ON CONFLICT(issue_id, k, v) DO UPDATE SET n = n + excluded.n`,
				primaryID, id); err != nil {
				return err
			}
			for _, tbl := range []string{"stats", "devices", "event_tags", "issue_meta"} {
				if _, err := tx.Exec("DELETE FROM "+tbl+" WHERE issue_id = ?", id); err != nil {
					return err
				}
			}
			if _, err := tx.Exec("DELETE FROM issues WHERE id = ?", id); err != nil {
				return err
			}
			merged++
		}
		if merged > 0 {
			if _, err := tx.Exec(`UPDATE issues SET first_seen = ?, last_seen = ?, first_version = ?, last_version = ? WHERE id = ?`,
				pFirst, pLast, pFirstVer, pLastVer, primaryID); err != nil {
				return err
			}
		}
		return nil
	})
	return merged, err
}

type releaseSummary struct {
	Version         string  `json:"version"`
	Events          int     `json:"events"`
	Devices         int     `json:"devices"`
	Issues          int     `json:"issues"`
	OpenIssues      int     `json:"openIssues"`
	NewIssues       int     `json:"newIssues"`
	RegressedIssues int     `json:"regressedIssues"`
	FirstSeen       int64   `json:"firstSeen"`
	LastSeen        int64   `json:"lastSeen"`
	Spark           [14]int `json:"spark"`
}

func (s *reportStore) releases(f reportFilter) ([]releaseSummary, error) {
	_, db, err := s.open()
	if err != nil {
		return nil, err
	}
	where, args := f.scope(f.from, f.to)
	where += " AND s.version != ''"
	query := `SELECT s.version,
		COALESCE(SUM(s.n), 0),
		COUNT(DISTINCT NULLIF(s.device_id, '')),
		COUNT(DISTINCT i.id),
		COUNT(DISTINCT CASE WHEN i.status = 'open' THEN i.id END),
		COUNT(DISTINCT CASE WHEN i.first_version = s.version THEN i.id END),
		COUNT(DISTINCT CASE WHEN i.regressed = 1 THEN i.id END),
		MIN(s.hour) * ?,
		MAX(s.hour) * ?` +
		where + ` GROUP BY s.version ORDER BY MAX(s.hour) DESC, SUM(s.n) DESC LIMIT 100`
	qArgs := append([]any{hourMs, hourMs}, args...)
	out := []releaseSummary{}
	idxByVer := map[string]int{}
	err = each(db, query, qArgs, func(rows *sql.Rows) error {
		var rel releaseSummary
		if err := rows.Scan(
			&rel.Version,
			&rel.Events,
			&rel.Devices,
			&rel.Issues,
			&rel.OpenIssues,
			&rel.NewIssues,
			&rel.RegressedIssues,
			&rel.FirstSeen,
			&rel.LastSeen,
		); err != nil {
			return err
		}
		idxByVer[rel.Version] = len(out)
		out = append(out, rel)
		return nil
	})
	if err != nil || len(out) == 0 {
		return out, err
	}
	step := f.span / 14
	if step <= 0 {
		step = hourMs
	}
	err = each(db, "SELECT s.version, s.hour, SUM(s.n)"+where+" GROUP BY s.version, s.hour", args,
		func(rows *sql.Rows) error {
			var ver string
			var hour int64
			var n int
			if err := rows.Scan(&ver, &hour, &n); err != nil {
				return err
			}
			idx, ok := idxByVer[ver]
			if !ok {
				return nil
			}
			if slot := (hour*hourMs - f.from) / step; slot >= 0 && slot < 14 {
				out[idx].Spark[slot] += n
			}
			return nil
		})
	return out, err
}

func registerReportFeatureRoutes(e *echo.Echo, reports *reportStore, auth echo.MiddlewareFunc) {
	e.POST(reportsMergeRoute, func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, 64*1024))
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Could not read request")
		}
		var in struct {
			PrimaryID string   `json:"primaryId"`
			MergeIDs  []string `json:"mergeIds"`
		}
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Invalid JSON")
		}
		in.PrimaryID = strings.TrimSpace(in.PrimaryID)
		if in.PrimaryID == "" || len(in.MergeIDs) == 0 || len(in.MergeIDs) > maxMergeIssues {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "primaryId and 1-50 mergeIds are required")
		}
		merged, err := reports.mergeIssues(in.PrimaryID, in.MergeIDs)
		if errors.Is(err, errIssueNotFound) {
			return settingsError(c, http.StatusNotFound, "ISSUE_NOT_FOUND", "Primary issue not found")
		}
		if errors.Is(err, errMergeAcrossProjects) {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Issues belong to different projects")
		}
		if err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not merge issues")
		}
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"primaryId": in.PrimaryID,
			"merged":    merged,
		}))
	}, auth)

	e.GET(reportsReleasesRoute, func(c echo.Context) error {
		f, err := reportFilterFrom(c.QueryParams(), reports.now())
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", err.Error())
		}
		releases, err := reports.releases(f)
		if err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not load releases")
		}
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"range":    f.rangeName,
			"project":  f.project,
			"releases": releases,
		}))
	}, auth)
}
