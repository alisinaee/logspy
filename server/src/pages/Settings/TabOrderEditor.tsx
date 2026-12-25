import { ArrowDown, ArrowUp } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { RadioGroup, RadioGroupItem } from '@/components/ui/radio-group';
import { Switch } from '@/components/ui/switch';
import { FieldDocLink } from './FieldDocLink';
import { HIDDEN_MENU_ITEMS, VIEWER_TABS } from './settings-model';

const TAB_LABELS: Record<string, string> = {
  console: 'Console',
  network: 'Network',
  routes: 'Routes',
  errors: 'Errors',
  storage: 'Storage',
  system: 'System',
};

const MENU_ITEM_LABELS: Record<string, string> = {
  tracking: 'Tracking toggle',
  recording: 'Recording control',
  status: 'Connection status',
  details: 'Device details',
  debugLink: 'Copy debug link',
  keepLogs: 'Keep logs on device',
  viewLogs: 'View logs',
  settings: 'Settings',
  upload: 'Upload logs',
  actions: 'App actions',
};

interface TabsOrderEditorProps {
  tabs: I.ViewerTabId[] | null;
  disabled: boolean;
  error?: string;
  onChange: (next: I.ViewerTabId[] | null) => void;
}

export const TabsOrderEditor = ({
  tabs,
  disabled,
  error,
  onChange,
}: TabsOrderEditorProps) => {
  const isCustom = tabs !== null;
  const activeList = tabs ?? (VIEWER_TABS as I.ViewerTabId[]);

  const toggleTab = (id: I.ViewerTabId, enabled: boolean) => {
    if (!tabs) return;
    if (enabled) {
      if (!tabs.includes(id)) onChange([...tabs, id]);
    } else if (tabs.length > 1) {
      onChange(tabs.filter((item) => item !== id));
    }
  };

  const moveTab = (index: number, delta: number) => {
    if (!tabs) return;
    const target = index + delta;
    if (target < 0 || target >= tabs.length) return;
    const next = [...tabs];
    const [item] = next.splice(index, 1);
    next.splice(target, 0, item);
    onChange(next);
  };

  const inactiveTabs = (VIEWER_TABS as I.ViewerTabId[]).filter(
    (id) => !activeList.includes(id),
  );

  return (
    <div className="flex flex-col gap-2.5">
      <FieldDocLink settingKey="ui.tabs" error={error} />
      <RadioGroup
        value={isCustom ? 'custom' : 'default'}
        disabled={disabled}
        onValueChange={(val) =>
          onChange(val === 'custom' ? ([...VIEWER_TABS] as I.ViewerTabId[]) : null)
        }
        className="flex flex-wrap gap-4"
      >
        <label className="flex min-h-11 cursor-pointer items-center gap-2 text-sm">
          <RadioGroupItem value="default" />
          App default (all 6 tabs)
        </label>
        <label className="flex min-h-11 cursor-pointer items-center gap-2 text-sm">
          <RadioGroupItem value="custom" />
          Custom order & visibility
        </label>
      </RadioGroup>

      {isCustom && (
        <div className="flex flex-col gap-2">
          <ul className="m-0 flex list-none flex-col gap-1.5 p-0">
            {activeList.map((id, idx) => (
              <li
                key={id}
                className="flex min-h-11 items-center justify-between gap-2 rounded-lg border border-border bg-muted/40 px-3 py-1"
              >
                <div className="flex items-center gap-3">
                  <Switch
                    checked
                    disabled={disabled || activeList.length <= 1}
                    aria-label={`Show ${TAB_LABELS[id] || id} tab`}
                    onCheckedChange={(on) => toggleTab(id, on)}
                  />
                  <span className="text-sm font-medium">
                    {idx + 1}. {TAB_LABELS[id] || id}
                  </span>
                </div>
                <div className="flex items-center gap-1">
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon-touch"
                    disabled={disabled || idx === 0}
                    aria-label={`Move ${TAB_LABELS[id] || id} up`}
                    onClick={() => moveTab(idx, -1)}
                  >
                    <ArrowUp />
                  </Button>
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon-touch"
                    disabled={disabled || idx === activeList.length - 1}
                    aria-label={`Move ${TAB_LABELS[id] || id} down`}
                    onClick={() => moveTab(idx, 1)}
                  >
                    <ArrowDown />
                  </Button>
                </div>
              </li>
            ))}
          </ul>
          {inactiveTabs.length > 0 && (
            <div className="flex flex-col gap-1.5 pt-1">
              <span className="text-xs text-muted-foreground">Hidden tabs</span>
              <div className="flex flex-wrap gap-2">
                {inactiveTabs.map((id) => (
                  <label
                    key={id}
                    className="flex min-h-11 cursor-pointer items-center gap-2 rounded-lg border border-dashed border-border px-3 text-sm text-muted-foreground"
                  >
                    <Switch
                      checked={false}
                      disabled={disabled}
                      aria-label={`Enable ${TAB_LABELS[id] || id} tab`}
                      onCheckedChange={(on) => toggleTab(id, on)}
                    />
                    {TAB_LABELS[id] || id}
                  </label>
                ))}
              </div>
            </div>
          )}
        </div>
      )}
    </div>
  );
};

interface HiddenMenuEditorProps {
  hidden: I.BuiltInMenuItemId[];
  disabled: boolean;
  error?: string;
  onChange: (next: I.BuiltInMenuItemId[]) => void;
}

export const HiddenMenuEditor = ({
  hidden,
  disabled,
  error,
  onChange,
}: HiddenMenuEditorProps) => {
  const toggle = (item: I.BuiltInMenuItemId, shouldHide: boolean) => {
    const next = shouldHide
      ? Array.from(new Set([...hidden, item]))
      : hidden.filter((id) => id !== item);
    onChange(next);
  };

  return (
    <div className="flex flex-col gap-2.5">
      <FieldDocLink settingKey="ui.hiddenMenuItems" error={error} />
      <div className="grid grid-cols-1 gap-1.5 sm:grid-cols-2">
        {(HIDDEN_MENU_ITEMS as I.BuiltInMenuItemId[]).map((item) => {
          const isHidden = hidden.includes(item);
          return (
            <label
              key={item}
              className="flex min-h-11 cursor-pointer items-center justify-between gap-2 rounded-lg border border-border/70 px-3 text-sm"
            >
              <span className="flex flex-col">
                <span>{MENU_ITEM_LABELS[item] || item}</span>
                <code className="font-mono text-[11px] text-muted-foreground">
                  {item}
                </code>
              </span>
              <span className="flex items-center gap-2">
                <span className="text-xs text-muted-foreground">
                  {isHidden ? 'Hidden' : 'Shown'}
                </span>
                <Switch
                  checked={isHidden}
                  disabled={disabled}
                  aria-label={`Hide ${item}`}
                  onCheckedChange={(on) => toggle(item, on)}
                />
              </span>
            </label>
          );
        })}
      </div>
    </div>
  );
};
