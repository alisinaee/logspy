package main

import (
	"database/sql"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"unicode/utf8"

	"github.com/HuolalaTech/page-spy-api/serve/common"
	"github.com/labstack/echo/v4"
)

type issueMeta struct {
	Assignee    string   `json:"assignee"`
	Labels      []string `json:"labels"`
	RecordingID string   `json:"recordingId"`
}

type issueNote struct {
	ID   string `json:"id"`
	Text string `json:"text"`
	Time int64  `json:"time"`
}

func (s *reportStore) getIssueMetaAndNotes(issueID string) (issueMeta, []issueNote, error) {
	_, reader, err := s.open()
	if err != nil {
		return issueMeta{}, nil, err
	}
	meta := issueMeta{Labels: []string{}}
	var labelsJSON string
	err = reader.QueryRow(`SELECT assignee, labels, recording_id FROM issue_meta WHERE issue_id = ?`, issueID).
		Scan(&meta.Assignee, &labelsJSON, &meta.RecordingID)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		return meta, nil, err
	}
	if labelsJSON != "" {
		_ = json.Unmarshal([]byte(labelsJSON), &meta.Labels)
		if meta.Labels == nil {
			meta.Labels = []string{}
		}
	}
	rows, err := reader.Query(`SELECT id, text, time FROM issue_notes WHERE issue_id = ? ORDER BY time DESC LIMIT 100`, issueID)
	if err != nil {
		return meta, nil, err
	}
	defer rows.Close()
	notes := []issueNote{}
	for rows.Next() {
		var n issueNote
		if err := rows.Scan(&n.ID, &n.Text, &n.Time); err != nil {
			return meta, nil, err
		}
		notes = append(notes, n)
	}
	return meta, notes, rows.Err()
}

func (s *reportStore) addIssueNote(issueID, text string) (issueNote, error) {
	writer, _, err := s.open()
	if err != nil {
		return issueNote{}, err
	}
	note := issueNote{
		ID:   randomHexID(),
		Text: text,
		Time: s.now().UnixMilli(),
	}
	err = write(writer, func(tx *sql.Tx) error {
		var exists int
		if err := tx.QueryRow(`SELECT COUNT(*) FROM issues WHERE id = ?`, issueID).Scan(&exists); err != nil {
			return err
		}
		if exists == 0 {
			return errIssueNotFound
		}
		_, err := tx.Exec(`INSERT INTO issue_notes (id, issue_id, text, time) VALUES (?, ?, ?, ?)`,
			note.ID, issueID, note.Text, note.Time)
		return err
	})
	return note, err
}

func (s *reportStore) deleteIssueNote(issueID, noteID string) error {
	writer, _, err := s.open()
	if err != nil {
		return err
	}
	return write(writer, func(tx *sql.Tx) error {
		_, err := tx.Exec(`DELETE FROM issue_notes WHERE issue_id = ? AND id = ?`, issueID, noteID)
		return err
	})
}

func (s *reportStore) setIssueMeta(issueID string, meta issueMeta) error {
	writer, _, err := s.open()
	if err != nil {
		return err
	}
	if meta.Labels == nil {
		meta.Labels = []string{}
	}
	raw, err := json.Marshal(meta.Labels)
	if err != nil {
		return err
	}
	return write(writer, func(tx *sql.Tx) error {
		var exists int
		if err := tx.QueryRow(`SELECT COUNT(*) FROM issues WHERE id = ?`, issueID).Scan(&exists); err != nil {
			return err
		}
		if exists == 0 {
			return errIssueNotFound
		}
		_, err := tx.Exec(`INSERT INTO issue_meta (issue_id, assignee, labels, recording_id)
			VALUES (?, ?, ?, ?)
			ON CONFLICT(issue_id) DO UPDATE SET
				assignee = excluded.assignee,
				labels = excluded.labels,
				recording_id = excluded.recording_id`,
			issueID, meta.Assignee, string(raw), meta.RecordingID)
		return err
	})
}

func registerIssueNotesRoutes(e *echo.Echo, reports *reportStore, auth echo.MiddlewareFunc) {
	e.GET(reportsIssuesRoute+"/:id/notes", func(c echo.Context) error {
		meta, notes, err := reports.getIssueMetaAndNotes(c.Param("id"))
		if err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not load issue notes")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"meta":  meta,
			"notes": notes,
		}))
	}, auth)

	e.POST(reportsIssuesRoute+"/:id/notes", func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, 16*1024))
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Could not read request")
		}
		var in struct {
			Text string `json:"text"`
		}
		if err := json.Unmarshal(body, &in); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Invalid JSON")
		}
		text := strings.TrimSpace(in.Text)
		if text == "" || utf8.RuneCountInString(text) > 2000 {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Note must be 1 to 2000 characters")
		}
		note, err := reports.addIssueNote(c.Param("id"), text)
		if errors.Is(err, errIssueNotFound) {
			return settingsError(c, http.StatusNotFound, "ISSUE_NOT_FOUND", "The issue was not found")
		}
		if err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not save note")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(note))
	}, auth)

	e.DELETE(reportsIssuesRoute+"/:id/notes/:noteId", func(c echo.Context) error {
		if err := reports.deleteIssueNote(c.Param("id"), c.Param("noteId")); err != nil {
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not delete note")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]bool{"deleted": true}))
	}, auth)

	e.PUT(reportsIssuesRoute+"/:id/meta", func(c echo.Context) error {
		body, err := io.ReadAll(io.LimitReader(c.Request().Body, 16*1024))
		if err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Could not read request")
		}
		var meta issueMeta
		if err := json.Unmarshal(body, &meta); err != nil {
			return settingsError(c, http.StatusBadRequest, "INVALID_REPORT", "Invalid JSON")
		}
		meta.Assignee = cut(strings.TrimSpace(meta.Assignee), 80)
		meta.RecordingID = cut(strings.TrimSpace(meta.RecordingID), 120)
		cleanLabels := make([]string, 0, len(meta.Labels))
		for _, l := range meta.Labels {
			l = cut(strings.TrimSpace(l), 32)
			if l != "" && len(cleanLabels) < 10 {
				cleanLabels = append(cleanLabels, l)
			}
		}
		meta.Labels = cleanLabels
		if err := reports.setIssueMeta(c.Param("id"), meta); err != nil {
			if errors.Is(err, errIssueNotFound) {
				return settingsError(c, http.StatusNotFound, "ISSUE_NOT_FOUND", "The issue was not found")
			}
			return settingsError(c, http.StatusServiceUnavailable, "REPORTS_UNAVAILABLE", "Could not update issue metadata")
		}
		return c.JSON(http.StatusOK, common.NewSuccessResponse(meta))
	}, auth)
}
