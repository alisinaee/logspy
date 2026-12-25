package main

// After the settings change, devices that are connected are told to read them
// again. The message goes into their rooms as an ordinary broadcast, which older
// clients ignore.

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"reflect"
	"time"

	apievent "github.com/HuolalaTech/page-spy-api/api/event"
	apiroom "github.com/HuolalaTech/page-spy-api/api/room"
	"github.com/HuolalaTech/page-spy-api/event"
	"github.com/HuolalaTech/page-spy-api/room"
	"github.com/HuolalaTech/page-spy-api/rpc"
)

const (
	broadcastListTimeout = 5 * time.Second
	broadcastSendTimeout = 2 * time.Second
)

// settingsHub is what a broadcast needs from the room server.
type settingsHub interface {
	Rooms(ctx context.Context) ([]*apiroom.Info, error)
	Send(ctx context.Context, to *apiroom.Info, data json.RawMessage) error
}

type roomHub struct {
	manager *room.RemoteRpcRoomManager
	rpcs    *rpc.RpcManager
}

func (h roomHub) Rooms(ctx context.Context) ([]*apiroom.Info, error) {
	rooms, err := h.manager.GetRooms(ctx)
	if err != nil {
		return nil, err
	}
	infos := make([]*apiroom.Info, 0, len(rooms))
	for _, r := range rooms {
		infos = append(infos, r.GetInfo())
	}
	return infos, nil
}

// Send hands the frame to the machine that owns the room. The rooms returned by
// Rooms are copies that cannot send by themselves, and joining one would show up
// in it as a new member.
func (h roomHub) Send(ctx context.Context, to *apiroom.Info, data json.RawMessage) error {
	client := h.rpcs.GetRpcByAddress(to.Address)
	if client == nil {
		return errors.New("no server owns the room")
	}
	from := h.manager.CreateConnection()
	message := apiroom.NewBroadcastMessage(data, from)
	content, err := json.Marshal(message.Content)
	if err != nil {
		return err
	}
	request := event.NewRpcEventEmitterRequest()
	request.Address = to.Address
	request.Package = &apievent.Package{
		From:       from.Address,
		CreatedAt:  message.CreatedAt,
		RoutingKey: message.Type,
		Content:    content,
	}
	return client.Call(ctx, "RpcEventEmitter.Emit", request, event.NewRpcEventEmitterResponse())
}

// changedProjects names the projects whose devices get different settings. Nil
// means every room: the global settings changed, or nothing did and only the
// version moved.
func changedProjects(before, after settingsDocument) map[string]bool {
	if !reflect.DeepEqual(before.Settings, after.Settings) {
		return nil
	}
	changed := map[string]bool{}
	for _, projects := range []map[string]RemoteSettingsData{before.Projects, after.Projects} {
		for name := range projects {
			old, had := before.Projects[name]
			now, has := after.Projects[name]
			if had != has || !reflect.DeepEqual(old, now) {
				changed[name] = true
			}
		}
	}
	if len(changed) == 0 {
		return nil
	}
	return changed
}

// broadcastSettings returns at once: a slow or broken room must not fail or hold
// back the save that has already happened.
func broadcastSettings(hub settingsHub, version int, only map[string]bool) {
	if hub == nil {
		return
	}
	guard := func(what string, run func() error) {
		defer func() {
			if r := recover(); r != nil {
				log.Printf("settings broadcast: %s: %v", what, r)
			}
		}()
		if err := run(); err != nil {
			log.Printf("settings broadcast: %s: %v", what, err)
		}
	}
	data := json.RawMessage(fmt.Sprintf(`{"type":"settings","data":{"version":%d}}`, version))
	go guard("rooms", func() error {
		ctx, cancel := context.WithTimeout(context.Background(), broadcastListTimeout)
		defer cancel()
		rooms, err := hub.Rooms(ctx)
		if err != nil {
			return err
		}
		for _, info := range rooms {
			if info == nil || info.Address == nil || (only != nil && !only[info.Group]) {
				continue
			}
			guard(info.Address.ID, func() error {
				ctx, cancel := context.WithTimeout(context.Background(), broadcastSendTimeout)
				defer cancel()
				return hub.Send(ctx, info, data)
			})
		}
		return nil
	})
}
