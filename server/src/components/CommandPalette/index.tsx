import { useEffect, useMemo, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import {
  CircleAlert,
  Film,
  FlaskConical,
  Folder,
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
import { Dialog, DialogContent, DialogTitle } from '@/components/ui/dialog';
import { SECTIONS } from '@/pages/Settings/search-model';
import { useProject } from '@/utils/project-context';
import { useTheme } from '@/utils/theme-context';
import { cn } from '@/lib/utils';

interface CommandItem {
  id: string;
  group: string;
  label: string;
  hint?: string;
  icon: LucideIcon;
  keywords?: string;
  onSelect: () => void;
}

const isEditable = (target: EventTarget | null) =>
  target instanceof Element &&
  !!target.closest('input, textarea, select, [contenteditable]');

export const CommandPalette = ({
  open,
  onOpenChange,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
}) => {
  const navigate = useNavigate();
  const { projects, project, setProject } = useProject();
  const { mode, setMode } = useTheme();
  const [query, setQuery] = useState('');
  const [cursor, setCursor] = useState(0);
  const inputRef = useRef<HTMLInputElement>(null);

  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') {
        if (!open && isEditable(e.target) && !e.metaKey && !e.ctrlKey) return;
        e.preventDefault();
        onOpenChange(!open);
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [open, onOpenChange]);

  useEffect(() => {
    if (open) {
      setQuery('');
      setCursor(0);
      window.setTimeout(() => inputRef.current?.focus(), 0);
    }
  }, [open]);

  const items = useMemo<CommandItem[]>(() => {
    const go = (to: string) => () => {
      navigate(to);
      onOpenChange(false);
    };
    const navItems: CommandItem[] = [
      {
        id: 'nav-overview',
        group: 'Navigate',
        label: 'Overview',
        hint: 'Dashboard',
        icon: LayoutDashboard,
        keywords: 'home stats chart kpi',
        onSelect: go('/overview'),
      },
      {
        id: 'nav-issues',
        group: 'Navigate',
        label: 'Issues',
        hint: 'Errors & requests',
        icon: CircleAlert,
        keywords: 'errors bugs crashes exceptions',
        onSelect: go('/issues'),
      },
      {
        id: 'nav-releases',
        group: 'Navigate',
        label: 'Releases',
        hint: 'Version health',
        icon: Tag,
        keywords: 'versions builds deploys',
        onSelect: go('/releases'),
      },
      {
        id: 'nav-devices',
        group: 'Navigate',
        label: 'Devices',
        hint: 'Live connections',
        icon: Smartphone,
        keywords: 'rooms live inspect remote',
        onSelect: go('/room-list'),
      },
      {
        id: 'nav-recordings',
        group: 'Navigate',
        label: 'Recordings',
        hint: 'Saved sessions',
        icon: Film,
        keywords: 'replay logs uploads',
        onSelect: go('/recordings'),
      },
      {
        id: 'nav-settings',
        group: 'Navigate',
        label: 'Settings',
        hint: 'Configuration',
        icon: Settings,
        keywords: 'config options admin',
        onSelect: go('/settings'),
      },
      {
        id: 'nav-lab',
        group: 'Navigate',
        label: 'Lab',
        hint: 'Draft simulator',
        icon: FlaskConical,
        keywords: 'test privacy try device',
        onSelect: go('/lab'),
      },
    ];

    const settingItems: CommandItem[] = SECTIONS.map((s) => ({
      id: `setting-${s.id}`,
      group: 'Settings',
      label: s.label,
      hint: 'Settings',
      icon: Settings,
      keywords: `settings ${s.id} ${s.groups.join(' ')}`,
      onSelect: go(`/settings?tab=${encodeURIComponent(s.id)}`),
    }));

    const projectItems: CommandItem[] = [
      {
        id: 'project-all',
        group: 'Project',
        label: 'All projects',
        hint: project === '' ? 'Active' : 'Switch',
        icon: Folder,
        keywords: 'project scope filter all',
        onSelect: () => {
          setProject('');
          onOpenChange(false);
        },
      },
      ...projects.map((name) => ({
        id: `project-${name}`,
        group: 'Project',
        label: name,
        hint: project === name ? 'Active' : 'Switch',
        icon: Folder,
        keywords: `project switch ${name}`,
        onSelect: () => {
          setProject(name);
          onOpenChange(false);
        },
      })),
    ];

    const themeItems: CommandItem[] = [
      {
        id: 'theme-light',
        group: 'Theme',
        label: 'Light theme',
        hint: mode === 'light' ? 'Active' : 'Switch',
        icon: Sun,
        keywords: 'appearance bright mode light',
        onSelect: () => {
          setMode('light');
          onOpenChange(false);
        },
      },
      {
        id: 'theme-dark',
        group: 'Theme',
        label: 'Dark theme',
        hint: mode === 'dark' ? 'Active' : 'Switch',
        icon: Moon,
        keywords: 'appearance night mode dark',
        onSelect: () => {
          setMode('dark');
          onOpenChange(false);
        },
      },
      {
        id: 'theme-system',
        group: 'Theme',
        label: 'System theme',
        hint: mode === 'system' ? 'Active' : 'Switch',
        icon: Monitor,
        keywords: 'appearance auto os system',
        onSelect: () => {
          setMode('system');
          onOpenChange(false);
        },
      },
    ];

    const all = [...navItems, ...projectItems, ...themeItems, ...settingItems];
    const q = query.trim().toLowerCase();
    if (!q) return all;
    const filtered = all.filter((item) =>
      `${item.label} ${item.hint || ''} ${item.group} ${item.keywords || ''}`
        .toLowerCase()
        .includes(q),
    );
    filtered.push({
      id: 'search-issues',
      group: 'Actions',
      label: `Search issues for "${query.trim()}"`,
      hint: 'Enter',
      icon: Search,
      onSelect: go(`/issues?q=${encodeURIComponent(query.trim())}`),
    });
    return filtered;
  }, [mode, navigate, onOpenChange, project, projects, query, setMode, setProject]);

  useEffect(() => {
    setCursor(0);
  }, [query]);

  const groups = useMemo(() => {
    const out: Array<{ name: string; items: Array<CommandItem & { index: number }> }> = [];
    items.forEach((item, index) => {
      let g = out.find((x) => x.name === item.group);
      if (!g) {
        g = { name: item.group, items: [] };
        out.push(g);
      }
      g.items.push({ ...item, index });
    });
    return out;
  }, [items]);

  const onKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'ArrowDown') {
      e.preventDefault();
      setCursor((c) => Math.min(items.length - 1, c + 1));
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      setCursor((c) => Math.max(0, c - 1));
    } else if (e.key === 'Enter' && items[cursor]) {
      e.preventDefault();
      items[cursor].onSelect();
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent
        showCloseButton={false}
        className="max-w-lg gap-0 overflow-hidden p-0 ring-1 ring-border"
      >
        <DialogTitle className="sr-only">Command palette</DialogTitle>
        <div className="flex items-center gap-2.5 border-b border-border/70 px-3.5 py-2.5">
          <Search className="size-4 shrink-0 text-muted-foreground" />
          <input
            ref={inputRef}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            onKeyDown={onKeyDown}
            placeholder="Jump to page, project, setting, or search issues…"
            className="w-full bg-transparent text-sm text-foreground placeholder:text-muted-foreground focus:outline-none"
          />
          <kbd className="rounded border border-border bg-muted px-1.5 py-0.5 text-[10px] font-medium text-muted-foreground">
            ESC
          </kbd>
        </div>
        <div className="max-h-80 overflow-y-auto p-1.5">
          {groups.length === 0 ? (
            <p className="px-3 py-6 text-center text-sm text-muted-foreground">
              No matching commands.
            </p>
          ) : (
            groups.map((group) => (
              <div key={group.name} className="mb-1.5 last:mb-0">
                <div className="px-2.5 py-1 text-[10px] font-medium uppercase tracking-wider text-muted-foreground/70">
                  {group.name}
                </div>
                {group.items.map((item) => {
                  const active = item.index === cursor;
                  return (
                    <button
                      key={item.id}
                      type="button"
                      onMouseEnter={() => setCursor(item.index)}
                      onClick={item.onSelect}
                      className={cn(
                        'flex w-full items-center gap-2.5 rounded-md px-2.5 py-2 text-left text-sm transition-colors',
                        active
                          ? 'bg-accent text-foreground'
                          : 'text-muted-foreground hover:text-foreground',
                      )}
                    >
                      <item.icon className="size-4 shrink-0 opacity-80" />
                      <span className="min-w-0 flex-1 truncate text-foreground">
                        {item.label}
                      </span>
                      {item.hint && (
                        <span className="shrink-0 text-xs text-muted-foreground">
                          {item.hint}
                        </span>
                      )}
                    </button>
                  );
                })}
              </div>
            ))
          )}
        </div>
      </DialogContent>
    </Dialog>
  );
};
