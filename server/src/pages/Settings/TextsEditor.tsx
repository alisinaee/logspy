import { memo, useMemo, useRef, useState } from 'react';
import { Download, RotateCcw, Upload } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { downloadText } from './download';
import { FieldDocLink, STRING_DEFAULTS } from './FieldDocLink';
import {
  MAX_STRING_OVERRIDES,
  MAX_STRING_OVERRIDE_LENGTH,
  PERSIAN_STRING_PRESET,
  QA_STRING_PRESET,
} from './settings-model';
import {
  exportTexts,
  importTexts,
  listTexts,
  missingPlaceholders,
  setText,
} from './texts-model';

const PAGE = 30;

interface RowProps {
  name: string;
  english: string | undefined;
  value: string | undefined;
  disabled: boolean;
  onSet: (name: string, value: string) => void;
}

const TextRow = memo(({ name, english, value, disabled, onSet }: RowProps) => {
  const id = `text-${name}`;
  const missing =
    value === undefined ? [] : missingPlaceholders(english ?? '', value);
  return (
    <li className="flex flex-col gap-1 border-b border-border/60 pb-3 last:border-b-0">
      <div className="flex flex-wrap items-center gap-2">
        <label htmlFor={id} className="break-all font-mono text-xs">
          {name}
        </label>
        {value !== undefined && (
          <span className="text-xs text-primary-text">Changed</span>
        )}
      </div>
      <p
        id={`${id}-en`}
        className="m-0 break-words text-xs text-muted-foreground"
      >
        {english === undefined
          ? 'Unknown text: the server refuses it. Reset it to remove it.'
          : `English: ${english}`}
      </p>
      <div className="flex gap-2">
        <Input
          id={id}
          dir="auto"
          aria-describedby={`${id}-en`}
          placeholder={english}
          maxLength={MAX_STRING_OVERRIDE_LENGTH}
          disabled={disabled}
          value={value ?? ''}
          onChange={(e) => onSet(name, e.target.value)}
          className="h-11 min-w-0 flex-1"
        />
        <Button
          type="button"
          variant="ghost"
          size="icon-touch"
          aria-label={`Reset ${name}`}
          disabled={disabled || value === undefined}
          onClick={() => onSet(name, '')}
        >
          <RotateCcw />
        </Button>
      </div>
      {missing.length > 0 && (
        <p role="status" className="m-0 text-xs text-warning">
          Missing {missing.join(' ')}: that value will not be shown.
        </p>
      )}
    </li>
  );
});

interface TextsEditorProps {
  overrides: Record<string, string>;
  disabled: boolean;
  error?: string;
  onChange: (next: Record<string, string>) => void;
  onPersian: () => void;
}

export const TextsEditor = ({
  overrides,
  disabled,
  error,
  onChange,
  onPersian,
}: TextsEditorProps) => {
  const [query, setQuery] = useState('');
  const [shown, setShown] = useState(PAGE);
  const [revision, setRevision] = useState(0);
  const [report, setReport] = useState('');
  const fileRef = useRef<HTMLInputElement | null>(null);
  const latest = useRef({ overrides, onChange });
  latest.current = { overrides, onChange };

  // Sorted on search and bulk changes only, so a row never moves while typed in.
  const names = useMemo(
    () => listTexts(STRING_DEFAULTS, latest.current.overrides, query),
    [query, revision],
  );
  const [onSet] = useState(() => (name: string, value: string) => {
    latest.current.onChange(setText(latest.current.overrides, name, value));
  });

  const bulk = (change: () => void) => {
    change();
    setRevision((v) => v + 1);
  };

  const importFile = async (file?: File) => {
    if (!file) return;
    const result = importTexts(
      STRING_DEFAULTS,
      latest.current.overrides,
      await file.text().catch(() => ''),
    );
    if (fileRef.current) fileRef.current.value = '';
    if (!result.overrides) {
      setReport(result.error ?? '');
      return;
    }
    const skipped = result.skipped?.length
      ? ` Skipped: ${result.skipped.join(', ')}.`
      : '';
    setReport(`Imported into the draft.${skipped}`);
    bulk(() => onChange(result.overrides as Record<string, string>));
  };

  const count = Object.keys(overrides).length;

  return (
    <div className="flex flex-col gap-3">
      <FieldDocLink settingKey="strings.overrides" error={error} />
      <p className="m-0 text-xs text-muted-foreground">
        {count} of {MAX_STRING_OVERRIDES} texts changed, at most{' '}
        {MAX_STRING_OVERRIDE_LENGTH} characters each.
      </p>
      <div className="flex flex-wrap gap-2">
        <Button
          type="button"
          variant="outline"
          size="touch"
          disabled={disabled}
          onClick={() => bulk(onPersian)}
        >
          Apply Persian (RTL) preset
        </Button>
        <Button
          type="button"
          variant="outline"
          size="touch"
          disabled={disabled}
          onClick={() =>
            bulk(() =>
              onChange({ ...overrides, ...QA_STRING_PRESET.overrides }),
            )
          }
        >
          Apply QA preset
        </Button>
        <Button
          type="button"
          variant="outline"
          size="touch"
          onClick={() =>
            downloadText(
              'logspy-texts.json',
              exportTexts(STRING_DEFAULTS, overrides),
            )
          }
        >
          <Download />
          Export texts
        </Button>
        <Button
          type="button"
          variant="outline"
          size="touch"
          disabled={disabled}
          onClick={() => fileRef.current?.click()}
        >
          <Upload />
          Import texts
        </Button>
        <input
          ref={fileRef}
          type="file"
          accept="application/json,.json"
          aria-label="Texts JSON file"
          className="hidden"
          onChange={(e) => importFile(e.target.files?.[0])}
        />
      </div>
      {report && (
        <p role="status" className="m-0 break-words text-xs">
          {report}
        </p>
      )}
      <Input
        type="search"
        aria-label="Search texts"
        placeholder="Search texts"
        value={query}
        onChange={(e) => {
          setQuery(e.target.value);
          setShown(PAGE);
        }}
        className="h-11"
      />
      <ul className="m-0 flex list-none flex-col gap-3 p-0">
        {names.slice(0, shown).map((name) => (
          <TextRow
            key={name}
            name={name}
            english={(STRING_DEFAULTS as Record<string, string>)[name]}
            value={overrides[name]}
            disabled={disabled}
            onSet={onSet}
          />
        ))}
      </ul>
      {names.length === 0 && (
        <p className="m-0 text-sm text-muted-foreground">No text matches.</p>
      )}
      {names.length > shown && (
        <Button
          type="button"
          variant="outline"
          size="touch"
          onClick={() => setShown((v) => v + PAGE)}
        >
          Show more ({names.length - shown} left)
        </Button>
      )}
    </div>
  );
};

export const applyPersian = (
  strings: I.RemoteSettingsData['strings'],
): I.RemoteSettingsData['strings'] => ({
  textDirection: 'rtl',
  overrides: { ...strings.overrides, ...PERSIAN_STRING_PRESET.overrides },
  terms: { ...strings.terms, ...PERSIAN_STRING_PRESET.terms },
});
