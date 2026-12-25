import { randomId } from './protocol.ts';
import type { Atom } from './protocol.ts';
import { REDACTED, Scrubber } from './redact.ts';

const MAX_ATOMS = 5000;
const MAX_CHILDREN = 500;

export class AtomRegistry {
  readonly #values = new Map<string, unknown>();
  readonly #scrubber: Scrubber;

  constructor(scrubber: Scrubber = new Scrubber()) {
    this.#scrubber = scrubber;
  }

  /** `value` as the property `key` of an object. */
  #child(key: string, value: unknown): Atom {
    return this.toAtom(value != null && this.#scrubber.isSecret(key) ? REDACTED : value);
  }

  toAtom(value: unknown): Atom {
    const id = randomId();
    if (value === null) {
      return { id, type: 'null', value: null };
    }
    if (value === undefined) {
      return { id, type: 'undefined', value: 'undefined' };
    }
    if (typeof value === 'boolean') {
      return { id, type: 'boolean', value };
    }
    if (typeof value === 'number') {
      if (Number.isNaN(value) || !Number.isFinite(value)) {
        return { id, type: 'number', value: String(value) };
      }
      return { id, type: 'number', value };
    }
    if (typeof value === 'bigint') {
      return { id, type: 'bigint', value: `${value}n` };
    }
    if (typeof value === 'string') {
      return { id, type: 'string', value: this.#scrubber.text(value) };
    }
    if (value instanceof Error) {
      const text = value.stack ?? `${value.name}: ${value.message}`;
      return { id, type: 'error', value: this.#scrubber.text(text) };
    }
    if (typeof value === 'object') {
      const atomId = randomId();
      this.#remember(atomId, value);
      return {
        id,
        type: 'atom',
        __atomId: atomId,
        value: previewOf(value, this.#scrubber),
      };
    }
    return { id, type: 'string', value: this.#scrubber.text(String(value)) };
  }

  resolveDetail(atomId: string): Record<string, Atom> {
    const target = this.#values.get(atomId);
    if (target === undefined || target === null || typeof target !== 'object') {
      return {};
    }
    const result: Record<string, Atom> = {};
    if (Array.isArray(target)) {
      const limit = Math.min(target.length, MAX_CHILDREN);
      for (let i = 0; i < limit; i += 1) {
        result[String(i)] = this.toAtom(target[i]);
      }
      return result;
    }
    const entries = Object.entries(target as Record<string, unknown>);
    const limit = Math.min(entries.length, MAX_CHILDREN);
    for (let i = 0; i < limit; i += 1) {
      const [key, val] = entries[i];
      result[key] = this.#child(key, val);
    }
    return result;
  }

  #remember(atomId: string, value: unknown): void {
    this.#values.set(atomId, value);
    if (this.#values.size > MAX_ATOMS) {
      const oldest = this.#values.keys().next().value;
      if (oldest !== undefined) {
        this.#values.delete(oldest);
      }
    }
  }
}

function previewOf(value: object, scrubber: Scrubber): string {
  if (Array.isArray(value)) {
    const sample = value
      .slice(0, 5)
      .map((item) => scalarPreview(item, scrubber))
      .join(', ');
    const suffix = value.length > 5 ? ', …' : '';
    return `(${value.length}) [${sample}${suffix}]`;
  }
  const entries = Object.entries(value as Record<string, unknown>);
  const sample = entries
    .slice(0, 4)
    .map(([k, v]) => `${k}: ${v != null && scrubber.isSecret(k) ? REDACTED : scalarPreview(v, scrubber)}`)
    .join(', ');
  const suffix = entries.length > 4 ? ', …' : '';
  return `{${sample}${suffix}}`;
}

function scalarPreview(value: unknown, scrubber: Scrubber): string {
  if (value === null) return 'null';
  if (value === undefined) return 'undefined';
  if (typeof value === 'string') return JSON.stringify(scrubber.text(value));
  if (typeof value === 'number' || typeof value === 'boolean') {
    return String(value);
  }
  if (typeof value === 'bigint') return `${value}n`;
  if (Array.isArray(value)) return `Array(${value.length})`;
  if (typeof value === 'object') return '{…}';
  return scrubber.text(String(value));
}
