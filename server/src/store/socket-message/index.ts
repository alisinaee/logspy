/* eslint-disable no-case-declarations */
import { create } from 'zustand';
import { immer } from 'zustand/middleware/immer';
import { CUSTOM_EVENT, SocketStore } from './socket';
import {
  SpyConsole,
  SpySystem,
  SpyPage,
  SpyStorage,
  SpyDatabase,
  SpyClient,
} from '@huolala-tech/page-spy-types';
import { roomSocketUrl } from '@/utils/room-socket';
import { ResolvedNetworkInfo, resolveUrlInfo } from '@/utils';
import { ElementContent } from 'hast';
import { getFixedPageMsg, processMPNetworkMsg } from './utils';
import { isEqual, omit } from 'lodash-es';
import { parseClientInfo, ParsedClientInfo } from '@/utils/brand';
import { StorageType } from '../platform-config';
import type { RequestItem } from '@huolala-tech/page-spy-base';
import { NetworkType } from '@/components/NetworkTable/TypeFilter';
import { PLACEHOLDER_RESPONSE } from '@/utils/constants';
import {
  addTags,
  createBatcher,
  createLogIndex,
  saveLogs,
} from '@/utils/log-queue.js';

/** How often the cache for a reload is written while lines arrive. */
const PERSIST_MS = 5000;
const CACHE_PREFIX = 'logspy-logs:';

type Incoming =
  | { kind: 'console'; data: SpyConsole.DataItem }
  | { kind: 'network'; data: ResolvedNetworkInfo };

interface SocketMessage {
  socket: SocketStore | null;
  clientInfo: ParsedClientInfo | null;
  consoleMsg: SpyConsole.DataItem[];
  /** The `[TAG]`s seen in the console, sorted. */
  consoleTags: string[];
  consoleMsgTypeFilter: string[];
  consoleMsgKeywordFilter: string;
  consoleDisabledTags: string[];
  networkMsg: ResolvedNetworkInfo[];
  networkKeyword: string;
  networkType: NetworkType;
  systemMsg: SpySystem.DataItem[];
  connectMsg: string[];
  pageMsg: {
    html: String;
    tree: ElementContent[] | null;
    location: SpyPage.DataItem['location'] | null;
  };
  storageMsg: Record<StorageType, SpyStorage.GetTypeDataItem['data']>;
  databaseMsg: {
    basicInfo: SpyDatabase.DBInfo[] | null;
    data: SpyDatabase.GetTypeDataItem | null;
  };
  initSocket: (args: Record<string, string>) => void;
  /** Leaves the open device, keeping its cached logs. */
  resetSocket: () => void;
  setConsoleMsgTypeFilter: (typeList: string[]) => void;
  setConsoleMsgKeywordFilter: (keyword: string) => void;
  setConsoleDisabledTags: (tags: string[]) => void;
  setNetworkKeyword: (keyword: string) => void;
  setNetworkType: (type: NetworkType) => void;
  clearRecord: (key: string) => void;
  clearDeviceSession: () => void;
  refresh: (key: string) => void;
}

export const useSocketMessageStore = create<SocketMessage>()(
  immer((set, get) => {
    const logs = createLogIndex(PLACEHOLDER_RESPONSE);
    let cacheKey = '';
    let dirty = false;
    let persistTimer = 0;

    const stopPersist = () => {
      window.clearTimeout(persistTimer);
      persistTimer = 0;
      dirty = false;
    };
    const writeCache = () => {
      if (!cacheKey || !dirty) return;
      stopPersist();
      try {
        const { consoleMsg, networkMsg } = get();
        saveLogs(sessionStorage, cacheKey, consoleMsg, networkMsg);
      } catch (error) {
        /* no storage: the live socket is still the source of new lines */
      }
    };
    // Not a debounce: while lines keep coming that would never write.
    const touchCache = () => {
      if (!cacheKey) return;
      dirty = true;
      if (!persistTimer) {
        persistTimer = window.setTimeout(writeCache, PERSIST_MS);
      }
    };

    const queue = createBatcher((batch: Incoming[]) => {
      const lines: SpyConsole.DataItem[] = [];
      const requests: ResolvedNetworkInfo[] = [];
      batch.forEach((item) => {
        if (item.kind === 'console') lines.push(item.data);
        else requests.push(item.data);
      });
      const state = get();
      const consoleMsg = logs.addConsole(state.consoleMsg, lines);
      // An object, not a draft: immer would walk every line of the list.
      set({
        consoleMsg,
        networkMsg: logs.mergeNetwork(state.networkMsg, requests),
        consoleTags:
          consoleMsg === state.consoleMsg
            ? state.consoleTags
            : addTags(state.consoleTags, lines),
      });
      touchCache();
    });

    const saveNow = () => {
      queue.flush();
      writeCache();
    };
    window.addEventListener('pagehide', saveNow);
    document.addEventListener('visibilitychange', () => {
      if (document.visibilityState === 'hidden') saveNow();
    });

    const restore = () => {
      try {
        const saved = sessionStorage.getItem(cacheKey);
        if (!saved) return;
        const parsed = JSON.parse(saved) as {
          consoleMsg?: SpyConsole.DataItem[];
          networkMsg?: ResolvedNetworkInfo[];
        };
        const { consoleMsg, networkMsg } = get();
        if (!consoleMsg.length && Array.isArray(parsed.consoleMsg)) {
          logs.restoreConsole(parsed.consoleMsg);
          set({
            consoleMsg: parsed.consoleMsg,
            consoleTags: addTags([], parsed.consoleMsg),
          });
        }
        if (!networkMsg.length && Array.isArray(parsed.networkMsg)) {
          logs.restoreNetwork(parsed.networkMsg);
          set({ networkMsg: parsed.networkMsg });
        }
      } catch (error) {
        /* a bad cache must not block the socket */
      }
    };

    return {
      socket: null,
      clientInfo: null,
      consoleMsg: [],
      consoleTags: [],
      consoleMsgTypeFilter: [],
      consoleMsgKeywordFilter: '',
      consoleDisabledTags: [],
      networkMsg: [],
      networkKeyword: '',
      networkType: 'All',
      systemMsg: [],
      connectMsg: [],
      pageMsg: {
        html: '',
        tree: null,
        location: null,
      },
      storageMsg: {
        localStorage: [],
        sessionStorage: [],
        cookie: [],
        mpStorage: [],
        AppStorage: [],
        asyncStorage: [],
      },
      databaseMsg: {
        basicInfo: null,
        data: null,
      },
      initSocket: ({ address, secret }: Record<string, string>) => {
        if (!address) return;
        const roomID = decodeURIComponent(address).split('#')[0] ?? '';
        if (!roomID) return;

        const _socket = get().socket;
        if (_socket) return;

        cacheKey = CACHE_PREFIX + roomID;
        restore();

        const url = roomSocketUrl(roomID, secret);

        const socket = new SocketStore(url);
        set({ socket });
        socket.addListener('client-info', (data: SpyClient.DataItem) => {
          set((state) => {
            state.clientInfo = parseClientInfo(data);
          });
        });
        socket.addListener('console', (data: SpyConsole.DataItem) => {
          queue.push({ kind: 'console', data });
        });
        socket.addListener('system', (data: SpySystem.DataItem) => {
          set((state) => {
            state.systemMsg.push(data);
          });
        });
        socket.addListener('network', (data: RequestItem) => {
          const { name, pathname, getData } = resolveUrlInfo(data.url);

          const newData: ResolvedNetworkInfo = {
            ...data,
            name,
            pathname,
            getData,
          };
          // 小程序 network 信息需要特别处理。
          // 你可能会担心，会不会有 network msg 先于 clientInfo 发送过来导致被遗漏？
          // 不会的，clientInfo 是在 socket 连接建立之后立马送过来的，之后才会 flush 历史数据。
          const browserType = get().clientInfo?.browser.type || '';
          const sdk = get().clientInfo?.sdk || '';
          // uniapp 和 taro 可能会编译成 h5 或 app， 所以即使不是小程序，只要用了这两个 sdk 也要走这个逻辑
          if (
            browserType.startsWith('mp-') ||
            sdk === 'uniapp' ||
            sdk === 'taro'
          ) {
            processMPNetworkMsg(newData);
          }
          queue.push({ kind: 'network', data: newData });
        });
        socket.addListener('connect', (data: string) => {
          set((state) => {
            state.connectMsg.push(data);
          });
        });
        socket.addListener('page', async (data: SpyPage.DataItem) => {
          const { tree, html } = await getFixedPageMsg(
            data.html,
            data.location.href,
          );
          // The device's page can be gone by now.
          if (get().socket !== socket) return;
          set((state) => {
            state.pageMsg = {
              // eslint-disable-next-line no-new-wrappers
              html: new String(html),
              tree,
              location: data.location,
            };
          });
        });
        socket.addListener('storage', (data: SpyStorage.DataItem) => {
          const { type, action } = data;
          switch (action) {
            case 'get':
              set((state) => {
                state.storageMsg[type] = data.data;
              });
              break;
            case 'set':
              if (data.name) {
                set((state) => {
                  const result = omit(data, 'id', 'type', 'action');
                  const cacheData = state.storageMsg[type];

                  const index = cacheData.findIndex(
                    (i) => i.name === result.name,
                  );
                  if (index < 0) {
                    cacheData.push(result);
                    return;
                  }
                  const skipUpdate = isEqual(cacheData[index], result);
                  if (skipUpdate) return;
                  cacheData[index] = result;
                });
              }
              break;
            case 'clear':
              set((state) => {
                state.storageMsg[type] = [];
              });
              break;
            case 'remove':
              set((state) => {
                state.storageMsg[type] = state.storageMsg[type].filter(
                  (i) => i.name !== data.name,
                );
              });
              break;
            default:
              break;
          }
        });
        socket.addListener('database', (data: SpyDatabase.DataItem) => {
          switch (data.action) {
            case 'get':
              set((state) => {
                state.databaseMsg.data = data;
              });
              break;
            case 'basic':
              set((state) => {
                state.databaseMsg.basicInfo = data.result;
              });
              break;
            case 'update':
              const cache = get().databaseMsg.data;
              if (!cache) return;
              const { database, store } = cache;
              if (
                database?.name === data.database &&
                store?.name === data.store
              ) {
                window.dispatchEvent(
                  new CustomEvent(CUSTOM_EVENT.DatabaseStoreUpdated, {
                    detail: {
                      database: data.database,
                      store: data.store,
                    },
                  }),
                );
              }
              break;
            case 'clear':
              set((state) => {
                if (!state.databaseMsg.data) return;
                const { database, store } = state.databaseMsg.data;
                if (
                  database?.name === data.database &&
                  store?.name === data.store
                ) {
                  state.databaseMsg.data = null;
                }
              });
              break;
            case 'drop':
              set((state) => {
                const { basicInfo, data: cache } = state.databaseMsg;
                if (basicInfo) {
                  state.databaseMsg.basicInfo = basicInfo.filter(
                    (i) => i.name !== data.database,
                  );
                }
                if (cache?.database?.name === data.database) {
                  state.databaseMsg.data = null;
                }
              });
              break;
          }
        });
      },
      resetSocket: () => {
        // Keep what has arrived for a reload, then forget the device.
        saveNow();
        stopPersist();
        cacheKey = '';
        get().socket?.close();
        queue.drop();
        set({ socket: null, clientInfo: null, systemMsg: [], connectMsg: [] });
        ['console', 'network', 'page', 'storage'].forEach(get().clearRecord);
      },
      setConsoleMsgTypeFilter: (typeList: string[]) => {
        set({ consoleMsgTypeFilter: typeList });
      },
      setConsoleMsgKeywordFilter(keyword: string) {
        set({ consoleMsgKeywordFilter: keyword });
      },
      setConsoleDisabledTags: (tags: string[]) => {
        set({ consoleDisabledTags: tags });
      },
      setNetworkKeyword(keyword: string) {
        set({ networkKeyword: keyword });
      },
      setNetworkType(type: NetworkType) {
        set({ networkType: type });
      },
      clearRecord: (key: string) => {
        switch (key) {
          case 'console':
            queue.drop((item: Incoming) => item.kind === 'console');
            logs.resetConsole();
            set({ consoleMsg: [], consoleTags: [] });
            touchCache();
            break;
          case 'network':
            queue.drop((item: Incoming) => item.kind === 'network');
            logs.resetNetwork();
            set({ networkMsg: [] });
            touchCache();
            break;
          case 'page':
            set({
              pageMsg: {
                html: '',
                tree: null,
                location: null,
              },
            });
            break;
          case 'storage':
            set({
              storageMsg: {
                localStorage: [],
                sessionStorage: [],
                cookie: [],
                mpStorage: [],
                AppStorage: [],
                asyncStorage: [],
              },
              databaseMsg: {
                basicInfo: null,
                data: null,
              },
            });
            break;
          case 'system':
            set({ systemMsg: [] });
            break;
          default:
            break;
        }
      },
      clearDeviceSession: () => {
        queue.drop();
        stopPersist();
        logs.resetConsole();
        logs.resetNetwork();
        set((state) => {
          state.consoleMsg = [];
          state.consoleTags = [];
          state.networkMsg = [];
          state.systemMsg = [];
          state.connectMsg = [];
          state.pageMsg = {
            html: '',
            tree: null,
            location: null,
          };
          state.storageMsg = {
            localStorage: [],
            sessionStorage: [],
            cookie: [],
            mpStorage: [],
            AppStorage: [],
            asyncStorage: [],
          };
          state.databaseMsg = {
            basicInfo: null,
            data: null,
          };
        });
        try {
          Object.keys(sessionStorage).forEach((key) => {
            if (key.startsWith(CACHE_PREFIX)) sessionStorage.removeItem(key);
          });
        } catch (error) {
          /* ignore */
        }
      },
      refresh: (key: string) => {
        const socket = get().socket;
        if (!socket) return;
        socket.unicastMessage({
          type: 'refresh',
          data: key,
        });
      },
    };
  }),
);
