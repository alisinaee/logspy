import { isDemo } from '@/utils/constants';
import schemaJson from '@/generated/settings-schema.json';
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
