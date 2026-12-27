package main

// SQLite behind the reports. Events are pruned; counts come from hourly stats
// that stay until they are older than the retention, so they remain exact.
// Posting needs no login, so every table has a cap as well.

import (
	"database/sql"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	_ "github.com/glebarez/go-sqlite" // registers "sqlite", pure Go
)

const (
	maxEventsPerIssue = 100
	maxEventsInAll    = 20000
	maxIssues         = 5000
	maxIssueDevices   = 10000
	maxStatRows       = 500000
	maxSeenIDs        = 200000 // far more than devices ever send again
	hourMs            = int64(time.Hour / time.Millisecond)
)

var errIssueNotFound = errors.New("issue not found")

const reportSchema = `
CREATE TABLE IF NOT EXISTS issues (
	id TEXT PRIMARY KEY, project TEXT NOT NULL, kind TEXT NOT NULL,
	title TEXT NOT NULL, culprit TEXT NOT NULL, message TEXT NOT NULL,
	status TEXT NOT NULL DEFAULT 'open', regressed INTEGER NOT NULL DEFAULT 0,
	first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL,
	first_version TEXT NOT NULL, last_version TEXT NOT NULL,
	resolved_version TEXT NOT NULL DEFAULT ''
);
CREATE INDEX IF NOT EXISTS issues_project ON issues(project, status);
CREATE INDEX IF NOT EXISTS issues_first ON issues(first_seen);
CREATE INDEX IF NOT EXISTS issues_last ON issues(last_seen);
CREATE TABLE IF NOT EXISTS events (
	id TEXT PRIMARY KEY, issue_id TEXT NOT NULL, time INTEGER NOT NULL, count INTEGER NOT NULL,
	version TEXT NOT NULL, os TEXT NOT NULL, device TEXT NOT NULL, device_id TEXT NOT NULL,
	user TEXT NOT NULL, payload TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS events_issue ON events(issue_id, time);
CREATE INDEX IF NOT EXISTS events_time ON events(time);
CREATE TABLE IF NOT EXISTS stats (
	issue_id TEXT NOT NULL, hour INTEGER NOT NULL, version TEXT NOT NULL, os TEXT NOT NULL,
	device TEXT NOT NULL, device_id TEXT NOT NULL, n INTEGER NOT NULL,
	PRIMARY KEY (issue_id, hour, version, os, device, device_id)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS stats_hour ON stats(hour, issue_id);
CREATE TABLE IF NOT EXISTS devices (
	issue_id TEXT NOT NULL, device_id TEXT NOT NULL, hour INTEGER NOT NULL,
	PRIMARY KEY (issue_id, device_id)
) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS seen (id TEXT PRIMARY KEY, time INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS seen_time ON seen(time);
CREATE TABLE IF NOT EXISTS issue_meta (
	issue_id TEXT PRIMARY KEY, assignee TEXT NOT NULL DEFAULT '',
	labels TEXT NOT NULL DEFAULT '[]', recording_id TEXT NOT NULL DEFAULT ''
);
CREATE TABLE IF NOT EXISTS issue_notes (
	id TEXT PRIMARY KEY, issue_id TEXT NOT NULL, text TEXT NOT NULL, time INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS issue_notes_issue ON issue_notes(issue_id, time);
CREATE TABLE IF NOT EXISTS issue_screenshots (
	id TEXT PRIMARY KEY, issue_id TEXT NOT NULL, event_id TEXT NOT NULL DEFAULT '',
	source TEXT NOT NULL DEFAULT 'auto', caption TEXT NOT NULL DEFAULT '',
	mime_type TEXT NOT NULL DEFAULT 'image/png', bytes INTEGER NOT NULL DEFAULT 0,
	time INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS issue_screenshots_issue ON issue_screenshots(issue_id, time);
CREATE TABLE IF NOT EXISTS event_tags (
	issue_id TEXT NOT NULL, k TEXT NOT NULL, v TEXT NOT NULL, n INTEGER NOT NULL,
	PRIMARY KEY (issue_id, k, v)
) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS event_tags_kv ON event_tags(k, v, issue_id);
`

type reportStore struct {
	path     string
	keepDays int
	perIssue int
	inAll    int
	issues   int
	devices  int
	statRows int
	seenIDs  int
	now      func() time.Time

	mu     sync.Mutex // guards opening and pruned
	writer *sql.DB    // one connection, so there is one writer
	reader *sql.DB    // WAL lets reads go on beside it
	pruned time.Time
}

func newReportStore(path string, keepDays int) *reportStore {
	return &reportStore{path: path, keepDays: keepDays, now: time.Now,
		perIssue: maxEventsPerIssue, inAll: maxEventsInAll, issues: maxIssues,
		devices: maxIssueDevices, statRows: maxStatRows, seenIDs: maxSeenIDs}
}

// open is tried again on every use until it works, so fixing the folder needs
// no restart. It also prunes by age once an hour.
func (s *reportStore) open() (*sql.DB, *sql.DB, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.writer == nil {
		if err := os.MkdirAll(filepath.Dir(s.path), 0o755); err != nil {
			return nil, nil, err
		}
		// auto_vacuum only takes on a new file, so it comes before WAL writes one.
		dsn := s.path + "?_pragma=busy_timeout(5000)&_pragma=auto_vacuum(INCREMENTAL)" +
			"&_pragma=journal_mode(WAL)&_pragma=synchronous(NORMAL)&_pragma=journal_size_limit(16777216)"
		writer, err := sql.Open("sqlite", dsn)
		if err != nil {
			return nil, nil, err
		}
		writer.SetMaxOpenConns(1)
		if _, err := writer.Exec(reportSchema); err != nil {
			writer.Close()
			return nil, nil, err
		}
		// Idempotent migration for existing databases created before resolved_version.
		_, _ = writer.Exec(`ALTER TABLE issues ADD COLUMN resolved_version TEXT NOT NULL DEFAULT ''`)
		reader, err := sql.Open("sqlite", dsn)
		if err != nil {
			writer.Close()
			return nil, nil, err
		}
		reader.SetMaxOpenConns(4)
		s.writer, s.reader = writer, reader
	}
	if now := s.now(); now.Sub(s.pruned) >= time.Hour {
		// A failed prune (full or read-only disk) must not stop reading.
		var removedShots []string
		if err := write(s.writer, func(tx *sql.Tx) error {
			var pErr error
			removedShots, pErr = s.prune(tx)
			return pErr
		}); err == nil {
			s.pruned = now
			s.cleanupScreenshotFiles(removedShots)
			vacuum(s.writer)
		}
	}
	return s.writer, s.reader, nil
}

func (s *reportStore) close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.writer != nil {
		s.writer.Close()
		s.reader.Close()
		s.writer, s.reader = nil, nil
	}
}

func write(db *sql.DB, f func(*sql.Tx) error) error {
	tx, err := db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if err := f(tx); err != nil {
		return err
	}
	return tx.Commit()
}

// vacuum gives freed pages back to the disk. The pragma frees a page per row
// read, so the rows are drained.
func vacuum(db *sql.DB) {
	rows, err := db.Query("PRAGMA incremental_vacuum")
	if err != nil {
		return
	}
	defer rows.Close()
	for rows.Next() {
	}
}

func (s *reportStore) cutoff() int64 {
	return s.now().Add(-time.Duration(s.keepDays) * 24 * time.Hour).UnixMilli()
}

func (s *reportStore) prune(tx *sql.Tx) ([]string, error) {
	cutoff := s.cutoff()
	var removedShots []string
	rows, err := tx.Query("SELECT id FROM issue_screenshots WHERE time < ?", cutoff)
	if err == nil {
		for rows.Next() {
			var id string
			if scanErr := rows.Scan(&id); scanErr == nil {
				removedShots = append(removedShots, id)
			}
		}
		rows.Close()
	}
	for _, q := range []struct {
		sql string
		arg int64
	}{
		{"DELETE FROM issue_screenshots WHERE time < ?", cutoff},
		{"DELETE FROM events WHERE time < ?", cutoff},
		{"DELETE FROM stats WHERE hour < ?", cutoff / hourMs},
		{"DELETE FROM devices WHERE hour < ?", cutoff / hourMs},
		{"DELETE FROM seen WHERE time < ?", cutoff},
		{"DELETE FROM issues WHERE last_seen < ?", cutoff},
	} {
		if _, err := tx.Exec(q.sql, q.arg); err != nil {
			return nil, err
		}
	}
	return removedShots, nil
}

// add stores the events and returns how many were taken; a repeated id is taken
// (the device may drop it) but not counted again.
func (s *reportStore) add(events []storedEvent) (int, error) {
	accepted, _, _, err := s.addWithAlertsAndIDs(events)
	return accepted, err
}

func (s *reportStore) addWithAlerts(events []storedEvent) (int, []issueAlert, error) {
	accepted, alerts, _, err := s.addWithAlertsAndIDs(events)
	return accepted, alerts, err
}

func (s *reportStore) addWithAlertsAndIDs(events []storedEvent) (int, []issueAlert, []string, error) {
	writer, _, err := s.open()
	if err != nil {
		return 0, nil, nil, err
	}
	accepted := 0
	var alerts []issueAlert
	var issueIDs []string
	seenIssues := map[string]bool{}
	var removedShots []string
	var createdShots []string
	err = write(writer, func(tx *sql.Tx) error {
		touched := map[string]bool{}
		var rows int
		if err := tx.QueryRow("SELECT COUNT(*) FROM stats").Scan(&rows); err != nil {
			return err
		}
		for _, e := range events {
			if e.Time < s.cutoff() {
				continue
			}
			res, err := tx.Exec("INSERT OR IGNORE INTO seen (id, time) VALUES (?, ?)", e.ID, e.Time)
			if err != nil {
				return err
			}
			accepted++
			g := groupEvent(e.Project, e.reportEvent)
			if !seenIssues[g.id] {
				seenIssues[g.id] = true
				issueIDs = append(issueIDs, g.id)
			}
			if n, _ := res.RowsAffected(); n == 0 {
				continue
			}
			touched[g.id] = true
			var prevStatus, prevResolvedVer string
			prevErr := tx.QueryRow("SELECT status, resolved_version FROM issues WHERE id = ?", g.id).Scan(&prevStatus, &prevResolvedVer)
			shouldReopen := true
			if prevErr == nil && prevStatus == "resolved" && prevResolvedVer != "" && e.App.Version != "" {
				if compareVersions(e.App.Version, prevResolvedVer) <= 0 {
					shouldReopen = false
				}
			}
			if errors.Is(prevErr, sql.ErrNoRows) {
				alerts = append(alerts, issueAlert{
					Event:   "issue.new",
					IssueID: g.id,
					Project: e.Project,
					Kind:    e.Kind,
					Title:   g.title,
					Message: e.Message,
					Version: e.App.Version,
				})
			} else if prevErr == nil && prevStatus == "resolved" && shouldReopen {
				alerts = append(alerts, issueAlert{
					Event:   "issue.regressed",
					IssueID: g.id,
					Project: e.Project,
					Kind:    e.Kind,
					Title:   g.title,
					Message: e.Message,
					Version: e.App.Version,
				})
			}
			reopenFlag := 0
			if shouldReopen {
				reopenFlag = 1
			}
			// The newest event describes the issue; a resolved one comes back unless
			// resolved in a version newer than or equal to the event's app version.
			if _, err := tx.Exec(`INSERT INTO issues
				(id, project, kind, title, culprit, message, first_seen, last_seen, first_version, last_version)
				VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
				ON CONFLICT(id) DO UPDATE SET
					title = CASE WHEN excluded.last_seen >= last_seen THEN excluded.title ELSE title END,
					culprit = CASE WHEN excluded.last_seen >= last_seen THEN excluded.culprit ELSE culprit END,
					message = CASE WHEN excluded.last_seen >= last_seen THEN excluded.message ELSE message END,
					last_version = CASE WHEN excluded.last_seen >= last_seen THEN excluded.last_version ELSE last_version END,
					first_version = CASE WHEN excluded.first_seen < first_seen THEN excluded.first_version ELSE first_version END,
					first_seen = MIN(first_seen, excluded.first_seen),
					last_seen = MAX(last_seen, excluded.last_seen),
					regressed = CASE WHEN status = 'resolved' AND ? = 1 THEN 1 ELSE regressed END,
					status = CASE WHEN status = 'resolved' AND ? = 1 THEN 'open' ELSE status END,
					resolved_version = CASE WHEN status = 'resolved' AND ? = 1 THEN '' ELSE resolved_version END`,
				g.id, e.Project, e.Kind, g.title, g.culprit, e.Message, e.Time, e.Time,
				e.App.Version, e.App.Version, reopenFlag, reopenFlag, reopenFlag); err != nil {
				return err
			}
			var pendingShot *issueScreenshot
			var pendingData []byte
			if strings.TrimSpace(e.Screenshot) != "" {
				if data, mime, decErr := decodeScreenshotDataURL(e.Screenshot); decErr == nil {
					shot := issueScreenshot{
						ID:       randomHexID(),
						IssueID:  g.id,
						EventID:  e.ID,
						Source:   normalizeScreenshotSource(e.ScreenshotSource),
						Caption:  cut(strings.TrimSpace(e.ScreenshotCaption), maxReportCrumbLen),
						MimeType: mime,
						Bytes:    len(data),
						Time:     e.Time,
					}
					pendingShot = &shot
					pendingData = data
					e.ScreenshotID = shot.ID
				}
			}
			e.Screenshot = ""
			payload, err := json.Marshal(e)
			if err != nil {
				return err
			}
			if _, err := tx.Exec(`INSERT OR REPLACE INTO events
				(id, issue_id, time, count, version, os, device, device_id, user, payload)
				VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
				e.ID, g.id, e.Time, e.Count, e.App.Version, e.Device.system(), e.Device.Name, e.Device.ID,
				e.User, string(payload)); err != nil {
				return err
			}
			if pendingShot != nil {
				trimmed, err := s.insertScreenshotTx(tx, *pendingShot, pendingData)
				if err != nil {
					return err
				}
				createdShots = append(createdShots, pendingShot.ID)
				removedShots = append(removedShots, trimmed...)
			}
			if err := s.count(tx, g.id, e, &rows); err != nil {
				return err
			}
			if err := upsertTagsTx(tx, g.id, e.Tags, e.Count); err != nil {
				return err
			}
		}
		for id := range touched {
			if _, err := tx.Exec(`DELETE FROM events WHERE id IN (SELECT id FROM events
				WHERE issue_id = ? ORDER BY time DESC, rowid DESC LIMIT -1 OFFSET ?)`, id, s.perIssue); err != nil {
				return err
			}
		}
		if _, err := tx.Exec(`DELETE FROM events WHERE id IN (SELECT id FROM events
			ORDER BY time DESC, rowid DESC LIMIT -1 OFFSET ?)`, s.inAll); err != nil {
			return err
		}
		if _, err := tx.Exec(`DELETE FROM seen WHERE rowid IN (SELECT rowid FROM seen
			ORDER BY rowid DESC LIMIT -1 OFFSET ?)`, s.seenIDs); err != nil {
			return err
		}
		droppedShots, err := s.capIssues(tx)
		removedShots = append(removedShots, droppedShots...)
		return err
	})
	if err != nil {
		s.cleanupScreenshotFiles(createdShots)
		return 0, nil, nil, err
	}
	s.cleanupScreenshotFiles(removedShots)
	vacuum(writer)
	return accepted, alerts, issueIDs, nil
}

// count adds an event to the hourly stats. Past the device cap of its issue a
// new device is not told apart, and past the row cap nothing new is: the event
// still counts.
func (s *reportStore) count(tx *sql.Tx, issueID string, e storedEvent, rows *int) error {
	hour := e.Time / hourMs
	version, system, device, deviceID := e.App.Version, e.Device.OS, e.Device.Name, e.Device.ID
	if deviceID != "" {
		var known, total int
		if err := tx.QueryRow("SELECT COUNT(*) FROM devices WHERE issue_id = ? AND device_id = ?",
			issueID, deviceID).Scan(&known); err != nil {
			return err
		}
		if known == 0 {
			if err := tx.QueryRow("SELECT COUNT(*) FROM devices WHERE issue_id = ?", issueID).Scan(&total); err != nil {
				return err
			}
		}
		if total >= s.devices {
			device, deviceID = "", ""
		} else if _, err := tx.Exec(`INSERT INTO devices (issue_id, device_id, hour) VALUES (?, ?, ?)
			ON CONFLICT DO UPDATE SET hour = MAX(hour, excluded.hour)`, issueID, deviceID, hour); err != nil {
			return err
		}
	}
	res, err := tx.Exec(`UPDATE stats SET n = n + ? WHERE issue_id = ? AND hour = ? AND version = ?
		AND os = ? AND device = ? AND device_id = ?`, e.Count, issueID, hour, version, system, device, deviceID)
	if err != nil {
		return err
	}
	if n, _ := res.RowsAffected(); n > 0 {
		return nil
	}
	if *rows >= s.statRows {
		version, system, device, deviceID = "", "", "", ""
	}
	*rows++
	_, err = tx.Exec(`INSERT INTO stats (issue_id, hour, version, os, device, device_id, n)
		VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO UPDATE SET n = n + excluded.n`,
		issueID, hour, version, system, device, deviceID, e.Count)
	return err
}

// capIssues removes issues over the cap, each from the project that has the
// most, so one project cannot push the others out. Closed ones go first, then
// the longest quiet.
func (s *reportStore) capIssues(tx *sql.Tx) ([]string, error) {
	var total int
	var removedShots []string
	if err := tx.QueryRow("SELECT COUNT(*) FROM issues").Scan(&total); err != nil {
		return nil, err
	}
	for ; total > s.issues; total-- {
		var id string
		err := tx.QueryRow(`SELECT id FROM issues WHERE project =
			(SELECT project FROM issues GROUP BY project ORDER BY COUNT(*) DESC, project LIMIT 1)
			ORDER BY status = 'open', last_seen, id LIMIT 1`).Scan(&id)
		if err != nil {
			return nil, err
		}
		_, shots, err := dropIssue(tx, id)
		removedShots = append(removedShots, shots...)
		if err != nil {
			return nil, err
		}
	}
	return removedShots, nil
}

// dropIssue reports whether there was such an issue. Its event ids stay in seen.
func dropIssue(tx *sql.Tx, id string) (bool, []string, error) {
	var removedShots []string
	rows, err := tx.Query("SELECT id FROM issue_screenshots WHERE issue_id = ?", id)
	if err == nil {
		for rows.Next() {
			var shotID string
			if scanErr := rows.Scan(&shotID); scanErr == nil {
				removedShots = append(removedShots, shotID)
			}
		}
		rows.Close()
	}
	for _, table := range []string{"events", "stats", "devices", "issue_screenshots", "event_tags"} {
		if _, err := tx.Exec("DELETE FROM "+table+" WHERE issue_id = ?", id); err != nil {
			return false, nil, err
		}
	}
	res, err := tx.Exec("DELETE FROM issues WHERE id = ?", id)
	if err != nil {
		return false, nil, err
	}
	n, _ := res.RowsAffected()
	return n > 0, removedShots, nil
}

type reportFilter struct {
	project, kind, q, version, os, status, sort, rangeName string
	user, tagKey, tagVal                                   string
	regressedOnly                                          bool
	from, to, span, bucketMs                               int64
	offset, limit                                          int
}

type reportIssue struct {
	ID              string  `json:"id"`
	Project         string  `json:"project"`
	Kind            string  `json:"kind"`
	Title           string  `json:"title"`
	Culprit         string  `json:"culprit"`
	Message         string  `json:"message"`
	Status          string  `json:"status"`
	Regressed       bool    `json:"regressed"`
	FirstSeen       int64   `json:"firstSeen"`
	LastSeen        int64   `json:"lastSeen"`
	Count           int     `json:"count"`
	Devices         int     `json:"devices"`
	LastVersion     string  `json:"lastVersion"`
	ResolvedVersion string  `json:"resolvedVersion,omitempty"`
	Screenshots     int     `json:"screenshots"`
	Spark           [24]int `json:"spark"`
}

type nameCount struct {
	Name  string `json:"name"`
	Count int    `json:"count"`
}

type reportList struct {
	Total  int            `json:"total"`
	Counts map[string]int `json:"counts"`
	Items  []reportIssue  `json:"items"`
}

var reportOrder = map[string]string{
	"last":    "i.last_seen DESC",
	"first":   "i.first_seen DESC",
	"count":   "total DESC, i.last_seen DESC",
	"devices": "devices DESC, total DESC",
}

// scope is the FROM and WHERE shared by the list and summary queries: the stats
// in the hours of the range, joined to their issues. Values only go in args.
func (f reportFilter) scope(from, to int64) (string, []any) {
	query := " FROM stats s JOIN issues i ON i.id = s.issue_id WHERE s.hour >= ? AND s.hour <= ?"
	args := []any{from / hourMs, to / hourMs}
	for _, c := range []struct{ column, value string }{
		{"i.project", f.project}, {"i.kind", f.kind}, {"s.version", f.version}, {"s.os", f.os},
	} {
		if c.value != "" {
			query += " AND " + c.column + " = ?"
			args = append(args, c.value)
		}
	}
	if f.user != "" {
		query += ` AND EXISTS (SELECT 1 FROM events e WHERE e.issue_id = i.id AND e.user = ?)`
		args = append(args, f.user)
	}
	if f.tagKey != "" {
		if f.tagVal != "" {
			query += ` AND EXISTS (SELECT 1 FROM event_tags t WHERE t.issue_id = i.id AND t.k = ? AND t.v = ?)`
			args = append(args, f.tagKey, f.tagVal)
		} else {
			query += ` AND EXISTS (SELECT 1 FROM event_tags t WHERE t.issue_id = i.id AND t.k = ?)`
			args = append(args, f.tagKey)
		}
	}
	if f.regressedOnly {
		query += ` AND i.regressed = 1`
	}
	if f.q != "" {
		like := "%" + strings.NewReplacer(`\`, `\\`, "%", `\%`, "_", `\_`).Replace(f.q) + "%"
		query += ` AND (i.title LIKE ? ESCAPE '\' OR i.culprit LIKE ? ESCAPE '\' OR i.message LIKE ? ESCAPE '\')`
		args = append(args, like, like, like)
	}
	return query, args
}

const issueColumns = `i.id, i.project, i.kind, i.title, i.culprit, i.message, i.status, i.regressed,
	i.first_seen, i.last_seen, i.last_version, i.resolved_version`

func scanIssue(row interface{ Scan(...any) error }, i *reportIssue, more ...any) error {
	return row.Scan(append([]any{&i.ID, &i.Project, &i.Kind, &i.Title, &i.Culprit, &i.Message, &i.Status,
		&i.Regressed, &i.FirstSeen, &i.LastSeen, &i.LastVersion, &i.ResolvedVersion}, more...)...)
}

// each runs a query and hands every row to scan.
func each(db *sql.DB, query string, args []any, scan func(*sql.Rows) error) error {
	rows, err := db.Query(query, args...)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		if err := scan(rows); err != nil {
			return err
		}
	}
	return rows.Err()
}

func issuesIn(db *sql.DB, f reportFilter, status, order string, limit, offset int) ([]reportIssue, error) {
	where, args := f.scope(f.from, f.to)
	if status != "all" {
		where += " AND i.status = ?"
		args = append(args, status)
	}
	query := "SELECT " + issueColumns + ", SUM(s.n) AS total, COUNT(DISTINCT NULLIF(s.device_id, '')) AS devices" +
		where + " GROUP BY i.id ORDER BY " + order + ", i.id LIMIT ? OFFSET ?"
	items := []reportIssue{}
	err := each(db, query, append(args, limit, offset), func(rows *sql.Rows) error {
		var i reportIssue
		if err := scanIssue(rows, &i, &i.Count, &i.Devices); err != nil {
			return err
		}
		items = append(items, i)
		return nil
	})
	if err != nil {
		return nil, err
	}
	if len(items) > 0 {
		ids := make([]string, len(items))
		for i, item := range items {
			ids[i] = item.ID
		}
		if counts, cErr := screenshotCounts(db, ids); cErr == nil {
			for i := range items {
				items[i].Screenshots = counts[items[i].ID]
			}
		}
	}
	return items, sparks(db, f, items)
}

// sparks fills the 24 steps over the range, under the same filters as the counts.
func sparks(db *sql.DB, f reportFilter, items []reportIssue) error {
	if len(items) == 0 {
		return nil
	}
	where, args := f.scope(f.from, f.to)
	at := map[string]int{}
	marks := make([]string, len(items))
	for n, item := range items {
		at[item.ID], marks[n] = n, "?"
		args = append(args, item.ID)
	}
	where += " AND s.issue_id IN (" + strings.Join(marks, ",") + ")"
	step := f.span / 24
	return each(db, "SELECT s.issue_id, s.hour, SUM(s.n)"+where+" GROUP BY s.issue_id, s.hour", args,
		func(rows *sql.Rows) error {
			var id string
			var hour int64
			var n int
			if err := rows.Scan(&id, &hour, &n); err != nil {
				return err
			}
			if slot := (hour*hourMs - f.from) / step; slot >= 0 && slot < 24 {
				items[at[id]].Spark[slot] += n
			}
			return nil
		})
}

func (s *reportStore) list(f reportFilter) (reportList, error) {
	out := reportList{Counts: map[string]int{"open": 0, "resolved": 0, "ignored": 0}, Items: []reportIssue{}}
	_, db, err := s.open()
	if err != nil {
		return out, err
	}
	where, args := f.scope(f.from, f.to)
	err = each(db, "SELECT i.status, COUNT(DISTINCT i.id)"+where+" GROUP BY i.status", args, func(rows *sql.Rows) error {
		var status string
		var n int
		if err := rows.Scan(&status, &n); err != nil {
			return err
		}
		out.Counts[status] = n
		return nil
	})
	if err != nil {
		return out, err
	}
	if f.status == "all" {
		out.Total = out.Counts["open"] + out.Counts["resolved"] + out.Counts["ignored"]
	} else {
		out.Total = out.Counts[f.status]
	}
	out.Items, err = issuesIn(db, f, f.status, reportOrder[f.sort], f.limit, f.offset)
	return out, err
}

type reportTotals struct {
	Events     int `json:"events"`
	NewIssues  int `json:"newIssues"`
	OpenIssues int `json:"openIssues"`
	Devices    int `json:"devices"`
}

type reportPrevious struct {
	Events    int `json:"events"`
	NewIssues int `json:"newIssues"`
	Devices   int `json:"devices"`
}

type summaryPoint struct {
	T        int64 `json:"t"`
	Errors   int   `json:"errors"`
	Requests int   `json:"requests"`
}

type reportSummary struct {
	Enabled   reportsEnabled `json:"enabled"`
	Range     string         `json:"range"`
	From      int64          `json:"from"`
	To        int64          `json:"to"`
	BucketMs  int64          `json:"bucketMs"`
	Totals    reportTotals   `json:"totals"`
	Previous  reportPrevious `json:"previous"`
	Series    []summaryPoint `json:"series"`
	TopIssues []reportIssue  `json:"topIssues"`
	Versions  []nameCount    `json:"versions"`
	Systems   []nameCount    `json:"systems"`
	Projects  []string       `json:"projects"`
}

// totals counts events, devices and new issues of one period, both ends included.
func totals(db *sql.DB, f reportFilter, from, to int64) (events, newIssues, devices int, err error) {
	where, args := f.scope(from, to)
	err = db.QueryRow("SELECT COALESCE(SUM(s.n), 0), COUNT(DISTINCT NULLIF(s.device_id, ''))"+where, args...).
		Scan(&events, &devices)
	if err != nil {
		return
	}
	err = db.QueryRow("SELECT COUNT(DISTINCT i.id)"+where+" AND i.first_seen >= ? AND i.first_seen <= ?",
		append(args, from, to)...).Scan(&newIssues)
	return
}

// names counts the events of each version, system or device; column is a
// constant of this file, never input.
func names(db *sql.DB, column, where string, args []any, limit int) ([]nameCount, error) {
	out := []nameCount{}
	query := "SELECT " + column + ", SUM(s.n) AS total" + where + " AND " + column + " != ''" +
		" GROUP BY " + column + " ORDER BY total DESC, " + column + " LIMIT ?"
	err := each(db, query, append(args[:len(args):len(args)], limit), func(rows *sql.Rows) error {
		var n nameCount
		if err := rows.Scan(&n.Name, &n.Count); err != nil {
			return err
		}
		out = append(out, n)
		return nil
	})
	return out, err
}

func (s *reportStore) summary(f reportFilter) (reportSummary, error) {
	out := reportSummary{Range: f.rangeName, From: f.from, To: f.to, BucketMs: f.bucketMs, Projects: []string{}}
	_, db, err := s.open()
	if err != nil {
		return out, err
	}
	t := &out.Totals
	if t.Events, t.NewIssues, t.Devices, err = totals(db, f, f.from, f.to); err != nil {
		return out, err
	}
	p := &out.Previous
	if p.Events, p.NewIssues, p.Devices, err = totals(db, f, f.from-f.span, f.from-1); err != nil {
		return out, err
	}
	where, args := f.scope(f.from, f.to)
	err = db.QueryRow("SELECT COUNT(DISTINCT i.id)"+where+" AND i.status = 'open'", args...).Scan(&t.OpenIssues)
	if err != nil {
		return out, err
	}
	for at := f.from; at < f.from+f.span; at += f.bucketMs {
		out.Series = append(out.Series, summaryPoint{T: at})
	}
	err = each(db, "SELECT i.kind, s.hour, SUM(s.n)"+where+" GROUP BY i.kind, s.hour", args, func(rows *sql.Rows) error {
		var kind string
		var hour int64
		var n int
		if err := rows.Scan(&kind, &hour, &n); err != nil {
			return err
		}
		at := (hour*hourMs - f.from) / f.bucketMs
		if at < 0 || at >= int64(len(out.Series)) {
			return nil
		}
		if kind == "request" {
			out.Series[at].Requests += n
		} else {
			out.Series[at].Errors += n
		}
		return nil
	})
	if err != nil {
		return out, err
	}
	if out.TopIssues, err = issuesIn(db, f, "open", reportOrder["count"], 6, 0); err != nil {
		return out, err
	}
	if out.Versions, err = names(db, "s.version", where, args, 6); err != nil {
		return out, err
	}
	if out.Systems, err = names(db, "s.os", where, args, 6); err != nil {
		return out, err
	}
	// Every project, so the picker keeps them while one is chosen.
	err = each(db, "SELECT DISTINCT project FROM issues ORDER BY project", nil, func(rows *sql.Rows) error {
		var name string
		if err := rows.Scan(&name); err != nil {
			return err
		}
		out.Projects = append(out.Projects, name)
		return nil
	})
	return out, err
}

type countPoint struct {
	T     int64 `json:"t"`
	Count int   `json:"count"`
}

type eventRow struct {
	ID       string `json:"id"`
	Time     int64  `json:"time"`
	Count    int    `json:"count"`
	Version  string `json:"version"`
	OS       string `json:"os"`
	Device   string `json:"device"`
	DeviceID string `json:"deviceId"`
	User     string `json:"user"`
}

type reportDetail struct {
	Issue        reportIssue            `json:"issue"`
	FirstVersion string                 `json:"firstVersion"`
	Series       []countPoint           `json:"series"`
	Versions     []nameCount            `json:"versions"`
	Systems      []nameCount            `json:"systems"`
	DeviceNames  []nameCount            `json:"deviceNames"`
	Tags         map[string][]nameCount `json:"tags,omitempty"`
	Events       []eventRow             `json:"events"`
	Latest       json.RawMessage        `json:"latest"` // null when every event was pruned
}

func (s *reportStore) detail(id string, f reportFilter) (reportDetail, error) {
	out := reportDetail{Events: []eventRow{}}
	_, db, err := s.open()
	if err != nil {
		return out, err
	}
	err = scanIssue(db.QueryRow("SELECT "+issueColumns+", i.first_version FROM issues i WHERE i.id = ?", id),
		&out.Issue, &out.FirstVersion)
	if errors.Is(err, sql.ErrNoRows) {
		return out, errIssueNotFound
	}
	if err != nil {
		return out, err
	}
	where, args := f.scope(f.from, f.to)
	where += " AND s.issue_id = ?"
	args = append(args, id)
	err = db.QueryRow("SELECT COALESCE(SUM(s.n), 0), COUNT(DISTINCT NULLIF(s.device_id, ''))"+where, args...).
		Scan(&out.Issue.Count, &out.Issue.Devices)
	if err != nil {
		return out, err
	}
	one := []reportIssue{out.Issue}
	if err := sparks(db, f, one); err != nil {
		return out, err
	}
	out.Issue = one[0]
	if counts, cErr := screenshotCounts(db, []string{id}); cErr == nil {
		out.Issue.Screenshots = counts[id]
	}
	for at := f.from; at < f.from+f.span; at += f.bucketMs {
		out.Series = append(out.Series, countPoint{T: at})
	}
	err = each(db, "SELECT s.hour, SUM(s.n)"+where+" GROUP BY s.hour", args, func(rows *sql.Rows) error {
		var hour int64
		var n int
		if err := rows.Scan(&hour, &n); err != nil {
			return err
		}
		if at := (hour*hourMs - f.from) / f.bucketMs; at >= 0 && at < int64(len(out.Series)) {
			out.Series[at].Count += n
		}
		return nil
	})
	if err != nil {
		return out, err
	}
	for column, dst := range map[string]*[]nameCount{"s.version": &out.Versions, "s.os": &out.Systems, "s.device": &out.DeviceNames} {
		if *dst, err = names(db, column, where, args, 50); err != nil {
			return out, err
		}
	}
	if tags, tErr := loadIssueTags(db, id); tErr == nil && len(tags) > 0 {
		out.Tags = tags
	}
	// The events are not cut to the range: an old issue still shows its last ones.
	err = each(db, `SELECT id, time, count, version, os, device, device_id, user FROM events
		WHERE issue_id = ? ORDER BY time DESC, rowid DESC LIMIT 50`, []any{id}, func(rows *sql.Rows) error {
		var e eventRow
		if err := rows.Scan(&e.ID, &e.Time, &e.Count, &e.Version, &e.OS, &e.Device, &e.DeviceID, &e.User); err != nil {
			return err
		}
		out.Events = append(out.Events, e)
		return nil
	})
	if err != nil {
		return out, err
	}
	if len(out.Events) > 0 {
		out.Latest, err = s.event(id, out.Events[0].ID)
		if errors.Is(err, errIssueNotFound) {
			err = nil // pruned between the two reads
		}
	}
	return out, err
}

func (s *reportStore) event(issueID, eventID string) (json.RawMessage, error) {
	_, db, err := s.open()
	if err != nil {
		return nil, err
	}
	var payload string
	err = db.QueryRow("SELECT payload FROM events WHERE id = ? AND issue_id = ?", eventID, issueID).Scan(&payload)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, errIssueNotFound
	}
	if err != nil {
		return nil, err
	}
	return json.RawMessage(payload), nil
}

// setStatus is what a person decided, so it also clears "came back".
func (s *reportStore) setStatus(ids []string, status string) (int, error) {
	return s.setStatusWithVersion(ids, status, "")
}

// setStatusWithVersion updates issue statuses. When status is "resolved",
// resolvedVersion ("current" uses each issue's last_version) guards against
// old offline devices reopening fixed issues.
func (s *reportStore) setStatusWithVersion(ids []string, status, resolvedVersion string) (int, error) {
	writer, _, err := s.open()
	if err != nil {
		return 0, err
	}
	changed := 0
	err = write(writer, func(tx *sql.Tx) error {
		for _, id := range ids {
			var res sql.Result
			var execErr error
			if status == "resolved" {
				if resolvedVersion == "current" {
					res, execErr = tx.Exec("UPDATE issues SET status = 'resolved', regressed = 0, resolved_version = last_version WHERE id = ?", id)
				} else {
					res, execErr = tx.Exec("UPDATE issues SET status = 'resolved', regressed = 0, resolved_version = ? WHERE id = ?", resolvedVersion, id)
				}
			} else {
				res, execErr = tx.Exec("UPDATE issues SET status = ?, regressed = 0, resolved_version = '' WHERE id = ? AND status != ?", status, id, status)
			}
			if execErr != nil {
				return execErr
			}
			n, _ := res.RowsAffected()
			changed += int(n)
		}
		return nil
	})
	if err != nil {
		return 0, err
	}
	return changed, nil
}

// delete keeps the seen ids, so a device sending again does not bring it back.
func (s *reportStore) delete(ids []string) (int, error) {
	writer, _, err := s.open()
	if err != nil {
		return 0, err
	}
	deleted := 0
	var removedShots []string
	err = write(writer, func(tx *sql.Tx) error {
		for _, id := range ids {
			found, shots, err := dropIssue(tx, id)
			removedShots = append(removedShots, shots...)
			if err != nil {
				return err
			}
			if found {
				deleted++
			}
		}
		return nil
	})
	if err != nil {
		return 0, err
	}
	s.cleanupScreenshotFiles(removedShots)
	vacuum(writer)
	return deleted, nil
}
