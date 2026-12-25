import type { WireMessage } from './protocol.ts';

export class HistoryBuffer {
  readonly #maxItems: number;
  readonly #items: Array<{ id: string; message: WireMessage }> = [];

  constructor(maxItems = 5000) {
    this.#maxItems = maxItems;
  }

  get length(): number {
    return this.#items.length;
  }

  push(message: WireMessage): void {
    const rawId = message.data.id;
    const id = typeof rawId === 'string' ? rawId : '';
    this.#items.push({ id, message });
    if (this.#items.length > this.#maxItems) {
      this.#items.shift();
    }
  }

  since(latestId?: string): WireMessage[] {
    if (!latestId) {
      return this.#items.map((entry) => entry.message);
    }
    const index = this.#items.findIndex((entry) => entry.id === latestId);
    if (index === -1) {
      return this.#items.map((entry) => entry.message);
    }
    return this.#items.slice(index + 1).map((entry) => entry.message);
  }

  clear(): void {
    this.#items.length = 0;
  }
}
