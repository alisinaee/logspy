import clsx from 'clsx';
import { X } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import type {
  WorkspaceTab,
  WorkspaceTabKind,
} from '@/store/devtools-tabs';

interface BaseTabSpec {
  label: string;
  active: boolean;
  onSelect: () => void;
}

interface WorkspaceTabBarProps {
  tabs: WorkspaceTab[];
  activeTabId: string | null;
  baseTab: BaseTabSpec;
  secondaryBaseTab?: BaseTabSpec;
  onFocusTab: (id: string) => void;
  onCloseTab: (id: string) => void;
  onCloseAll: () => void;
}

const KIND_LABELS: Record<WorkspaceTabKind, string> = {
  route: 'Screen',
  network: 'API',
  error: 'Error',
};

const dotClass = (tab: WorkspaceTab) => {
  if (tab.status === 'error') return 'bg-destructive';
  if (tab.status === 'warn') return 'bg-warning';
  if (tab.kind === 'network') return 'bg-success';
  return 'bg-primary';
};

/** Horizontal scrollable workspace tab strip for opened Flow Map details. */
export const WorkspaceTabBar = ({
  tabs,
  activeTabId,
  baseTab,
  secondaryBaseTab,
  onFocusTab,
  onCloseTab,
  onCloseAll,
}: WorkspaceTabBarProps) => {
  const { t } = useTranslation();

  return (
    <div
      role="tablist"
      aria-label={
        t('devtool.flowMap.workspaceTabs', {
          defaultValue: 'Opened trace tabs',
        })!
      }
      className="flex h-10 shrink-0 items-center gap-1 border-b border-border bg-card px-2"
    >
      <div className="flex min-w-0 flex-1 items-center gap-1 overflow-x-auto whitespace-nowrap [scrollbar-width:none] [&::-webkit-scrollbar]:hidden">
        <button
          type="button"
          role="tab"
          aria-selected={baseTab.active}
          onClick={baseTab.onSelect}
          className={clsx(
            'inline-flex h-7 shrink-0 items-center gap-1.5 rounded-md border px-2.5 text-xs font-medium transition outline-none focus-visible:ring-2 focus-visible:ring-ring',
            baseTab.active
              ? 'border-primary bg-primary/15 text-foreground'
              : 'border-border/60 bg-background text-muted-foreground hover:text-foreground',
          )}
        >
          <span className="size-1.5 rounded-full bg-primary" aria-hidden />
          <span>{baseTab.label}</span>
        </button>

        {secondaryBaseTab && (
          <button
            type="button"
            role="tab"
            aria-selected={secondaryBaseTab.active}
            onClick={secondaryBaseTab.onSelect}
            className={clsx(
              'inline-flex h-7 shrink-0 items-center gap-1.5 rounded-md border px-2.5 text-xs font-medium transition outline-none focus-visible:ring-2 focus-visible:ring-ring',
              secondaryBaseTab.active
                ? 'border-primary bg-primary/15 text-foreground'
                : 'border-border/60 bg-background text-muted-foreground hover:text-foreground',
            )}
          >
            <span>{secondaryBaseTab.label}</span>
          </button>
        )}

        {tabs.map((tab) => {
          const isActive = activeTabId === tab.id;
          return (
            <div
              key={tab.id}
              onMouseDown={(event) => {
                if (event.button === 1) {
                  event.preventDefault();
                  onCloseTab(tab.id);
                }
              }}
              className={clsx(
                'inline-flex h-7 shrink-0 items-center rounded-md border text-xs transition',
                isActive
                  ? 'border-primary bg-accent text-foreground'
                  : 'border-border/60 bg-background text-muted-foreground hover:border-border hover:text-foreground',
              )}
            >
              <button
                type="button"
                role="tab"
                aria-selected={isActive}
                onClick={() => onFocusTab(tab.id)}
                title={tab.subtitle ? `${tab.title} — ${tab.subtitle}` : tab.title}
                className="flex h-full items-center gap-1.5 pr-1.5 pl-2.5 font-medium outline-none focus-visible:ring-2 focus-visible:ring-ring"
              >
                <span
                  className={clsx('size-1.5 shrink-0 rounded-full', dotClass(tab))}
                  aria-hidden
                />
                <span className="font-mono text-xs text-muted-foreground">
                  {KIND_LABELS[tab.kind]}
                </span>
                <span className="max-w-[140px] truncate">{tab.title}</span>
              </button>
              <button
                type="button"
                aria-label={
                  t('devtool.flowMap.closeTab', {
                    defaultValue: 'Close {{title}}',
                    title: tab.title,
                  })!
                }
                onClick={() => onCloseTab(tab.id)}
                className="flex h-full items-center px-1.5 text-muted-foreground hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none"
              >
                <X className="size-3.5" />
              </button>
            </div>
          );
        })}
      </div>

      {tabs.length >= 2 && (
        <button
          type="button"
          onClick={onCloseAll}
          className="shrink-0 rounded-md border border-border/60 bg-background px-2 py-1 text-xs text-muted-foreground transition hover:border-border hover:text-foreground focus-visible:ring-2 focus-visible:ring-ring focus-visible:outline-none"
        >
          {t('devtool.flowMap.closeAll', { defaultValue: 'Close all' })}
        </button>
      )}
    </div>
  );
};
