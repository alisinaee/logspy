package main

import (
	"bytes"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/HuolalaTech/page-spy-api/serve/common"
	"github.com/labstack/echo/v4"
)

const (
	screenshotsDir         = "data/screenshots"
	maxScreenshotBytes     = 1024 * 1024
	maxScreenshotsPerIssue = 20
	maxScreenshotReqBytes  = 2 * 1024 * 1024
)

var (
	errInvalidScreenshot = errors.New("invalid screenshot image")
	screenshotIDRe       = regexp.MustCompile(`^[a-f0-9]{16,64}$`)
)

type issueScreenshot struct {
	ID       string `json:"id"`
	IssueID  string `json:"issueId"`
	EventID  string `json:"eventId,omitempty"`
	Source   string `json:"source"`
	Caption  string `json:"caption,omitempty"`
	MimeType string `json:"mimeType"`
	Bytes    int    `json:"bytes"`
	Time     int64  `json:"time"`
	DataURL  string `json:"dataUrl,omitempty"`
}

func (s *reportStore) shotDir() string {
	if s.path == "" {
		return screenshotsDir
	}
	return filepath.Join(filepath.Dir(s.path), "screenshots")
}

func mimeToExt(mime string) string {
	switch mime {
	case "image/png":
		return ".png"
	case "image/jpeg":
		return ".jpg"
	case "image/webp":
		return ".webp"
	default:
		return ".bin"
	}
}

func validImageMagic(mime string, data []byte) bool {
	switch mime {
	case "image/png":
		return len(data) >= 8 && bytes.Equal(data[:8], []byte{0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n'})
	case "image/jpeg":
		return len(data) >= 3 && data[0] == 0xff && data[1] == 0xd8 && data[2] == 0xff
	case "image/webp":
		return len(data) >= 12 && string(data[:4]) == "RIFF" && string(data[8:12]) == "WEBP"
	default:
		return false
	}
}

func decodeScreenshotDataURL(raw string) ([]byte, string, error) {
	trimmed := strings.TrimSpace(raw)
	if !strings.HasPrefix(trimmed, "data:") {
		return nil, "", errInvalidScreenshot
	}
	semi := strings.Index(trimmed, ";base64,")
	if semi <= len("data:") {
		return nil, "", errInvalidScreenshot
	}
	mime := strings.ToLower(trimmed[len("data:"):semi])
	if mime != "image/png" && mime != "image/jpeg" && mime != "image/webp" {
		return nil, "", errInvalidScreenshot
	}
	b64 := trimmed[semi+len(";base64,"):]
	if b64 == "" {
		return nil, "", errInvalidScreenshot
	}
	data, err := base64.StdEncoding.DecodeString(b64)
	if err != nil {
		return nil, "", errInvalidScreenshot
	}
	if len(data) == 0 || len(data) > maxScreenshotBytes {
		return nil, "", errInvalidScreenshot
	}
	if !validImageMagic(mime, data) {
		return nil, "", errInvalidScreenshot
	}
	return data, mime, nil
}

func normalizeScreenshotSource(source string) string {
	switch strings.ToLower(strings.TrimSpace(source)) {
	case "auto", "manual", "panel":
		return strings.ToLower(strings.TrimSpace(source))
	default:
		return "auto"
	}
}

func (s *reportStore) writeShotFile(id, mime string, data []byte) error {
	dir := s.shotDir()
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	target := filepath.Join(dir, id+mimeToExt(mime))
	tmp := target + ".tmp"
	if err := os.WriteFile(tmp, data, 0o600); err != nil {
		return err
	}
	if err := os.Rename(tmp, target); err != nil {
		_ = os.Remove(tmp)
		return err
	}
	return nil
}

func (s *reportStore) cleanupScreenshotFiles(ids []string) {
	if len(ids) == 0 {
		return
	}
	dir := s.shotDir()
	for _, id := range ids {
		if !screenshotIDRe.MatchString(id) {
			continue
		}
		for _, ext := range []string{".png", ".jpg", ".webp"} {
			_ = os.Remove(filepath.Join(dir, id+ext))
		}
	}
}

func (s *reportStore) insertScreenshotTx(tx *sql.Tx, shot issueScreenshot, data []byte) ([]string, error) {
	if err := s.writeShotFile(shot.ID, shot.MimeType, data); err != nil {
		return nil, err
	}
	if _, err := tx.Exec(`INSERT INTO issue_screenshots (id, issue_id, event_id, source, caption, mime_type, bytes, time)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
		shot.ID, shot.IssueID, shot.EventID, shot.Source, shot.Caption, shot.MimeType, shot.Bytes, shot.Time); err != nil {
		s.cleanupScreenshotFiles([]string{shot.ID})
		return nil, err
	}
	var trimmed []string
	rows, err := tx.Query(`SELECT id FROM issue_screenshots WHERE issue_id = ? ORDER BY time DESC, rowid DESC LIMIT -1 OFFSET ?`,
		shot.IssueID, maxScreenshotsPerIssue)
	if err != nil {
		return nil, err
	}
	for rows.Next() {
		var oldID string
		if err := rows.Scan(&oldID); err == nil {
			trimmed = append(trimmed, oldID)
		}
	}
	rows.Close()
	if len(trimmed) > 0 {
		for _, oldID := range trimmed {
			if _, err := tx.Exec(`DELETE FROM issue_screenshots WHERE id = ?`, oldID); err != nil {
				return nil, err
			}
		}
	}
	return trimmed, nil
}

func (s *reportStore) saveScreenshot(issueID, eventID, source, caption string, data []byte, mimeType string) (issueScreenshot, error) {
	writer, _, err := s.open()
	if err != nil {
		return issueScreenshot{}, err
	}
	shot := issueScreenshot{
		ID:       randomHexID(),
		IssueID:  issueID,
		EventID:  eventID,
		Source:   normalizeScreenshotSource(source),
		Caption:  cut(strings.TrimSpace(caption), maxReportCrumbLen),
		MimeType: mimeType,
		Bytes:    len(data),
		Time:     s.now().UnixMilli(),
	}
	var trimmed []string
	err = write(writer, func(tx *sql.Tx) error {
		var exists int
		if err := tx.QueryRow(`SELECT COUNT(*) FROM issues WHERE id = ?`, issueID).Scan(&exists); err != nil {
			return err
		}
		if exists == 0 {
			return errIssueNotFound
		}
		var insErr error
		trimmed, insErr = s.insertScreenshotTx(tx, shot, data)
		return insErr
	})
	if err != nil {
		s.cleanupScreenshotFiles([]string{shot.ID})
		return issueScreenshot{}, err
	}
	s.cleanupScreenshotFiles(trimmed)
	shot.DataURL = "data:" + mimeType + ";base64," + base64.StdEncoding.EncodeToString(data)
	return shot, nil
}

func (s *reportStore) listScreenshots(issueID string, inline bool) ([]issueScreenshot, error) {
	_, reader, err := s.open()
	if err != nil {
		return nil, err
	}
	out := []issueScreenshot{}
	err = each(reader, `SELECT id, issue_id, event_id, source, caption, mime_type, bytes, time
		FROM issue_screenshots WHERE issue_id = ? ORDER BY time DESC, rowid DESC LIMIT ?`,
		[]any{issueID, maxScreenshotsPerIssue}, func(rows *sql.Rows) error {
			var shot issueScreenshot
			if err := rows.Scan(&shot.ID, &shot.IssueID, &shot.EventID, &shot.Source, &shot.Caption, &shot.MimeType, &shot.Bytes, &shot.Time); err != nil {
				return err
			}
			if inline {
				if raw, readErr := os.ReadFile(filepath.Join(s.shotDir(), shot.ID+mimeToExt(shot.MimeType))); readErr == nil {
					shot.DataURL = "data:" + shot.MimeType + ";base64," + base64.StdEncoding.EncodeToString(raw)
				}
			}
			out = append(out, shot)
			return nil
		})
	return out, err
}

func (s *reportStore) getScreenshotFile(shotID string) (issueScreenshot, []byte, error) {
	if !screenshotIDRe.MatchString(shotID) {
		return issueScreenshot{}, nil, errIssueNotFound
	}
	_, reader, err := s.open()
	if err != nil {
		return issueScreenshot{}, nil, err
	}
	var shot issueScreenshot
	err = reader.QueryRow(`SELECT id, issue_id, event_id, source, caption, mime_type, bytes, time
		FROM issue_screenshots WHERE id = ?`, shotID).
		Scan(&shot.ID, &shot.IssueID, &shot.EventID, &shot.Source, &shot.Caption, &shot.MimeType, &shot.Bytes, &shot.Time)
	if errors.Is(err, sql.ErrNoRows) {
		return issueScreenshot{}, nil, errIssueNotFound
	}
	if err != nil {
		return issueScreenshot{}, nil, err
	}
	raw, err := os.ReadFile(filepath.Join(s.shotDir(), shot.ID+mimeToExt(shot.MimeType)))
	if err != nil {
		return issueScreenshot{}, nil, errIssueNotFound
	}
	return shot, raw, nil
}

func (s *reportStore) deleteScreenshot(issueID, shotID string) error {
	writer, _, err := s.open()
	if err != nil {
		return err
	}
	var deleted bool
	err = write(writer, func(tx *sql.Tx) error {
		res, err := tx.Exec(`DELETE FROM issue_screenshots WHERE issue_id = ? AND id = ?`, issueID, shotID)
		if err != nil {
			return err
		}
		n, _ := res.RowsAffected()
		deleted = n > 0
		return nil
	})
	if err != nil {
		return err
	}
	if deleted {
		s.cleanupScreenshotFiles([]string{shotID})
	}
	return nil
}

func screenshotCounts(db *sql.DB, ids []string) (map[string]int, error) {
	counts := make(map[string]int, len(ids))
	if len(ids) == 0 {
		return counts, nil
	}
	marks := make([]string, len(ids))
	args := make([]any, len(ids))
	for i, id := range ids {
		marks[i] = "?"
		args[i] = id
	}
	err := each(db, "SELECT issue_id, COUNT(*) FROM issue_screenshots WHERE issue_id IN ("+strings.Join(marks, ",")+") GROUP BY issue_id", args,
		func(rows *sql.Rows) error {
			var id string
			var n int
			if err := rows.Scan(&id, &n); err != nil {
				return err
			}
			counts[id] = n
			return nil
		})
	return counts, err
}

func registerIssueScreenshotRoutes(e *echo.Echo, reports *reportStore, auth echo.MiddlewareFunc) {
	e.GET(reportsIssuesRoute+"/:id/screenshots", func(c echo.Context) error {
		inline := c.QueryParam("inline") == "1" || c.QueryParam("inline") == "true"
		shots, err := reports.listScreenshots(c.Param("id"), inline)
		if err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not load issue screenshots")
		}
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(shots))
	}, auth)

	e.POST(reportsIssuesRoute+"/:id/screenshots", func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, maxScreenshotReqBytes+1))
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SCREENSHOT", "Could not read request")
		}
		if len(body) > maxScreenshotReqBytes {
			return settingsError(c, http.StatusRequestEntityTooLarge, "SCREENSHOT_TOO_LARGE", "Screenshot request exceeds 2 MB")
		}
		var in struct {
			DataURL string `json:"dataUrl"`
			Source  string `json:"source"`
			Caption string `json:"caption"`
		}
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SCREENSHOT", "Invalid JSON")
		}
		data, mime, err := decodeScreenshotDataURL(in.DataURL)
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_SCREENSHOT", "Expected a valid PNG, JPEG, or WebP data URL up to 1 MB")
		}
		source := in.Source
		if source == "" {
			source = "panel"
		}
		shot, err := reports.saveScreenshot(c.Param("id"), "", source, in.Caption, data, mime)
		if errors.Is(err, errIssueNotFound) {
			return settingsError(c, http.StatusNotFound, "ISSUE_NOT_FOUND", "The issue was not found")
		}
		if err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not save screenshot")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(shot))
	}, auth)

	e.GET("/api/v1/reports/screenshots/:shotId", func(c echo.Context) error {
		shot, data, err := reports.getScreenshotFile(c.Param("shotId"))
		if errors.Is(err, errIssueNotFound) {
			return settingsError(c, http.StatusNotFound, "SCREENSHOT_NOT_FOUND", "Screenshot not found")
		}
		if err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not read screenshot")
		}
		c.Response().Header().Set("Cache-Control", "private, max-age=3600")
		return c.Blob(http.StatusOK, shot.MimeType, data)
	}, auth)

	e.DELETE(reportsIssuesRoute+"/:id/screenshots/:shotId", func(c echo.Context) error {
		if err := reports.deleteScreenshot(c.Param("id"), c.Param("shotId")); err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not delete screenshot")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]bool{"deleted": true}))
	}, auth)
}
