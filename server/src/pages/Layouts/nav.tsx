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
  Monitor,
  Moon,
  Search,
  Settings,
  Smartphone,
  Sun,
  Tag,
} from 'lucide-react';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  Sheet,
  SheetContent,
  SheetHeader,
  SheetTitle,
} from '@/components/ui/sheet';
import { cn } from '@/lib/utils';
import { getReportSummary } from '@/apis/reports';
import { useAuth } from '@/utils/AuthContext';
import { useProject } from '@/utils/project-context';
import { ThemeMode, useTheme } from '@/utils/theme-context';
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
      item('releases', 'Releases', '/releases', Tag),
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
  const { project } = useProject();
  const { data: summary } = useRequest(
    () => getReportSummary({ project, range: '24h' }),
    {
      ready: isAuthenticated,
      refreshDeps: [project],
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
    <span className="rounded-full bg-foreground/[0.06] px-1.5 py-px text-[11px] font-medium text-muted-foreground tabular-nums">
      {value > 999 ? '999+' : value}
    </span>
  ) : null;

const rowClass = (active: boolean) =>
  cn(
    'flex min-h-11 items-center gap-2.5 rounded-md px-2.5 text-[13px] transition-colors outline-none focus-visible:ring-2 focus-visible:ring-ring/50 lg:min-h-8',
    active
      ? 'bg-foreground/[0.07] font-medium text-foreground shadow-[inset_2px_0_0_0_var(--primary)]'
      : 'text-muted-foreground hover:bg-foreground/[0.04] hover:text-foreground',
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
      <item.icon
        aria-hidden="true"
        className={cn('size-4 shrink-0', active && 'text-primary-text')}
      />
      <span className="min-w-0 flex-1 truncate">{item.label}</span>
      <Count value={count} />
    </Link>
  );
};

const THEME_OPTIONS: Array<{
  value: ThemeMode;
  label: string;
  icon: LucideIcon;
}> = [
  { value: 'light', label: 'Light', icon: Sun },
  { value: 'system', label: 'System', icon: Monitor },
  { value: 'dark', label: 'Dark', icon: Moon },
];

const ThemeSwitcher = () => {
  const { mode, setMode } = useTheme();
  return (
    <div
      role="group"
      aria-label="Theme"
      className="grid grid-cols-3 gap-0.5 rounded-lg border border-sidebar-border bg-background/60 p-0.5"
    >
      {THEME_OPTIONS.map((opt) => {
        const active = mode === opt.value;
        return (
          <button
            key={opt.value}
            type="button"
            aria-label={`${opt.label} theme`}
            title={`${opt.label} theme`}
            aria-pressed={active}
            onClick={() => setMode(opt.value)}
            className={cn(
              'flex h-7 items-center justify-center gap-1 rounded-md text-[11px] font-medium transition-colors',
              active
                ? 'bg-foreground/[0.08] text-foreground shadow-xs'
                : 'text-muted-foreground hover:text-foreground',
            )}
          >
            <opt.icon className="size-3.5" aria-hidden="true" />
            <span className="sr-only sm:not-sr-only lg:sr-only">
              {opt.label}
            </span>
          </button>
        );
      })}
    </div>
  );
};

const ThemeToggleButton = () => {
  const { resolved, toggle } = useTheme();
  return (
    <button
      type="button"
      aria-label={`Switch to ${resolved === 'dark' ? 'light' : 'dark'} theme`}
      onClick={toggle}
      className="flex size-8 items-center justify-center rounded-md text-muted-foreground hover:bg-sidebar-accent hover:text-foreground"
    >
      {resolved === 'dark' ? (
        <Sun className="size-4" />
      ) : (
        <Moon className="size-4" />
      )}
    </button>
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

const ProjectSwitcher = () => {
  const { t } = useTranslation();
  const { projects, project, setProject } = useProject();
  if (projects.length === 0 && !project) return null;
  const allLabel = String(t('reports.filter.all-projects', 'All projects'));
  const options = [
    { value: '__all__', label: allLabel },
    ...projects.map((name) => ({ value: name, label: name })),
  ];
  return (
    <Select
      items={options}
      value={project || '__all__'}
      onValueChange={(val) =>
        setProject(!val || val === '__all__' ? '' : String(val))
      }
    >
      <SelectTrigger
        aria-label={String(t('reports.filter.project', 'Project'))}
        className="h-8 w-full border-sidebar-border bg-background/60 px-2.5 text-xs"
      >
        <SelectValue />
      </SelectTrigger>
      <SelectContent alignItemWithTrigger={false}>
        {options.map((o) => (
          <SelectItem key={o.value} value={o.value} className="text-xs">
            {o.label}
          </SelectItem>
        ))}
      </SelectContent>
    </Select>
  );
};

export const Sidebar = ({
  counts,
  onOpenSearch,
}: {
  counts: Record<string, number | undefined>;
  onOpenSearch: () => void;
}) => {
  const { t } = useTranslation();
  const { monitor, configure } = useNavItems();
  const group = (title: string, items: NavItem[]) => (
    <div>
      <div className="px-2.5 pb-1.5 text-[11px] font-medium uppercase tracking-wider text-muted-foreground/65">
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
    <div className="hidden w-[228px] shrink-0 flex-col gap-4 overflow-y-auto border-r border-sidebar-border bg-sidebar px-3 pb-3 lg:flex">
      <div className="flex flex-col gap-2">
        <Logo />
        <button
          type="button"
          onClick={onOpenSearch}
          className="flex h-8 w-full items-center gap-2 rounded-md border border-sidebar-border bg-background/50 px-2.5 text-xs text-muted-foreground transition-colors hover:border-border hover:bg-sidebar-accent hover:text-foreground"
        >
          <Search className="size-3.5 shrink-0" />
          <span className="flex-1 text-left">Search…</span>
          <kbd className="rounded border border-border/80 bg-muted/60 px-1 py-px text-[10px] font-medium text-muted-foreground">
            ⌘K
          </kbd>
        </button>
        <ProjectSwitcher />
      </div>
      <nav
        aria-label={String(t('nav.label', 'Main'))}
        className="flex flex-col gap-5"
      >
        {group(String(t('nav.monitor', 'Monitor')), monitor)}
        {group(String(t('nav.configure', 'Configure')), configure)}
      </nav>
      <div className="mt-auto flex flex-col gap-2 border-t border-sidebar-border/80 pt-2.5">
        <ThemeSwitcher />
        <DocsRow />
      </div>
    </div>
  );
};

export const TopBar = ({ onOpenSearch }: { onOpenSearch?: () => void }) => (
  <div className="flex h-11 shrink-0 items-center justify-between border-b border-sidebar-border bg-sidebar pr-[max(1rem,env(safe-area-inset-right))] pl-[max(1rem,env(safe-area-inset-left))] lg:hidden">
    <Logo />
    <div className="flex items-center gap-1">
      <ThemeToggleButton />
      {onOpenSearch && (
        <button
          type="button"
          aria-label="Search"
          onClick={onOpenSearch}
          className="flex size-8 items-center justify-center rounded-md text-muted-foreground hover:bg-sidebar-accent hover:text-foreground"
        >
          <Search className="size-4" />
        </button>
      )}
    </div>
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
  const primary = monitor.filter((i) => i.key !== 'releases');
  const releases = monitor.find((i) => i.key === 'releases');
  const inMore =
    configure.some((i) => isActive(pathname, i.to)) ||
    (releases ? isActive(pathname, releases.to) : false);
  const more = String(t('nav.more', 'More'));
  const tabClass = (active: boolean) =>
    cn(
      'flex min-h-14 w-full min-w-11 flex-col items-center justify-center gap-0.5 text-[11px] outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-inset',
      active ? 'text-primary-text' : 'text-muted-foreground',
    );
  return (
    <nav
      aria-label={String(t('nav.label', 'Main'))}
      className="shrink-0 border-t border-sidebar-border bg-sidebar pb-[env(safe-area-inset-bottom)] lg:hidden"
    >
      <ul className="grid grid-cols-5">
        {primary.map((item) => {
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
            {releases && (
              <li>
                <NavRow item={releases} onClick={() => setOpen(false)} />
              </li>
            )}
            {configure.map((item) => (
              <li key={item.key}>
                <NavRow item={item} onClick={() => setOpen(false)} />
              </li>
            ))}
            <li>
              <div className="px-2 py-2">
                <ThemeSwitcher />
              </div>
            </li>
            <li>
              <DocsRow />
            </li>
          </ul>
        </SheetContent>
      </Sheet>
    </nav>
  );
};
