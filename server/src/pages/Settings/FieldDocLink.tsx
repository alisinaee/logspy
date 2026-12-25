import { ExternalLink } from 'lucide-react';
import { isDemo } from '@/utils/constants';
import schemaJson from '@/generated/settings-schema.json';
import { AppLimitBadge } from './AppLimitBadge';
import { appLimitNote } from './app-limit';
import { fieldDocHash } from './docs-url';

export interface SettingsSchemaField {
  key: string;
  group: string;
  label: string;
  type: string;
  default: unknown;
  applies: 'live' | 'next_start' | string;
  security: 'app_limit_wins' | 'panel_decides' | string;
  description: string;
  cliExample: string;
  docsAnchor: string;
  options?: string[];
  min?: number;
  max?: number;
  maxItems?: number;
  maxLength?: number;
}

export const RULE =
  "What the app's own code limits, the panel cannot open. Everything else the panel decides.";

export const STRING_DEFAULTS: Record<string, string> =
  schemaJson.stringDefaults;

export const SCHEMA_FIELDS = schemaJson.settings as SettingsSchemaField[];
export const SCHEMA_GROUPS = schemaJson.groups as Array<{
  id: string;
  title: string;
  summary: string;
}>;
export const SCHEMA_MAP = new Map<string, SettingsSchemaField>(
  SCHEMA_FIELDS.map((field) => [field.key, field]),
);

const REAL_DOCS_BASE = 'https://alisinaee.github.io/logspy/docs/';

export function getDocsBaseUrl(): string {
  return isDemo ? '../docs/' : REAL_DOCS_BASE;
}

export function getSettingsReferenceUrl(): string {
  return `${getDocsBaseUrl()}#settings-reference`;
}

export function getFieldDocUrl(field?: SettingsSchemaField): string {
  return `${getDocsBaseUrl()}${fieldDocHash(field)}`;
}

export function getLabDocsUrl(): string {
  return `${getDocsBaseUrl()}#lab`;
}

const defaultText = (value: unknown) => {
  if (value === null) return 'not set, the app decides';
  if (Array.isArray(value))
    return value.length ? value.join(', ') : 'none added';
  if (typeof value === 'object') return 'none';
  return String(value);
};

interface FieldDocLinkProps {
  settingKey: string;
  error?: string;
  className?: string;
  htmlFor?: string;
}

export const FieldDocLink = ({
  settingKey,
  error,
  className = '',
  htmlFor,
}: FieldDocLinkProps) => {
  const field = SCHEMA_MAP.get(settingKey);
  if (!field) return null;

  const note = appLimitNote(field);
  const docUrl = getFieldDocUrl(field);

  const labelNode = htmlFor ? (
    <label htmlFor={htmlFor} className="text-sm font-medium text-foreground">
      {field.label}
    </label>
  ) : (
    <span className="text-sm font-medium text-foreground">{field.label}</span>
  );

  return (
    <div className={`flex flex-col gap-1 ${className}`}>
      <div className="flex flex-wrap items-center gap-1.5">
        {labelNode}
        {note && <AppLimitBadge note={note} />}
        <a
          href={docUrl}
          target="_blank"
          rel="noreferrer"
          className="ml-auto inline-flex min-h-11 min-w-11 items-center justify-end gap-1 text-xs text-primary-text hover:underline"
          aria-label={`Docs for ${field.label}`}
        >
          <span>Docs</span>
          <ExternalLink className="size-3" />
        </a>
      </div>
      <p className="m-0 text-xs text-muted-foreground">{field.description}</p>
      <p className="m-0 text-xs text-muted-foreground">
        Default: {defaultText(field.default)}. Applies:{' '}
        {field.applies === 'live' ? 'without a restart' : 'at the next start'}.
      </p>
      <code className="m-0 break-all font-mono text-[11px] text-muted-foreground/80">
        {field.key}
      </code>
      {error && (
        <p role="alert" className="m-0 text-xs text-destructive">
          {error}
        </p>
      )}
    </div>
  );
};
