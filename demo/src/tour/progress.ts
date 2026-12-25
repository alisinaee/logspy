/** Tour progress, kept for the visit. */
const KEY = 'logspy-demo-tour';

export interface Progress {
  current: number;
  done: Record<string, string>;
  skipped?: Record<string, boolean>;
}

export function loadProgress(): Progress {
  try {
    const saved = JSON.parse(sessionStorage.getItem(KEY) ?? 'null');
    if (saved && typeof saved.current === 'number') {
      return {
        current: saved.current,
        done: saved.done && typeof saved.done === 'object' ? saved.done : {},
        skipped: saved.skipped && typeof saved.skipped === 'object' ? saved.skipped : {},
      };
    }
  } catch {
    /* blocked storage: start fresh */
  }
  return { current: 0, done: {}, skipped: {} };
}

export function saveProgress(p: Progress): void {
  try {
    sessionStorage.setItem(KEY, JSON.stringify(p));
  } catch {
    /* ignore */
  }
}
