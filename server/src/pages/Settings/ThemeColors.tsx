import { RotateCcw } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { contrastProblems, defaultColor, isHexColor } from './colors-model';
import { FieldDocLink } from './FieldDocLink';
import { THEME_COLOR_NAMES } from './settings-model';

interface Problem {
  text: string;
  on: string;
  ratio: number;
}

const label = (name: string) =>
  name.replace(/[A-Z]/g, (c) => ` ${c.toLowerCase()}`);

interface ThemeColorsProps {
  theme: I.RemoteSettingsData['theme'];
  disabled: boolean;
  error?: string;
  onChange: (colors: Record<string, string>) => void;
}

export const ThemeColors = ({
  theme,
  disabled,
  error,
  onChange,
}: ThemeColorsProps) => {
  const problems = contrastProblems(theme) as Problem[];

  const set = (name: string, value: string) => {
    const colors = { ...theme.colors };
    if (value) colors[name] = value;
    else delete colors[name];
    onChange(colors);
  };

  // Each pair is shown once: at its text colour when the panel set that one.
  const problemsAt = (name: string) =>
    problems.filter((p) =>
      p.text === name
        ? Boolean(theme.colors[p.text]) || !theme.colors[p.on]
        : p.on === name && !theme.colors[p.text],
    );

  return (
    <div className="flex flex-col gap-3">
      <FieldDocLink settingKey="theme.colors" error={error} />
      {theme.preset !== 'dark' && theme.preset !== 'light' && (
        <p className="m-0 text-xs text-muted-foreground">
          Contrast and unset swatches use LOGSPY&apos;s dark theme. The
          app&apos;s theme may differ.
        </p>
      )}
      <ul className="m-0 grid list-none grid-cols-1 gap-3 p-0 md:grid-cols-2">
        {(THEME_COLOR_NAMES as string[]).map((name) => {
          const value = theme.colors[name] ?? '';
          const shown = isHexColor(value) ? value : defaultColor(theme, name);
          return (
            <li key={name} className="flex min-w-0 flex-col gap-1">
              <label htmlFor={`color-${name}`} className="text-sm capitalize">
                {label(name)}
              </label>
              <div className="flex gap-2">
                <input
                  type="color"
                  aria-label={`Pick ${label(name)} colour`}
                  disabled={disabled}
                  value={shown.toLowerCase()}
                  onChange={(e) => set(name, e.target.value.toUpperCase())}
                  className="h-11 w-14 shrink-0 cursor-pointer rounded-lg border border-input bg-transparent p-1 disabled:opacity-50"
                />
                <Input
                  id={`color-${name}`}
                  placeholder="Not set"
                  maxLength={7}
                  spellCheck={false}
                  disabled={disabled}
                  aria-invalid={value !== '' && !isHexColor(value)}
                  value={value}
                  onChange={(e) => set(name, e.target.value.trim())}
                  className="h-11 min-w-0 flex-1 font-mono"
                />
                <Button
                  type="button"
                  variant="ghost"
                  size="icon-touch"
                  aria-label={`Reset ${label(name)}`}
                  disabled={disabled || value === ''}
                  onClick={() => set(name, '')}
                >
                  <RotateCcw />
                </Button>
              </div>
              {value !== '' && !isHexColor(value) && (
                <p className="m-0 text-xs text-destructive">Use #RRGGBB.</p>
              )}
              {problemsAt(name).map((p) => (
                <p
                  key={`${p.text}-${p.on}`}
                  role="status"
                  className="m-0 text-xs text-warning"
                >
                  Low contrast: {label(p.text)} on {label(p.on)} is{' '}
                  {(Math.floor(p.ratio * 10) / 10).toFixed(1)}:1, needs 4.5:1.
                </p>
              ))}
            </li>
          );
        })}
      </ul>
    </div>
  );
};
