/** Tour progress, kept for the visit. */
const KEY = 'logspy-demo-tour';

export interface Progress {
  current: number;
  done: Record<string, string>;
}

export function loadProgress(): Progress {
  try {
    const saved = JSON.parse(sessionStorage.getItem(KEY) ?? 'null');
    if (saved && typeof saved.current === 'number') return saved;
  } catch {
    /* blocked storage: start fresh */
  }
  return { current: 0, done: {} };
}

export function saveProgress(p: Progress): void {
  try {
    sessionStorage.setItem(KEY, JSON.stringify(p));
  } catch {
    /* ignore */
  }
}
