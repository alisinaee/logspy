import { useState } from 'react';
import {
  Activity,
  ChevronRight,
  CircleDot,
  FileText,
  Info,
  Link2,
  Search,
  Settings,
  Smartphone,
  Upload,
  Zap,
} from 'lucide-react';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { VIEWER_TABS } from '../Settings/settings-model';

type PreviewMode = 'app' | 'sheet' | 'viewer';

const TAB_DEFAULT_LABEL: Record<
  string,
  { overrideKey: string; label: string }
> = {
  console: { overrideKey: 'tabConsole', label: 'Console' },
  network: { overrideKey: 'tabNetwork', label: 'Network' },
  routes: { overrideKey: 'tabRoutes', label: 'Routes' },
  errors: { overrideKey: 'tabErrors', label: 'Errors' },
  storage: { overrideKey: 'tabStorage', label: 'Storage' },
  system: { overrideKey: 'tabSystem', label: 'System' },
};

const ALIGNMENT_CLASS: Record<string, string> = {
  'right-top': 'top-10 right-3',
  'right-center': 'top-1/2 right-3 -translate-y-1/2',
  'right-bottom': 'bottom-8 right-3',
  'left-top': 'top-10 left-3',
  'left-center': 'top-1/2 left-3 -translate-y-1/2',
  'left-bottom': 'bottom-8 left-3',
};

function formatPreviewTime(timeZone: string | null): string {
  const sample = new Date('2026-04-12T14:25:09Z');
  if (!timeZone || timeZone.toLowerCase() === 'local') {
    return sample.toTimeString().slice(0, 8);
  }
  if (timeZone.toLowerCase() === 'utc') {
    return '14:25:09 UTC';
  }
  const match = timeZone.match(/^UTC([+-])(\d{1,2})(?::(\d{2}))?$/i);
  if (!match) return sample.toTimeString().slice(0, 8);
  const sign = match[1] === '-' ? -1 : 1;
  const offsetMin = sign * (Number(match[2]) * 60 + Number(match[3] || 0));
  const shifted = new Date(sample.getTime() + offsetMin * 60000);
  const hh = String(shifted.getUTCHours()).padStart(2, '0');
  const mm = String(shifted.getUTCMinutes()).padStart(2, '0');
  const ss = String(shifted.getUTCSeconds()).padStart(2, '0');
  return `${hh}:${mm}:${ss}`;
}

function derivePreviewTheme(settings: I.RemoteSettingsData) {
  const preset = settings.theme.preset || 'dark';
  const isLight = preset === 'light';
  const accent =
    settings.theme.accent && /^#[0-9A-Fa-f]{6}$/.test(settings.theme.accent)
      ? settings.theme.accent
      : '#7C3AED';
  const colors: Record<string, string> =
    (settings.theme as { colors?: Record<string, string> }).colors ?? {};
  const color = (key: string, fallback: string) =>
    /^#[0-9A-Fa-f]{6}$/.test(colors[key] ?? '') ? colors[key] : fallback;
  const primary = color('accent', accent);
  return {
    preset,
    isLight,
    accent: primary,
    accentText: color('accentText', primary),
    onAccent: color('accentForeground', '#ffffff'),
    success: color('success', '#22c55e'),
    warning: color('warning', '#f59e0b'),
    destructive: color('destructive', '#ef4444'),
    info: color('info', '#3b82f6'),
    popoverBg: color('popover', isLight ? '#ffffff' : '#181e29'),
    mutedBg: color('muted', isLight ? '#eef0f5' : '#222a39'),
    radius: settings.theme.radius ?? 10,
    cardBg: color('card', isLight ? '#ffffff' : '#181e29'),
    mutedText: color('mutedForeground', isLight ? '#4b5563' : '#9aa3b2'),
    borderCol: color('border', isLight ? '#e5e7eb' : '#2a3344'),
    surfaceStyle: {
      fontFamily: settings.theme.fontFamily || undefined,
      backgroundColor: color(
        'background',
        isLight ? '#f6f7fb' : preset === 'app' ? '#131824' : '#0f1219',
      ),
      color: color('foreground', isLight ? '#111827' : '#e7e9ee'),
      borderColor: isLight ? '#d1d5db' : '#334155',
    } as React.CSSProperties,
    monoFont: settings.theme.monoFontFamily || undefined,
    dir: (settings.strings.textDirection === 'rtl' ? 'rtl' : 'ltr') as
      | 'rtl'
      | 'ltr',
  };
}

function buildSheetItems(
  settings: I.RemoteSettingsData,
  override: (key: string, fallback: string) => string,
  term: (key: string, fallback: string) => string,
) {
  const hidden = new Set(settings.ui.hiddenMenuItems || []);
  return [
    {
      id: 'tracking',
      icon: Activity,
      label: override('trackDevice', 'Track this device'),
      meta: settings.tracking.mode === 'on-demand' ? 'On-demand' : 'Always on',
    },
    {
      id: 'recording',
      icon: CircleDot,
      label: override('startRecording', 'Start recording'),
      meta: settings.tracking.remoteControl === false ? 'Local only' : 'Ready',
    },
    {
      id: 'status',
      icon: Smartphone,
      label: 'Connection status',
      meta: 'Online · v1',
    },
    {
      id: 'details',
      icon: Info,
      label: `${term('Device', 'Device')} details`,
      meta: settings.tracking.timeZone || 'local',
    },
    {
      id: 'debugLink',
      icon: Link2,
      label: override('copyDebugLink', 'Copy debug link'),
      meta: '',
    },
    {
      id: 'keepLogs',
      icon: FileText,
      label: override('keepLogs', 'Keep logs on this device'),
      meta: settings.tracking.keepLastRun ? 'Keep last run' : 'Off',
    },
    {
      id: 'viewLogs',
      icon: Search,
      label: override('viewLogs', 'View logs'),
      meta: '',
    },
    {
      id: 'settings',
      icon: Settings,
      label: override('settings', 'Settings'),
      meta: '',
    },
    {
      id: 'upload',
      icon: Upload,
      label: override('uploadLogs', 'Upload logs'),
      meta: '',
    },
    {
      id: 'actions',
      icon: Zap,
      label: override('actions', 'Actions'),
      meta: '',
    },
  ].filter((item) => !hidden.has(item.id as I.BuiltInMenuItemId));
}

export const PhonePreview = ({
  settings,
}: {
  settings: I.RemoteSettingsData;
}) => {
  const [mode, setMode] = useState<PreviewMode>('app');
  const [activeViewerTab, setActiveViewerTab] = useState<string | null>(null);

  const {
    preset,
    isLight,
    accent,
    accentText,
    onAccent,
    success,
    warning,
    destructive,
    info,
    popoverBg,
    mutedBg,
    radius,
    cardBg,
    mutedText,
    borderCol,
    surfaceStyle,
    monoFont,
    dir,
  } = derivePreviewTheme(settings);
  // How the device is listed in the panel.
  const trackingTitle = (settings.tracking as { title?: string | null }).title;
  const title = settings.ui.title || 'LOGSPY';
  const buttonLabel = settings.ui.button.label || 'LS';
  const buttonSize = Math.min(80, Math.max(36, settings.ui.button.size ?? 52));
  const buttonOpacity = settings.ui.button.idleOpacity ?? 1;
  const alignment = settings.ui.button.alignment || 'right-bottom';
  const showButton = settings.ui.showButton !== false;
  const twoFingerHold = settings.ui.openWithTwoFingerHold !== false;

  const override = (key: string, fallback: string) =>
    settings.strings.overrides[key] || fallback;
  const term = (key: string, fallback: string) =>
    settings.strings.terms[key] || fallback;

  const tabs =
    settings.ui.tabs && settings.ui.tabs.length > 0
      ? settings.ui.tabs
      : (VIEWER_TABS as I.ViewerTabId[]);
  const currentTab =
    activeViewerTab && tabs.includes(activeViewerTab as I.ViewerTabId)
      ? activeViewerTab
      : tabs[0];
  const timeText = formatPreviewTime(settings.tracking.timeZone);
  const sheetItems = buildSheetItems(settings, override, term);

  return (
    <Card className="gap-3 p-4 border border-border/40 ring-0">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h2 className="m-0 text-sm font-semibold">On-Device Preview</h2>
          <p className="m-0 text-xs text-muted-foreground">
            Live frame reflecting UI, theme, strings, and tracking settings.
          </p>
        </div>
        <Tabs
          value={mode}
          onValueChange={(value) => setMode(value as PreviewMode)}
        >
          <TabsList
            activateOnFocus
            aria-label="Preview screen"
            className="h-auto!"
          >
            {[
              { id: 'app', label: 'App + Button' },
              { id: 'sheet', label: 'Sheet' },
              { id: 'viewer', label: 'Viewer Tabs' },
            ].map((item) => (
              <TabsTrigger
                key={item.id}
                value={item.id}
                className="min-h-11 px-2.5 text-xs"
              >
                {item.label}
              </TabsTrigger>
            ))}
          </TabsList>
        </Tabs>
      </div>

      <div className="flex justify-center">
        <div
          className="relative flex h-[470px] w-full max-w-[300px] flex-col overflow-hidden rounded-[2rem] border-4 shadow-xl"
          style={surfaceStyle}
          dir={dir}
        >
          {/* Status bar */}
          <div
            className="flex h-7 shrink-0 items-center justify-between px-5 text-[10px] font-medium"
            style={{ color: mutedText }}
            dir="ltr"
          >
            <span>{timeText}</span>
            <span className="flex items-center gap-1">
              <span>5G</span>
              <span>92%</span>
            </span>
          </div>

          {mode === 'app' && (
            <div className="relative flex flex-1 flex-col gap-3 p-4">
              <div className="flex items-center justify-between">
                <span className="text-sm font-semibold">Host Flutter App</span>
                <Badge variant="outline" className="text-[10px]">
                  {preset}
                </Badge>
              </div>
              <div
                className="p-3"
                style={{
                  backgroundColor: cardBg,
                  borderRadius: radius,
                  border: `1px solid ${borderCol}`,
                }}
              >
                <div className="text-xs font-medium">Checkout Summary</div>
                <div className="mt-1 text-[11px]" style={{ color: mutedText }}>
                  Order #4821 · 2 items · Ready to pay
                </div>
                <button
                  type="button"
                  onClick={() => setMode('sheet')}
                  className="mt-3 w-full px-3 py-2 text-xs font-medium"
                  style={{
                    backgroundColor: accent,
                    color: onAccent,
                    borderRadius: Math.max(2, radius - 2),
                  }}
                >
                  Pay Now
                </button>
              </div>
              <div
                className="flex flex-col gap-2 p-3 text-[11px]"
                style={{
                  backgroundColor: cardBg,
                  borderRadius: radius,
                  border: `1px solid ${borderCol}`,
                  color: mutedText,
                }}
              >
                <span>Device list: {trackingTitle || 'app name'}</span>
                <span>
                  Gesture:{' '}
                  {twoFingerHold ? 'Two-finger hold ON' : 'Two-finger hold OFF'}
                </span>
                <span>Direction: {dir.toUpperCase()}</span>
                <span>Tracking: {settings.tracking.mode || 'app default'}</span>
                <span>Time zone: {settings.tracking.timeZone || 'local'}</span>
              </div>

              {showButton ? (
                <button
                  type="button"
                  onClick={() => setMode('sheet')}
                  aria-label="Open LOGSPY sheet preview"
                  className={`absolute flex items-center justify-center rounded-full font-semibold shadow-lg transition-transform hover:scale-105 ${
                    ALIGNMENT_CLASS[alignment] ||
                    ALIGNMENT_CLASS['right-bottom']
                  }`}
                  style={{
                    width: buttonSize,
                    height: buttonSize,
                    opacity: buttonOpacity,
                    backgroundColor: accent,
                    color: onAccent,
                    fontSize: buttonLabel.length > 3 ? 11 : 13,
                  }}
                >
                  {buttonLabel}
                </button>
              ) : (
                <div
                  className="mt-auto rounded-lg px-3 py-2 text-center text-[11px]"
                  style={{
                    backgroundColor: cardBg,
                    color: mutedText,
                    border: `1px dashed ${borderCol}`,
                  }}
                >
                  Floating button hidden
                  {twoFingerHold ? ' · Hold two fingers to open' : ''}
                </div>
              )}
            </div>
          )}

          {mode === 'sheet' && (
            <div className="flex min-h-0 flex-1 flex-col pt-3">
              <div
                className="flex min-h-0 flex-1 flex-col overflow-hidden border-t"
                style={{
                  backgroundColor: popoverBg,
                  borderColor: borderCol,
                  borderTopLeftRadius: Math.max(8, radius + 6),
                  borderTopRightRadius: Math.max(8, radius + 6),
                }}
              >
                <div
                  className="flex items-center justify-between border-b px-3.5 py-2.5"
                  style={{ borderColor: borderCol }}
                >
                  <span className="truncate text-sm font-semibold">
                    {title}
                  </span>
                  <button
                    type="button"
                    onClick={() => setMode('app')}
                    className="text-[11px] font-medium"
                    style={{ color: accentText }}
                  >
                    {override('close', 'Close')}
                  </button>
                </div>
                <div className="flex-1 space-y-1 overflow-y-auto p-2.5">
                  {sheetItems.length === 0 ? (
                    <p
                      className="p-3 text-center text-xs"
                      style={{ color: mutedText }}
                    >
                      All built-in sheet items are hidden.
                    </p>
                  ) : (
                    sheetItems.map((item) => {
                      const Icon = item.icon;
                      return (
                        <button
                          key={item.id}
                          type="button"
                          onClick={() => {
                            if (item.id === 'viewLogs') setMode('viewer');
                          }}
                          className="flex w-full items-center gap-2.5 px-2.5 py-2 text-start text-xs"
                          style={{
                            borderRadius: Math.max(2, radius - 2),
                            border: `1px solid ${borderCol}`,
                          }}
                        >
                          <Icon
                            className="size-3.5 shrink-0"
                            style={{ color: accent }}
                          />
                          <span className="min-w-0 flex-1 truncate">
                            {item.label}
                          </span>
                          {item.meta && (
                            <span
                              className="shrink-0 text-[10px]"
                              style={{ color: mutedText }}
                            >
                              {item.meta}
                            </span>
                          )}
                          <ChevronRight className="size-3 shrink-0 opacity-50" />
                        </button>
                      );
                    })
                  )}
                </div>
              </div>
            </div>
          )}

          {mode === 'viewer' && (
            <div className="flex min-h-0 flex-1 flex-col">
              <div
                className="flex items-center justify-between border-b px-3 py-2"
                style={{ borderColor: borderCol, backgroundColor: cardBg }}
              >
                <span className="truncate text-sm font-semibold">{title}</span>
                <div
                  className="flex items-center gap-2 text-[10px]"
                  style={{ color: accentText }}
                >
                  <span>{override('clear', 'Clear')}</span>
                  <button type="button" onClick={() => setMode('sheet')}>
                    {override('close', 'Close')}
                  </button>
                </div>
              </div>
              <div
                className="flex gap-1 overflow-x-auto border-b px-2 py-1.5"
                style={{ borderColor: borderCol }}
              >
                {tabs.map((id) => {
                  const meta = TAB_DEFAULT_LABEL[id] || {
                    overrideKey: id,
                    label: id,
                  };
                  const active = currentTab === id;
                  return (
                    <button
                      key={id}
                      type="button"
                      onClick={() => setActiveViewerTab(id)}
                      className="shrink-0 px-2.5 py-1 text-[11px] font-medium"
                      style={{
                        borderRadius: Math.max(2, radius - 3),
                        backgroundColor: active ? accent : 'transparent',
                        color: active ? onAccent : mutedText,
                      }}
                    >
                      {override(meta.overrideKey, meta.label)}
                    </button>
                  );
                })}
              </div>
              <div className="px-2.5 pt-2">
                <div
                  className="flex items-center gap-1.5 border px-2 py-1.5 text-[11px]"
                  style={{
                    borderColor: borderCol,
                    borderRadius: Math.max(2, radius - 2),
                    backgroundColor: mutedBg,
                    color: mutedText,
                  }}
                >
                  <Search className="size-3" />
                  <span>{override('search', 'Search')}</span>
                </div>
              </div>
              <div
                className="flex-1 space-y-2 overflow-y-auto p-2.5 text-[11px]"
                style={{ fontFamily: monoFont }}
                dir="ltr"
              >
                <div
                  className="rounded border p-2"
                  style={{
                    borderColor: borderCol,
                    backgroundColor: cardBg,
                    borderRadius: Math.max(2, radius - 2),
                  }}
                >
                  <div
                    className="flex justify-between text-[10px]"
                    style={{ color: mutedText }}
                  >
                    <span>
                      {term('api', 'api')} ·{' '}
                      <span style={{ color: info }}>POST</span>{' '}
                      <span style={{ color: success }}>200</span>
                    </span>
                    <span>{timeText}</span>
                  </div>
                  <div className="mt-1 break-all font-mono">
                    /api/v1/auth/login
                  </div>
                  <div
                    className="mt-0.5 text-[10px]"
                    style={{ color: success }}
                  >
                    Authorization: Bearer &lt;redacted&gt;
                  </div>
                </div>
                <div
                  className="rounded border p-2"
                  style={{
                    borderColor: borderCol,
                    backgroundColor: cardBg,
                    borderRadius: Math.max(2, radius - 2),
                  }}
                >
                  <div
                    className="flex justify-between text-[10px]"
                    style={{ color: mutedText }}
                  >
                    <span>
                      {term('push', 'push')} · {term('page', 'page')}
                    </span>
                    <span>{timeText}</span>
                  </div>
                  <div className="mt-1 font-mono">/checkout/payment</div>
                  <div className="mt-0.5 text-[10px]">
                    <span style={{ color: warning }}>warning</span>
                    {' · '}
                    <span style={{ color: destructive }}>error</span>
                  </div>
                </div>
                <div
                  className="rounded border p-2"
                  style={{
                    borderColor: borderCol,
                    backgroundColor: cardBg,
                    borderRadius: Math.max(2, radius - 2),
                  }}
                >
                  <div
                    className="flex justify-between text-[10px]"
                    style={{ color: mutedText }}
                  >
                    <span>{term('Device', 'Device')}</span>
                    <span>{term('Screen', 'Screen')}</span>
                  </div>
                  <div
                    className="mt-1 font-mono text-[10px]"
                    style={{ color: mutedText }}
                  >
                    Active tab: {currentTab} · {settings.theme.preset || 'dark'}
                  </div>
                </div>
              </div>
            </div>
          )}

          {/* Home indicator */}
          <div className="flex h-4 shrink-0 items-center justify-center">
            <div
              className="h-1 w-20 rounded-full opacity-40"
              style={{ backgroundColor: isLight ? '#111827' : '#e7e9ee' }}
            />
          </div>
        </div>
      </div>

      <div className="flex flex-wrap justify-center gap-1.5 text-[11px] text-muted-foreground">
        <Badge variant="outline">Preset: {preset}</Badge>
        <Badge variant="outline">Dir: {dir.toUpperCase()}</Badge>
        <Badge variant="outline">Radius: {radius}px</Badge>
        <Badge variant="outline">Tabs: {tabs.length}</Badge>
        {settings.strings.overrides.viewLogs && (
          <Badge variant="secondary">Custom strings</Badge>
        )}
      </div>
    </Card>
  );
};
