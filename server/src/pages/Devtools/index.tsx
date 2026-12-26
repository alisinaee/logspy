import copy from 'copy-to-clipboard';
import React, { memo, useEffect, useMemo, useRef, useState } from 'react';
import ConsolePanel from './ConsolePanel';
import NetworkPanel from './NetworkPanel';
import SystemPanel from './SystemPanel';
import { Link, useNavigate, useLocation } from 'react-router-dom';
import PagePanel from './PagePanel';
import RoutePanel from './RoutePanel';
import { OpenedTabView } from './RoutePanel/OpenedTabView';
import { WorkspaceTabBar } from './RoutePanel/WorkspaceTabBar';
import clsx from 'clsx';
import { StoragePanel } from './StoragePanel';
import useSearch from '@/utils/useSearch';
import { useEventListener } from '@/utils/useEventListener';
import { useTranslation } from 'react-i18next';
import { ConnectStatus, ConnectDetail } from './ConnectStatus';
import { useSocketMessageStore } from '@/store/socket-message';
import { useDevtoolsTabsStore } from '@/store/devtools-tabs';
import '@huolala-tech/react-json-view/dist/style.css';
import { CUSTOM_EVENT } from '@/store/socket-message/socket';
import { SpyClient } from '@huolala-tech/page-spy-types';
import { isBrowser, isLogspy } from '@/store/platform-config';
import type { ClientBrowserType } from '@/utils/brand';
import { useShallow } from 'zustand/react/shallow';
import {
  downloadDeviceSession,
  routesFromConsole,
  serializeDeviceSession,
  suggestDeviceLogName,
} from '@/utils/device-session';
import { getSpyRoom } from '@/apis';
import { deviceIdentity } from '@/utils/device-tags';
import { BRAND_NAME } from '@/utils/brand';
import { useRequest } from 'ahooks';
import { confirmLogFileName } from './save-log-dialog';
import { message } from '@/utils/message';
import { DeviceProvider, useDevice } from './device-context';
import { DeviceToolbar } from './DeviceActions';
import { Button } from '@/components/ui/button';
import { PaneResizeHandle, usePaneWidth } from '@/components/panel';
import {
  DropdownMenu,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuSeparator,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';
import { Separator } from '@/components/ui/separator';
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetHeader,
  SheetTitle,
} from '@/components/ui/sheet';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import {
  ChevronLeft,
  Copy,
  Cpu,
  Database,
  Download,
  Globe,
  MonitorSmartphone,
  MoreHorizontal,
  Route,
  MoreVertical,
  Terminal,
  Trash2,
  type LucideIcon,
} from 'lucide-react';

type MenuType =
  | 'Console'
  | 'Network'
  | 'Page'
  | 'Storage'
  | 'System'
  | 'Routing';

const MENU_COMPONENTS: Record<
  MenuType,
  {
    component: React.FC;
    visible?: (params: {
      browser: ClientBrowserType;
      os: SpyClient.OS;
    }) => boolean;
  }
> = {
  Console: {
    component: ConsolePanel,
  },
  Network: {
    component: NetworkPanel,
  },
  Page: {
    component: PagePanel,
    visible: ({ browser }) => {
      return isBrowser(browser);
    },
  },
  Storage: {
    component: StoragePanel,
  },
  System: {
    component: SystemPanel,
    visible: ({ browser }) => {
      return isBrowser(browser) || isLogspy(browser);
    },
  },
  Routing: {
    component: RoutePanel,
  },
};

const useDevtoolsBadge = (active: MenuType) => {
  const [badge, setBadge] = useState<Record<MenuType, boolean>>({
    Console: false,
    Network: false,
    Page: false,
    Storage: false,
    System: false,
    Routing: false,
  });

  // Fires for every message: an unchanged badge must not render the page again.
  useEventListener(CUSTOM_EVENT.NewMessageComing, (evt) => {
    const { detail } = evt as CustomEvent<string>;
    const type = `${detail[0].toUpperCase()}${detail.slice(1)}` as MenuType;
    if (type !== active) {
      setBadge((prev) => (prev[type] ? prev : { ...prev, [type]: true }));
    }
  });

  useEffect(() => {
    setBadge((prev) => ({
      ...prev,
      [active]: false,
    }));
  }, [active]);

  return badge;
};

const useVisibleMenus = () => {
  const clientInfo = useSocketMessageStore(
    useShallow((state) => state.clientInfo),
  );
  return useMemo(() => {
    if (!clientInfo) return Object.keys(MENU_COMPONENTS) as MenuType[];
    return (Object.keys(MENU_COMPONENTS) as MenuType[]).filter((key) => {
      const item = MENU_COMPONENTS[key];
      return (
        !item.visible ||
        item.visible({
          browser: clientInfo.browser.type,
          os: clientInfo.os.type,
        })
      );
    });
  }, [clientInfo]);
};

const MENU_ICONS: Record<MenuType, LucideIcon> = {
  Console: Terminal,
  Network: Globe,
  Storage: Database,
  System: Cpu,
  Page: MonitorSmartphone,
  Routing: Route,
};
const TAB_MENUS: MenuType[] = [
  'Console',
  'Network',
  'Storage',
  'System',
  'Routing',
];

const UnreadDot = ({
  label,
  className,
}: {
  label: string;
  className?: string;
}) => (
  <>
    <span
      className={clsx('size-2 shrink-0 rounded-full bg-destructive', className)}
      aria-hidden
    />
    <span className="sr-only">{label}</span>
  </>
);

interface MenuProps {
  active: MenuType;
  badge: Record<MenuType, boolean>;
  menus: MenuType[];
  onSelect: (key: MenuType) => void;
}

const SideNav = memo(({ active, badge, menus, onSelect }: MenuProps) => {
  const { t } = useTranslation('translation', { keyPrefix: 'devtool' });
  const frameRef = useRef<HTMLDivElement>(null);
  const pane = usePaneWidth({
    storageKey: 'sidebar',
    fallback: 208,
    min: 168,
    max: 360,
    reserve: 480,
    frameRef,
  });
  return (
    <div
      ref={frameRef}
      style={{ width: pane.width }}
      className="relative hidden shrink-0 md:block"
    >
      <nav className="flex h-full flex-col gap-1 border-r border-border bg-card p-2">
        {menus.map((key) => {
          const Icon = MENU_ICONS[key];
          const isActive = active === key;
          return (
            <button
              key={key}
              type="button"
              aria-current={isActive ? 'page' : undefined}
              className={clsx(
                'relative flex h-10 w-full items-center gap-3 rounded-lg px-3 text-left text-sm outline-none focus-visible:ring-3 focus-visible:ring-ring/50',
                isActive
                  ? 'bg-muted font-medium text-foreground'
                  : 'text-muted-foreground hover:bg-muted/50 hover:text-foreground',
              )}
              onClick={() => onSelect(key)}
            >
              {isActive && (
                <span className="absolute inset-y-1 left-0 w-0.5 rounded-full bg-primary" />
              )}
              <Icon className="size-4 shrink-0" />
              <span className="flex-1 truncate">{t(`menu.${key}`)}</span>
              {badge[key] && <UnreadDot label={t('new-activity')} />}
            </button>
          );
        })}
      </nav>
      <PaneResizeHandle
        label={t('resize-sidebar', { defaultValue: 'Resize sidebar' })!}
        edge="end"
        value={pane.width}
        min={pane.min}
        max={pane.max}
        onChange={pane.setWidth}
        onReset={pane.reset}
      />
    </div>
  );
});

const tabClass = (isActive: boolean) =>
  clsx(
    'relative flex min-h-[44px] flex-1 flex-col items-center justify-center gap-1 text-xs outline-none focus-visible:ring-3 focus-visible:ring-ring/50',
    isActive ? 'text-primary-text' : 'text-muted-foreground',
  );

const TabBar = memo(({ active, badge, menus, onSelect }: MenuProps) => {
  const { t } = useTranslation('translation', { keyPrefix: 'devtool' });
  const tabs = menus.filter((key) => TAB_MENUS.includes(key));
  const more = menus.filter((key) => !TAB_MENUS.includes(key));
  const moreActive = more.includes(active);
  const moreBadge = more.some((key) => badge[key]);

  return (
    <nav className="flex h-[calc(3.5rem+env(safe-area-inset-bottom))] shrink-0 border-t border-border bg-card pb-[env(safe-area-inset-bottom)] md:hidden">
      {tabs.map((key) => {
        const Icon = MENU_ICONS[key];
        const isActive = active === key;
        return (
          <button
            key={key}
            type="button"
            aria-current={isActive ? 'page' : undefined}
            className={tabClass(isActive)}
            onClick={() => onSelect(key)}
          >
            {isActive && (
              <span className="absolute inset-x-3 top-0 h-0.5 bg-primary" />
            )}
            <span className="relative">
              <Icon className="size-5" />
              {badge[key] && (
                <UnreadDot
                  label={t('new-activity')}
                  className="absolute -right-1 -top-1"
                />
              )}
            </span>
            <span>{t(`menu.${key}`)}</span>
          </button>
        );
      })}
      {more.length > 0 && (
        <DropdownMenu>
          <DropdownMenuTrigger
            className={tabClass(moreActive)}
            aria-label={String(t('more'))}
          >
            {moreActive && (
              <span className="absolute inset-x-3 top-0 h-0.5 bg-primary" />
            )}
            <span className="relative">
              <MoreHorizontal className="size-5" />
              {moreBadge && (
                <UnreadDot
                  label={t('new-activity')}
                  className="absolute -right-1 -top-1"
                />
              )}
            </span>
            <span>{t('more')}</span>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end" side="top" className="min-w-40">
            {more.map((key) => {
              const Icon = MENU_ICONS[key];
              return (
                <DropdownMenuItem
                  key={key}
                  className="min-h-[44px] gap-3 px-3 text-sm"
                  onClick={() => onSelect(key)}
                >
                  <Icon />
                  <span className="flex-1">{t(`menu.${key}`)}</span>
                  {badge[key] && <UnreadDot label={t('new-activity')} />}
                </DropdownMenuItem>
              );
            })}
          </DropdownMenuContent>
        </DropdownMenu>
      )}
    </nav>
  );
});

const useIsDesktop = (query = '(min-width: 768px)') => {
  const [desktop, setDesktop] = useState(
    () => window.matchMedia(query).matches,
  );
  useEffect(() => {
    const mql = window.matchMedia(query);
    const listener = (e: MediaQueryListEvent) => setDesktop(e.matches);
    mql.addEventListener('change', listener);
    return () => mql.removeEventListener('change', listener);
  }, [query]);
  return desktop;
};

/** The open device's app and user, which only the room list knows. */
const useDeviceIdentity = (address: string) => {
  const [identity, setIdentity] = useState({ address: '', app: '', user: '' });
  useRequest(() => getSpyRoom(''), {
    ready: !!address,
    pollingInterval: 10000,
    pollingWhenHidden: false,
    refreshDeps: [address],
    onSuccess: (res) => {
      const room = res.data?.find((item) => item.address === address);
      // Keep what was known once the device has left the list.
      if (room) setIdentity({ address, ...deviceIdentity(room.tags) });
    },
    onError: () => undefined,
  });
  return identity.address === address ? identity : { app: '', user: '' };
};

const TopBar = memo(() => {
  const { t } = useTranslation('translation', { keyPrefix: 'devtool' });
  const { address = '' } = useSearch();
  const clientInfo = useSocketMessageStore(
    useShallow((state) => state.clientInfo),
  );
  const socket = useSocketMessageStore((state) => state.socket);
  const clearDeviceSession = useSocketMessageStore(
    (state) => state.clearDeviceSession,
  );
  const [clearConfirmOpen, setClearConfirmOpen] = useState(false);
  const [infoOpen, setInfoOpen] = useState(false);
  const isDesktop = useIsDesktop();
  // The device controls need this much room next to the header's buttons.
  const isWide = useIsDesktop('(min-width: 1024px)');
  // On a phone the device state takes their place; both stay in the menu.
  const compact = !!useDevice() && !isDesktop;
  const deviceId = address.split('#')[0];
  const shortId = deviceId.slice(0, 4);
  const { app, user } = useDeviceIdentity(deviceId);

  // Two devices in two tabs must be told apart.
  const tabName = [app || shortId, user].filter(Boolean).join(' · ');
  useEffect(() => {
    const before = document.title;
    document.title = `${tabName} · ${BRAND_NAME}`;
    return () => {
      document.title = before;
    };
  }, [tabName]);

  const copyAllLogs = () => {
    try {
      const copied = copy(serializeDeviceSession(address));
      if (copied) {
        message.success(t('copy-all-success'));
      } else {
        message.error(t('copy-all-error'));
      }
    } catch (error) {
      console.error('Failed to copy device session', error);
      message.error(t('copy-all-error'));
    }
  };

  const downloadAllLogs = async () => {
    try {
      const fileName = await confirmLogFileName(
        suggestDeviceLogName(address, 'all'),
      );
      if (!fileName) return;
      await downloadDeviceSession(address, fileName);
      message.success(t('download-success'));
    } catch (error) {
      console.error('Failed to download device session', error);
      message.error(t('export-error'));
    }
  };

  const clearPanelLogs = () => {
    clearDeviceSession();
    useDevtoolsTabsStore.getState().reset();
    socket?.unicastMessage({
      type: 'debug',
      data: 'console.clear()',
    });
    setClearConfirmOpen(false);
    message.success(t('clear-success'));
  };

  const os = clientInfo?.os;
  const browser = clientInfo?.browser;

  return (
    <>
      <header className="flex h-12 shrink-0 items-center gap-2 border-b border-border bg-background px-2">
        <Button
          variant="ghost"
          size="icon-touch"
          className="md:size-9"
          aria-label={String(t('back'))}
          nativeButton={false}
          render={<Link to="/room-list" />}
        >
          <ChevronLeft />
        </Button>

        <button
          type="button"
          className="min-h-11 min-w-0 flex-1 rounded-lg px-1 text-left outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
          onClick={() => setInfoOpen(true)}
          aria-label={`${tabName}, ${t('device-info')}`}
          title={address}
        >
          <div
            dir="auto"
            className={clsx(
              'truncate text-sm font-semibold',
              !app && 'font-mono',
            )}
          >
            {app || shortId}
          </div>
          <div className="truncate text-xs text-muted-foreground">
            {[
              user,
              os && browser
                ? `${os.name}${os.version ? ' ' + os.version : ''} · ${
                    browser.name
                  } ${browser.version}`
                : '',
            ]
              .filter(Boolean)
              .join(' · ')}
            {app && <span className="ml-1.5 font-mono">{shortId}</span>}
            {'\u00a0'}
          </div>
        </button>

        {isWide && <DeviceToolbar />}

        <ConnectStatus />

        {!compact && (
          <>
            <Button
              variant="ghost"
              size="icon-touch"
              className="md:size-9"
              title={String(t('download'))}
              aria-label={String(t('download'))}
              onClick={() => {
                void downloadAllLogs();
              }}
            >
              <Download />
            </Button>
            <Button
              variant="ghost"
              size="icon-touch"
              className="md:size-9"
              title={String(t('clear-panel-logs'))}
              aria-label={String(t('clear-panel-logs'))}
              onClick={() => setClearConfirmOpen(true)}
            >
              <Trash2 />
            </Button>
          </>
        )}

        <DropdownMenu>
          <DropdownMenuTrigger
            render={
              <Button
                variant="ghost"
                size="icon-touch"
                className="md:size-9"
                aria-label={String(t('more-actions'))}
              />
            }
          >
            <MoreVertical />
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end" className="w-auto min-w-48 max-w-72">
            <DropdownMenuItem
              className="min-h-[44px] gap-3 px-3 md:min-h-8"
              onClick={copyAllLogs}
            >
              <Copy />
              {t('copy-all')}
            </DropdownMenuItem>
            <DropdownMenuItem
              className="min-h-[44px] gap-3 px-3 md:min-h-8"
              onClick={downloadAllLogs}
            >
              <Download />
              {t('download')}
            </DropdownMenuItem>
            <DropdownMenuSeparator />
            <DropdownMenuItem
              variant="destructive"
              className="min-h-[44px] gap-3 px-3 md:min-h-8"
              onClick={() => setClearConfirmOpen(true)}
            >
              <Trash2 />
              {t('clear-panel-logs')}
            </DropdownMenuItem>
          </DropdownMenuContent>
        </DropdownMenu>

        <Sheet open={infoOpen} onOpenChange={setInfoOpen}>
          <SheetContent
            side={isDesktop ? 'right' : 'bottom'}
            className="max-h-[85dvh] overflow-y-auto p-4"
          >
            <SheetHeader className="p-0">
              <SheetTitle className="text-base font-semibold">
                {t('device-info')}
              </SheetTitle>
              <SheetDescription className="sr-only">
                {t('device')}
              </SheetDescription>
            </SheetHeader>

            <div className="flex flex-col gap-4 pb-[env(safe-area-inset-bottom)]">
              <div className="flex items-center gap-4">
                {os && (
                  <div className="flex min-w-0 items-center gap-2">
                    <img
                      className="size-8 shrink-0"
                      src={os.logo}
                      alt={`${t('system')}: ${os.name}`}
                    />
                    <div className="min-w-0 text-sm">
                      <div className="truncate font-medium">{os.name}</div>
                      {os.version ? (
                        <div className="truncate text-xs text-muted-foreground">
                          {os.version}
                        </div>
                      ) : null}
                    </div>
                  </div>
                )}
                {browser && (
                  <div className="flex min-w-0 items-center gap-2">
                    <img
                      className="size-8 shrink-0"
                      src={browser.logo}
                      alt={`${t('platform')}: ${browser.name}`}
                    />
                    <div className="min-w-0 text-sm">
                      <div className="truncate font-medium">{browser.name}</div>
                      <div className="truncate text-xs text-muted-foreground">
                        {browser.version}
                      </div>
                    </div>
                  </div>
                )}
              </div>

              {[
                [t('app'), app],
                [t('user'), user],
              ].map(
                ([label, value]) =>
                  value && (
                    <div key={label}>
                      <div className="text-xs font-medium text-muted-foreground">
                        {label}
                      </div>
                      <div dir="auto" className="break-words text-sm">
                        {value}
                      </div>
                    </div>
                  ),
              )}

              <div className="flex items-center gap-2">
                <div className="min-w-0 flex-1">
                  <div className="text-xs font-medium text-muted-foreground">
                    {t('device-id')}
                  </div>
                  <div className="break-words font-mono text-sm">{address}</div>
                </div>
                <Button
                  variant="ghost"
                  size="icon-touch"
                  className="md:size-9"
                  title={String(t('copy-id'))}
                  aria-label={String(t('copy-id'))}
                  onClick={() => {
                    if (copy(address)) message.success(t('id-copied'));
                  }}
                >
                  <Copy />
                </Button>
              </div>

              {clientInfo && (
                <div>
                  <div className="text-xs font-medium text-muted-foreground">
                    SDK
                  </div>
                  <div className="text-sm">
                    {[clientInfo.sdk, clientInfo.framework]
                      .filter(Boolean)
                      .join(' · ')}
                  </div>
                  {clientInfo.plugins.length > 0 && (
                    <div className="break-words text-xs text-muted-foreground">
                      {clientInfo.plugins.join(', ')}
                    </div>
                  )}
                </div>
              )}

              <div>
                <div className="mb-2 text-xs font-medium text-muted-foreground">
                  {t('connection')}
                </div>
                <ConnectDetail />
              </div>

              <Separator />

              <div className="flex flex-col gap-2">
                <Button
                  variant="outline"
                  size="touch"
                  className="w-full md:h-9 md:text-sm"
                  onClick={copyAllLogs}
                >
                  <Copy />
                  {t('copy-all')}
                </Button>
                <Button
                  variant="outline"
                  size="touch"
                  className="w-full md:h-9 md:text-sm"
                  onClick={downloadAllLogs}
                >
                  <Download />
                  {t('download')}
                </Button>
                <Button
                  variant="destructive"
                  size="touch"
                  className="w-full md:h-9 md:text-sm"
                  onClick={() => setClearConfirmOpen(true)}
                >
                  <Trash2 />
                  {t('clear-panel-logs')}
                </Button>
              </div>
            </div>
          </SheetContent>
        </Sheet>

        <Dialog open={clearConfirmOpen} onOpenChange={setClearConfirmOpen}>
          <DialogContent className="max-w-xs">
            <DialogHeader>
              <DialogTitle>{t('clear-confirm-title')}</DialogTitle>
              <DialogDescription>
                {t('clear-confirm-description')}
              </DialogDescription>
            </DialogHeader>
            <DialogFooter className="flex gap-2">
              <Button
                variant="outline"
                size="touch"
                className="md:h-9 md:text-sm"
                onClick={() => setClearConfirmOpen(false)}
              >
                Cancel
              </Button>
              <Button
                variant="destructive"
                size="touch"
                className="md:h-9 md:text-sm"
                onClick={clearPanelLogs}
              >
                Clear
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      </header>
      {!isWide && <DeviceToolbar row />}
    </>
  );
});

export default function Devtools() {
  const { t } = useTranslation('translation', { keyPrefix: 'devtool' });
  const { hash = '#Console' } = useLocation();
  const { address = '', secret = '' } = useSearch();
  const navigate = useNavigate();
  const { search } = useLocation();

  const {
    tabs,
    activeTabId,
    openTab,
    focusTab,
    closeTab,
    closeAllTabs,
    setTabSubTab,
    requestReveal,
    reset: resetTabs,
  } = useDevtoolsTabsStore(
    useShallow((state) => ({
      tabs: state.tabs,
      activeTabId: state.activeTabId,
      openTab: state.openTab,
      focusTab: state.focusTab,
      closeTab: state.closeTab,
      closeAllTabs: state.closeAllTabs,
      setTabSubTab: state.setTabSubTab,
      requestReveal: state.requestReveal,
      reset: state.reset,
    })),
  );

  // Messages are read here only for an open tab, so a busy device does not
  // redraw the whole page with every log line.
  const [initSocket, resetSocket, consoleMsg, networkMsg] =
    useSocketMessageStore(
      useShallow((state) => [
        state.initSocket,
        state.resetSocket,
        activeTabId ? state.consoleMsg : null,
        activeTabId ? state.networkMsg : null,
      ]),
    );

  // Connected only while this page shows this device. A framed panel can open
  // another one in place.
  useEffect(() => {
    initSocket({ address, secret });
    resetTabs();
    return () => {
      resetSocket();
      resetTabs();
    };
  }, [address, initSocket, resetSocket, resetTabs, secret]);

  const hashKey = useMemo<MenuType>(() => {
    const value = hash.slice(1);
    if (!(value in MENU_COMPONENTS)) {
      return 'Console';
    }
    return value as MenuType;
  }, [hash]);

  const activeDynamicTab = useMemo(
    () =>
      activeTabId ? tabs.find((tab) => tab.id === activeTabId) || null : null,
    [tabs, activeTabId],
  );

  const routeNodes = useMemo(
    () => (activeDynamicTab ? routesFromConsole(consoleMsg ?? []) : []),
    [activeDynamicTab, consoleMsg],
  );

  const badge = useDevtoolsBadge(hashKey);
  const visibleMenus = useVisibleMenus();
  const ActiveContent = useMemo(() => {
    const content = MENU_COMPONENTS[hashKey];
    return content.component || ConsolePanel;
  }, [hashKey]);

  if (!address) {
    message.error('Error url params!');
    return null;
  }

  const onSelect = (key: MenuType) => {
    focusTab(null);
    navigate({ search, hash: key });
  };

  const revealOnMap = (nodeId: string) => {
    focusTab(null);
    navigate({ search, hash: 'Routing' });
    requestReveal(nodeId);
  };

  return (
    <DeviceProvider address={address.split('#')[0]} secret={secret}>
      <div className="flex h-full flex-col overflow-hidden bg-background">
        <TopBar />
        <div className="flex min-h-0 flex-1">
          <SideNav
            active={hashKey}
            badge={badge}
            menus={visibleMenus}
            onSelect={onSelect}
          />
          <div className="flex min-h-0 min-w-0 flex-1 flex-col overflow-hidden">
            {tabs.length > 0 && (
              <WorkspaceTabBar
                tabs={tabs}
                activeTabId={activeTabId}
                baseTab={{
                  label: t(`menu.${hashKey}`),
                  active: activeDynamicTab == null,
                  onSelect: () => focusTab(null),
                }}
                secondaryBaseTab={
                  hashKey !== 'Routing'
                    ? {
                        label: t('menu.Routing'),
                        active: false,
                        onSelect: () => onSelect('Routing'),
                      }
                    : undefined
                }
                onFocusTab={focusTab}
                onCloseTab={closeTab}
                onCloseAll={closeAllTabs}
              />
            )}
            <main className="min-h-0 min-w-0 flex-1 overflow-hidden [&>div]:h-full">
              {activeDynamicTab ? (
                <OpenedTabView
                  tab={activeDynamicTab}
                  nodes={routeNodes}
                  console={consoleMsg ?? []}
                  network={networkMsg ?? []}
                  deviceId={address}
                  onSubTabChange={(subTab) =>
                    setTabSubTab(activeDynamicTab.id, subTab)
                  }
                  onRevealOnMap={revealOnMap}
                  onBackToMap={() => {
                    focusTab(null);
                    navigate({ search, hash: 'Routing' });
                  }}
                  onOpenRouteTab={(node) =>
                    openTab({
                      kind: 'route',
                      refId: node.id,
                      title: node.name || node.address || 'Page',
                      subtitle: node.address || node.kind,
                      nodeKey: node.address || node.name,
                    })
                  }
                />
              ) : (
                <ActiveContent />
              )}
            </main>
          </div>
        </div>
        <TabBar
          active={hashKey}
          badge={badge}
          menus={visibleMenus}
          onSelect={onSelect}
        />
      </div>
    </DeviceProvider>
  );
}
