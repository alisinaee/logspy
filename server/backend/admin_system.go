package main

import (
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"time"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/HuolalaTech/page-spy-api/room"
	"github.com/HuolalaTech/page-spy-api/serve/common"
	selfMiddleware "github.com/HuolalaTech/page-spy-api/serve/middleware"
	"github.com/labstack/echo/v4"
)

const (
	systemHealthRoute    = "/api/v1/system/health"
	recordingsPruneRoute = "/api/v1/recordings/prune"
	recordingsDir        = "data/log"
)

var serverStartedAt = time.Now()

type recordingFileInfo struct {
	path    string
	size    int64
	modTime time.Time
}

func scanDirFiles(dir string) (files []recordingFileInfo, totalBytes int64) {
	_ = filepath.WalkDir(dir, func(path string, d fs.DirEntry, err error) error {
		if err != nil || d.IsDir() {
			return nil
		}
		info, err := d.Info()
		if err != nil {
			return nil
		}
		files = append(files, recordingFileInfo{
			path:    path,
			size:    info.Size(),
			modTime: info.ModTime(),
		})
		totalBytes += info.Size()
		return nil
	})
	return files, totalBytes
}

func fileSizeBytes(path string) int64 {
	info, err := os.Stat(path)
	if err != nil {
		return 0
	}
	return info.Size()
}

func recordingRetentionLimits() (keepDays int, maxMB int) {
	if v, err := strconv.Atoi(os.Getenv("RECORDINGS_KEEP_DAYS")); err == nil && v > 0 {
		keepDays = v
	}
	if v, err := strconv.Atoi(os.Getenv("RECORDINGS_MAX_MB")); err == nil && v > 0 {
		maxMB = v
	}
	return keepDays, maxMB
}

// pruneRecordings deletes recordings older than keepDays (if > 0) and then
// deletes the oldest remaining files until total size <= maxMB (if > 0).
func pruneRecordings(dir string, keepDays, maxMB int, now time.Time) (deleted int, freedBytes int64) {
	files, totalBytes := scanDirFiles(dir)
	if len(files) == 0 {
		return 0, 0
	}
	sort.Slice(files, func(i, j int) bool {
		return files[i].modTime.Before(files[j].modTime)
	})

	kept := make([]recordingFileInfo, 0, len(files))
	cutoff := now.Add(-time.Duration(keepDays) * 24 * time.Hour)
	for _, f := range files {
		if keepDays > 0 && f.modTime.Before(cutoff) {
			if err := os.Remove(f.path); err == nil {
				deleted++
				freedBytes += f.size
				totalBytes -= f.size
				continue
			}
		}
		kept = append(kept, f)
	}

	if maxMB > 0 {
		maxBytes := int64(maxMB) * 1024 * 1024
		for _, f := range kept {
			if totalBytes <= maxBytes {
				break
			}
			if err := os.Remove(f.path); err == nil {
				deleted++
				freedBytes += f.size
				totalBytes -= f.size
			}
		}
	}
	return deleted, freedBytes
}

func registerAdminSystem(e *echo.Echo, cfg *config.Config, rooms *room.RemoteRpcRoomManager) {
	readAuth := selfMiddleware.Auth(cfg)
	requirePassword := requireSettingsPassword(cfg)

	e.GET(systemHealthRoute, func(c echo.Context) error {
		files, recBytes := scanDirFiles(recordingsDir)
		keepDays, maxMB := recordingRetentionLimits()
		activeRooms := 0
		if rooms != nil {
			if list, err := rooms.GetRooms(c.Request().Context()); err == nil {
				activeRooms = len(list)
			}
		}
		c.Response().Header().Set("Cache-Control", "no-store")
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"uptimeSec":          int64(time.Since(serverStartedAt).Seconds()),
			"reportsDbBytes":     fileSizeBytes(reportsFile),
			"recordingsBytes":    recBytes,
			"recordingsCount":    len(files),
			"activeRooms":        activeRooms,
			"recordingsKeepDays": keepDays,
			"recordingsMaxMb":    maxMB,
		}))
	}, readAuth)

	e.POST(recordingsPruneRoute, func(c echo.Context) error {
		keepDays, maxMB := recordingRetentionLimits()
		if keepDays == 0 && maxMB == 0 {
			keepDays = 30
		}
		deleted, freed := pruneRecordings(recordingsDir, keepDays, maxMB, time.Now())
		return c.JSON(http.StatusOK, common.NewSuccessResponse(map[string]any{
			"deleted":    deleted,
			"freedBytes": freed,
			"keepDays":   keepDays,
			"maxMb":      maxMB,
		}))
	}, requirePassword, readAuth)
}
