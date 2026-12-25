package main

import (
	"embed"
	"log"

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

	err = container.Invoke(func(e *echo.Echo, cfg *config.Config, rooms *room.RemoteRpcRoomManager, rpcs *rpc.RpcManager) {
		store := newSettingsStore(settingsFile, settingsHistoryFile, privacyPolicyFile)
		store.hub = roomHub{rooms, rpcs}
		registerSettings(e, cfg, store)
		registerPrivacyPolicyWithStore(e, cfg, store)
		registerReports(e, cfg, store, newReportStore(reportsFile, reportKeepDays()))
	})
	if err != nil {
		log.Fatal(err)
	}

	serve.Run()
}
