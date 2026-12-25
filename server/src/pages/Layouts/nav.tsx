import { useRequest } from 'ahooks';
import { useState } from 'react';
import { Link, useLocation } from 'react-router-dom';
import { useTranslation } from 'react-i18next';
import {
  BookOpen,
  CircleAlert,
  Ellipsis,
  Film,
  FlaskConical,
  LayoutDashboard,
  LucideIcon,
  Settings,
  Smartphone,
} from 'lucide-react';
import {
  Sheet,
  SheetContent,
  SheetHeader,
  SheetTitle,
} from '@/components/ui/sheet';
import { cn } from '@/lib/utils';
import { getReportSummary } from '@/apis/reports';
import { useAuth } from '@/utils/AuthContext';
import { getDocsBaseUrl } from '@/pages/Settings/FieldDocLink';
import { Logo } from './Logo';
import { hasClient, useRooms } from './useRooms';

export interface NavItem {
  to: string;
  key: string;
  label: string;
  icon: LucideIcon;
  count?: number;
}

export const useNavItems = () => {
  const { t } = useTranslation();
  const item = (
    key: string,
    label: string,
    to: string,
    icon: LucideIcon,
  ): NavItem => ({
    key,
    to,
    icon,
    label: String(t(`nav.${key}`, label)),
  });
  return {
    monitor: [
      item('overview', 'Overview', '/overview', LayoutDashboard),
      item('issues', 'Issues', '/issues', CircleAlert),
      item('devices', 'Devices', '/room-list', Smartphone),
      item('recordings', 'Recordings', '/recordings', Film),
    ],
    configure: [
      item('settings', 'Settings', '/settings', Settings),
      item('lab', 'Lab', '/lab', FlaskConical),
    ],
  };
};

/** Open issues and connected devices; nothing is shown until they are known. */
export const useNavCounts = () => {
  const { isAuthenticated } = useAuth();
  const { data: summary } = useRequest(
    () => getReportSummary({ range: '24h' }),
    {
      ready: isAuthenticated,
      pollingInterval: 10000,
      pollingWhenHidden: false,
    },
  );
  const { data: rooms } = useRooms(isAuthenticated);
  return {
    issues: summary?.totals.openIssues,
    devices: rooms?.filter(hasClient).length,
  } as Record<string, number | undefined>;
};

const isActive = (pathname: string, to: string) =>
  pathname === to || pathname.startsWith(`${to}/`);

const Count = ({ value }: { value?: number }) =>
  value ? (
    <span className="rounded-full bg-muted px-1.5 text-xs text-muted-foreground tabular-nums">
      {value > 999 ? '999+' : value}
    </span>
  ) : null;

const rowClass = (active: boolean) =>
  cn(
    'flex min-h-11 items-center gap-2 rounded-lg px-2 text-sm outline-none focus-visible:ring-3 focus-visible:ring-ring/50 lg:min-h-8',
    active
      ? 'bg-muted text-foreground'
      : 'text-muted-foreground hover:bg-muted/50 hover:text-foreground',
  );

const NavRow = ({
  item,
  count,
  onClick,
}: {
  item: NavItem;
  count?: number;
  onClick?: () => void;
}) => {
  const { pathname } = useLocation();
  const active = isActive(pathname, item.to);
  return (
    <Link
      to={item.to}
      onClick={onClick}
      aria-current={active ? 'page' : undefined}
      className={rowClass(active)}
    >
      <item.icon aria-hidden="true" className="size-4 shrink-0" />
      <span className="min-w-0 flex-1 truncate">{item.label}</span>
      <Count value={count} />
    </Link>
  );
};

const DocsRow = () => {
  const { t } = useTranslation();
  return (
    <a
      href={getDocsBaseUrl()}
      target="_blank"
      rel="noreferrer"
      className={rowClass(false)}
    >
      <BookOpen aria-hidden="true" className="size-4 shrink-0" />
      {t('nav.docs', 'Docs')}
    </a>
  );
};

export const Sidebar = ({
  counts,
}: {
  counts: Record<string, number | undefined>;
}) => {
  const { t } = useTranslation();
  const { monitor, configure } = useNavItems();
  const group = (title: string, items: NavItem[]) => (
    <div>
      <div className="px-2 pb-1 text-xs font-medium text-muted-foreground">
        {title}
      </div>
      <ul className="flex flex-col gap-0.5">
        {items.map((item) => (
          <li key={item.key}>
            <NavRow item={item} count={counts[item.key]} />
          </li>
        ))}
      </ul>
    </div>
  );
  return (
    <div className="hidden w-[220px] shrink-0 flex-col gap-4 overflow-y-auto border-r border-border/40 bg-sidebar px-3 pb-3 lg:flex">
      <Logo />
      <nav
        aria-label={String(t('nav.label', 'Main'))}
        className="flex flex-col gap-4"
      >
        {group(String(t('nav.monitor', 'Monitor')), monitor)}
        {group(String(t('nav.configure', 'Configure')), configure)}
      </nav>
      <div className="mt-auto">
        <DocsRow />
      </div>
    </div>
  );
};

export const TopBar = () => (
  <div className="flex h-11 shrink-0 items-center border-b border-border/40 bg-sidebar pr-[max(1rem,env(safe-area-inset-right))] pl-[max(1rem,env(safe-area-inset-left))] lg:hidden">
    <Logo />
  </div>
);

export const BottomBar = ({
  counts,
}: {
  counts: Record<string, number | undefined>;
}) => {
  const { t } = useTranslation();
  const { pathname } = useLocation();
  const { monitor, configure } = useNavItems();
  const [open, setOpen] = useState(false);
  const inMore = configure.some((i) => isActive(pathname, i.to));
  const more = String(t('nav.more', 'More'));
  const tabClass = (active: boolean) =>
    cn(
      'flex min-h-14 w-full min-w-11 flex-col items-center justify-center gap-0.5 text-[11px] outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-inset',
      active ? 'text-primary-text' : 'text-muted-foreground',
    );
  return (
    <nav
      aria-label={String(t('nav.label', 'Main'))}
      className="shrink-0 border-t border-border/40 bg-sidebar pb-[env(safe-area-inset-bottom)] lg:hidden"
    >
      <ul className="grid grid-cols-5">
        {monitor.map((item) => {
          const active = isActive(pathname, item.to);
          const count = counts[item.key];
          return (
            <li key={item.key} className="min-w-0">
              <Link
                to={item.to}
                aria-current={active ? 'page' : undefined}
                className={tabClass(active)}
              >
                <span className="relative">
                  <item.icon aria-hidden="true" className="size-5" />
                  {!!count && (
                    <span className="absolute -top-1 left-3 rounded-full bg-muted px-1 text-[10px] text-foreground tabular-nums">
                      {count > 99 ? '99+' : count}
                    </span>
                  )}
                </span>
                <span className="max-w-full truncate">{item.label}</span>
              </Link>
            </li>
          );
        })}
        <li>
          <button
            type="button"
            aria-haspopup="dialog"
            aria-expanded={open}
            className={tabClass(inMore)}
            onClick={() => setOpen(true)}
          >
            <Ellipsis aria-hidden="true" className="size-5" />
            {more}
          </button>
        </li>
      </ul>
      <Sheet open={open} onOpenChange={setOpen}>
        <SheetContent
          side="bottom"
          className="pb-[env(safe-area-inset-bottom)]"
        >
          <SheetHeader className="pb-0">
            <SheetTitle>{more}</SheetTitle>
          </SheetHeader>
          <ul className="flex flex-col gap-1 px-2 pb-4">
            {configure.map((item) => (
              <li key={item.key}>
                <NavRow item={item} onClick={() => setOpen(false)} />
              </li>
            ))}
            <li>
              <DocsRow />
            </li>
          </ul>
        </SheetContent>
      </Sheet>
    </nav>
  );
};
