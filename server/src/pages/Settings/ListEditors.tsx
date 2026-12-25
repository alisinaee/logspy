import { FormEvent, useState } from 'react';
import { Plus, X } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { RadioGroup, RadioGroupItem } from '@/components/ui/radio-group';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { FieldDocLink, SCHEMA_MAP } from './FieldDocLink';
import { MAX_BODY_BYTES, nameProblem } from './settings-model';

const NAME_PROBLEM_TEXT: Record<string, string> = {
  empty: 'Type a name first.',
  long: 'Use 64 characters or fewer.',
  chars: 'Use only letters, digits, _ . and -',
  duplicate: 'Already in the list.',
  full: 'Maximum of 100 entries reached.',
};

interface NameListEditorProps {
  settingKey: string;
  names: string[];
  placeholder: string;
  disabled: boolean;
  error?: string;
  onChange: (next: string[]) => void;
}

export const NameListEditor = ({
  settingKey,
  names,
  placeholder,
  disabled,
  error,
  onChange,
}: NameListEditorProps) => {
  const [input, setInput] = useState('');
  const [problem, setProblem] = useState<string | null>(null);

  const handleAdd = (event: FormEvent) => {
    event.preventDefault();
    const trimmed = input.trim();
    const err = nameProblem(trimmed, names);
    if (err) {
      setProblem(err);
      return;
    }
    setProblem(null);
    setInput('');
    onChange([...names, trimmed]);
  };

  return (
    <div className="flex flex-col gap-2.5">
      <FieldDocLink settingKey={settingKey} error={error} />
      {names.length > 0 ? (
        <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
          {names.map((name) => (
            <li
              key={name}
              className="flex max-w-full items-center rounded-lg bg-muted pl-3"
            >
              <code className="min-w-0 break-all font-mono text-xs">
                {name}
              </code>
              <Button
                type="button"
                variant="ghost"
                size="icon-touch"
                disabled={disabled}
                aria-label={`Remove ${name}`}
                onClick={() => onChange(names.filter((item) => item !== name))}
              >
                <X />
              </Button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-xs text-muted-foreground">None added.</p>
      )}
      <form onSubmit={handleAdd} className="flex gap-2">
        <Input
          placeholder={placeholder}
          aria-label={placeholder}
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          disabled={disabled}
          value={input}
          onChange={(e) => {
            setInput(e.target.value);
            if (problem) setProblem(null);
          }}
          className="h-11 min-w-0 flex-1 font-mono"
        />
        <Button
          type="submit"
          variant="outline"
          size="touch"
          disabled={disabled}
        >
          <Plus />
          Add
        </Button>
      </form>
      {problem && (
        <p role="alert" className="m-0 text-xs text-destructive">
          {NAME_PROBLEM_TEXT[problem] || problem}
        </p>
      )}
    </div>
  );
};

interface UrlListEditorProps {
  settingKey: string;
  items: string[];
  placeholder: string;
  disabled: boolean;
  error?: string;
  onChange: (next: string[]) => void;
}

export const UrlListEditor = ({
  settingKey,
  items,
  placeholder,
  disabled,
  error,
  onChange,
}: UrlListEditorProps) => {
  const [input, setInput] = useState('');
  const [problem, setProblem] = useState<string | null>(null);

  const handleAdd = (event: FormEvent) => {
    event.preventDefault();
    const trimmed = input.trim();
    if (!trimmed) {
      setProblem('Enter a URL substring.');
      return;
    }
    if (trimmed.length > 200) {
      setProblem('Must be 200 characters or fewer.');
      return;
    }
    if (items.includes(trimmed)) {
      setProblem('Already in the list.');
      return;
    }
    if (items.length >= 100) {
      setProblem('Maximum of 100 entries reached.');
      return;
    }
    setProblem(null);
    setInput('');
    onChange([...items, trimmed]);
  };

  return (
    <div className="flex flex-col gap-2.5">
      <FieldDocLink settingKey={settingKey} error={error} />
      {items.length > 0 ? (
        <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
          {items.map((item) => (
            <li
              key={item}
              className="flex max-w-full items-center rounded-lg bg-muted pl-3"
            >
              <code className="min-w-0 break-all font-mono text-xs">
                {item}
              </code>
              <Button
                type="button"
                variant="ghost"
                size="icon-touch"
                disabled={disabled}
                aria-label={`Remove ${item}`}
                onClick={() => onChange(items.filter((x) => x !== item))}
              >
                <X />
              </Button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-xs text-muted-foreground">None added.</p>
      )}
      <form onSubmit={handleAdd} className="flex gap-2">
        <Input
          placeholder={placeholder}
          aria-label={placeholder}
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          disabled={disabled}
          value={input}
          onChange={(e) => {
            setInput(e.target.value);
            if (problem) setProblem(null);
          }}
          className="h-11 min-w-0 flex-1 font-mono"
        />
        <Button
          type="submit"
          variant="outline"
          size="touch"
          disabled={disabled}
        >
          <Plus />
          Add
        </Button>
      </form>
      {problem && (
        <p role="alert" className="m-0 text-xs text-destructive">
          {problem}
        </p>
      )}
    </div>
  );
};

interface BodyLimitEditorProps {
  settingKey: string;
  valueBytes: number | null;
  disabled: boolean;
  error?: string;
  onChange: (next: number | null) => void;
}

export const BodyLimitEditor = ({
  settingKey,
  valueBytes,
  disabled,
  error,
  onChange,
}: BodyLimitEditorProps) => {
  const isLimited = valueBytes !== null;
  const kbValue =
    valueBytes === null
      ? '200'
      : String(Number((valueBytes / 1024).toFixed(2)));
  const [text, setText] = useState(kbValue);
  const [localError, setLocalError] = useState<string | null>(null);

  const handleMode = (mode: string) => {
    setLocalError(null);
    if (mode === 'app') {
      onChange(null);
      return;
    }
    const parsed = Number(text);
    if (
      Number.isFinite(parsed) &&
      parsed >= 0 &&
      parsed * 1024 <= MAX_BODY_BYTES
    ) {
      onChange(Math.round(parsed * 1024));
    } else {
      setText('200');
      onChange(200 * 1024);
    }
  };

  const handleInput = (raw: string) => {
    setText(raw);
    const trimmed = raw.trim();
    if (!/^\d+(\.\d+)?$/.test(trimmed)) {
      setLocalError('Enter a number from 0 to 2048 KB.');
      return;
    }
    const bytes = Math.round(Number(trimmed) * 1024);
    if (bytes > MAX_BODY_BYTES) {
      setLocalError('Maximum is 2048 KB (2 MB).');
      return;
    }
    setLocalError(null);
    onChange(bytes);
  };

  return (
    <div className="flex flex-col gap-2">
      <FieldDocLink
        settingKey={settingKey}
        error={error || localError || undefined}
      />
      <RadioGroup
        value={isLimited ? 'limit' : 'app'}
        disabled={disabled}
        onValueChange={handleMode}
        className="flex flex-wrap gap-4"
      >
        <label className="flex min-h-11 cursor-pointer items-center gap-2 text-sm">
          <RadioGroupItem value="app" />
          App default
        </label>
        <label className="flex min-h-11 cursor-pointer items-center gap-2 text-sm">
          <RadioGroupItem value="limit" />
          Set limit
        </label>
      </RadioGroup>
      {isLimited && (
        <div className="flex flex-wrap items-center gap-2">
          <Input
            type="text"
            inputMode="decimal"
            aria-label={`${settingKey} KB`}
            disabled={disabled}
            value={
              valueBytes === null
                ? ''
                : text.trim() !== '' &&
                  Math.round(Number(text) * 1024) === valueBytes
                ? text
                : String(Number((valueBytes / 1024).toFixed(2)))
            }
            onChange={(e) => handleInput(e.target.value)}
            className="h-11 max-w-40 font-mono"
          />
          <span className="text-xs text-muted-foreground">
            KB ({valueBytes.toLocaleString()} bytes · max 2048 KB)
          </span>
        </div>
      )}
    </div>
  );
};

interface UrlLimitsEditorProps {
  settingKey: string;
  limits: Record<string, number>;
  disabled: boolean;
  error?: string;
  onChange: (next: Record<string, number>) => void;
}

export const UrlLimitsEditor = ({
  settingKey,
  limits,
  disabled,
  error,
  onChange,
}: UrlLimitsEditorProps) => {
  const [pattern, setPattern] = useState('');
  const [kb, setKb] = useState('64');
  const [problem, setProblem] = useState<string | null>(null);

  const entries = Object.entries(limits);

  const handleAdd = (event: FormEvent) => {
    event.preventDefault();
    const trimmed = pattern.trim();
    const kbTrim = kb.trim();
    if (!trimmed) {
      setProblem('Enter a URL substring such as /export.');
      return;
    }
    if (!/^\d+(\.\d+)?$/.test(kbTrim)) {
      setProblem('Enter a valid KB number (0 to 2048).');
      return;
    }
    const bytes = Math.round(Number(kbTrim) * 1024);
    if (bytes > MAX_BODY_BYTES) {
      setProblem('Limit cannot exceed 2048 KB.');
      return;
    }
    if (!(trimmed in limits) && entries.length >= 50) {
      setProblem('At most 50 URL limits allowed.');
      return;
    }
    setProblem(null);
    setPattern('');
    onChange({ ...limits, [trimmed]: bytes });
  };

  return (
    <div className="flex flex-col gap-2.5">
      <FieldDocLink settingKey={settingKey} error={error} />
      {entries.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {entries.map(([key, bytes]) => (
            <li
              key={key}
              className="flex flex-wrap items-center justify-between gap-2 rounded-lg bg-muted px-3 py-1.5"
            >
              <code className="min-w-0 break-all font-mono text-xs">{key}</code>
              <div className="flex items-center gap-2">
                <span className="text-xs text-muted-foreground">
                  {Number((bytes / 1024).toFixed(2))} KB
                </span>
                <Button
                  type="button"
                  variant="ghost"
                  size="icon-touch"
                  disabled={disabled}
                  aria-label={`Remove ${key}`}
                  onClick={() => {
                    const next = { ...limits };
                    delete next[key];
                    onChange(next);
                  }}
                >
                  <X />
                </Button>
              </div>
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-xs text-muted-foreground">
          No per-URL overrides.
        </p>
      )}
      <form onSubmit={handleAdd} className="flex flex-col gap-2 sm:flex-row">
        <Input
          placeholder="/export"
          aria-label="URL substring"
          disabled={disabled}
          value={pattern}
          onChange={(e) => {
            setPattern(e.target.value);
            if (problem) setProblem(null);
          }}
          className="h-11 min-w-0 flex-1 font-mono"
        />
        <Input
          placeholder="KB"
          inputMode="decimal"
          aria-label="Limit in KB"
          disabled={disabled}
          value={kb}
          onChange={(e) => {
            setKb(e.target.value);
            if (problem) setProblem(null);
          }}
          className="h-11 w-full font-mono sm:w-28"
        />
        <Button
          type="submit"
          variant="outline"
          size="touch"
          disabled={disabled}
        >
          <Plus />
          Add
        </Button>
      </form>
      {problem && (
        <p role="alert" className="m-0 text-xs text-destructive">
          {problem}
        </p>
      )}
    </div>
  );
};

interface TriStateToggleProps {
  settingKey: string;
  value: boolean | null;
  disabled: boolean;
  error?: string;
  onChange: (next: boolean | null) => void;
}

export const TriStateToggle = ({
  settingKey,
  value,
  disabled,
  error,
  onChange,
}: TriStateToggleProps) => {
  const current = value === null ? 'default' : value ? 'on' : 'off';
  const options: Array<{ id: string; label: string; next: boolean | null }> = [
    { id: 'default', label: 'App default', next: null },
    { id: 'on', label: 'On', next: true },
    { id: 'off', label: 'Off', next: false },
  ];

  return (
    <div className="flex flex-col gap-2 border-b border-border/60 pb-3 last:border-b-0 last:pb-0">
      <div className="flex flex-col gap-2 sm:flex-row sm:items-start sm:justify-between">
        <FieldDocLink
          settingKey={settingKey}
          error={error}
          className="min-w-0 flex-1"
        />
        <div
          role="group"
          aria-label={SCHEMA_MAP.get(settingKey)?.label ?? settingKey}
          className="inline-flex shrink-0 self-start overflow-hidden rounded-lg border border-border bg-muted/40 p-0.5"
        >
          {options.map((opt) => {
            const active = current === opt.id;
            return (
              <Button
                key={opt.id}
                type="button"
                size="touch"
                variant={active ? 'default' : 'ghost'}
                disabled={disabled}
                aria-pressed={active}
                onClick={() => onChange(opt.next)}
                className="px-3 text-xs"
              >
                {opt.label}
              </Button>
            );
          })}
        </div>
      </div>
    </div>
  );
};

interface KeyValueOption {
  key: string;
  defaultValue: string;
}

interface KeyValueMapEditorProps {
  settingKey: string;
  values: Record<string, string>;
  supportedKeys: KeyValueOption[];
  maxItems: number;
  maxValueLength: number;
  disabled: boolean;
  error?: string;
  onChange: (next: Record<string, string>) => void;
}

export const KeyValueMapEditor = ({
  settingKey,
  values,
  supportedKeys,
  maxItems,
  maxValueLength,
  disabled,
  error,
  onChange,
}: KeyValueMapEditorProps) => {
  const [selectedKey, setSelectedKey] = useState(
    supportedKeys[0]?.key || '__custom__',
  );
  const [customKey, setCustomKey] = useState('');
  const [val, setVal] = useState('');
  const [problem, setProblem] = useState<string | null>(null);

  const entries = Object.entries(values);

  const handleAdd = (event: FormEvent) => {
    event.preventDefault();
    const targetKey =
      selectedKey === '__custom__' ? customKey.trim() : selectedKey;
    if (!targetKey || targetKey.length > 64) {
      setProblem('Key must be 1 to 64 characters.');
      return;
    }
    if (val.length > maxValueLength) {
      setProblem(`Value must be ${maxValueLength} characters or fewer.`);
      return;
    }
    if (!(targetKey in values) && entries.length >= maxItems) {
      setProblem(`At most ${maxItems} overrides allowed.`);
      return;
    }
    setProblem(null);
    onChange({ ...values, [targetKey]: val });
    setVal('');
    if (selectedKey === '__custom__') setCustomKey('');
  };

  return (
    <div className="flex flex-col gap-2.5">
      <FieldDocLink settingKey={settingKey} error={error} />
      {entries.length > 0 ? (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {entries.map(([k, v]) => (
            <li
              key={k}
              className="flex flex-wrap items-center gap-2 rounded-lg bg-muted px-3 py-1.5"
            >
              <code className="shrink-0 font-mono text-xs text-primary-text">
                {k}
              </code>
              <span className="min-w-0 flex-1 break-words text-sm">{v}</span>
              <Button
                type="button"
                variant="ghost"
                size="icon-touch"
                disabled={disabled}
                aria-label={`Remove ${k}`}
                onClick={() => {
                  const next = { ...values };
                  delete next[k];
                  onChange(next);
                }}
              >
                <X />
              </Button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-xs text-muted-foreground">No overrides set.</p>
      )}
      <form onSubmit={handleAdd} className="flex flex-col gap-2 sm:flex-row">
        <Select
          value={selectedKey}
          onValueChange={(next) => {
            if (next) setSelectedKey(next);
            setProblem(null);
          }}
          disabled={disabled}
        >
          <SelectTrigger className="w-full data-[size=default]:h-11 sm:w-48">
            <SelectValue>
              {selectedKey === '__custom__' ? 'Custom key…' : selectedKey}
            </SelectValue>
          </SelectTrigger>
          <SelectContent>
            {supportedKeys.map((item) => (
              <SelectItem key={item.key} value={item.key}>
                {item.key}
              </SelectItem>
            ))}
            <SelectItem value="__custom__">Custom key…</SelectItem>
          </SelectContent>
        </Select>
        {selectedKey === '__custom__' && (
          <Input
            placeholder="Custom key"
            disabled={disabled}
            value={customKey}
            onChange={(e) => setCustomKey(e.target.value)}
            className="h-11 font-mono sm:w-40"
          />
        )}
        <Input
          placeholder={
            supportedKeys.find((item) => item.key === selectedKey)
              ?.defaultValue || 'Replacement text'
          }
          disabled={disabled}
          value={val}
          onChange={(e) => {
            setVal(e.target.value);
            if (problem) setProblem(null);
          }}
          className="h-11 min-w-0 flex-1"
        />
        <Button
          type="submit"
          variant="outline"
          size="touch"
          disabled={disabled}
        >
          <Plus />
          Add
        </Button>
      </form>
      {problem && (
        <p role="alert" className="m-0 text-xs text-destructive">
          {problem}
        </p>
      )}
    </div>
  );
};
