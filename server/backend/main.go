package main

import (
	"embed"
	"log"
	"net/http"
	"strings"

	"github.com/HuolalaTech/page-spy-api/config"
	"github.com/HuolalaTech/page-spy-api/container"
	"github.com/HuolalaTech/page-spy-api/room"
	"github.com/HuolalaTech/page-spy-api/rpc"
	"github.com/HuolalaTech/page-spy-api/serve"
	"github.com/labstack/echo/v4"
)

//go:embed dist/*
var publicContent embed.FS

func main() {
	container := container.Container()
	err := container.Provide(func() *config.StaticConfig {
		return &config.StaticConfig{
			DirName: "dist",
			Files:   publicContent,
		}
	})

	if err != nil {
		log.Fatal(err)
	}

	err = startWithFreePort(func() error { return container.Invoke(setupServer) }, startRetryWait)
	if err != nil {
		log.Fatal(err)
	}

	serve.Run()
}

// setupServer adds the LogSpy middleware and routes to the upstream server.
func setupServer(e *echo.Echo, cfg *config.Config, rooms *room.RemoteRpcRoomManager, rpcs *rpc.RpcManager) {
	store := newSettingsStore(settingsFile, settingsHistoryFile, privacyPolicyFile)
	store.hub = roomHub{rooms, rpcs}
	ingest := loadIngestAuth()
	trust := loadProxyTrust()
	webhooks := newWebhookManager(webhooksFile)
	webhooks.start()
	symbols := newSymbolStore(symbolsDir)
	rbac := newRBACStore(tokensFile, auditFile)
	e.Use(tokenAuth(cfg, rbac))

	e.Use(func(next echo.HandlerFunc) echo.HandlerFunc {
		return func(c echo.Context) error {
			err := next(c)
			req := c.Request()
			if err == nil && req.Method == http.MethodPost &&
				strings.HasSuffix(req.URL.Path, "/api/v1/log/upload") &&
				c.Response().Status >= 200 && c.Response().Status < 300 {
				q := req.URL.Query()
				webhooks.emitRecording(recordingAlert{
					Project: q.Get("project"),
					Title:   q.Get("title"),
					Remark:  q.Get("remark"),
				})
			}
			return err
		}
	})

	registerSettingsWithIngest(e, cfg, store, ingest)
	registerPrivacyPolicyWithStore(e, cfg, store)
	reports := newReportStore(reportsFile, reportKeepDays())
	registerReportsWithDeps(e, cfg, store, reports, ingest, trust, webhooks, symbols)
	registerSentryIngest(e, store, reports, ingest, trust, webhooks, symbols)
	registerWebhooks(e, cfg, webhooks)
	registerSymbols(e, cfg, symbols)
	registerRBAC(e, cfg, rbac)
	registerAdminSystem(e, cfg, rooms)
}
