/**
 * Loads the example app into the phone and says how far it got. The page
 * downloads the app's large files itself, so the bar counts real bytes, and
 * then starts the frame, which reads them from the browser's cache.
 */
import app from 'virtual:logspy-app';

const TIMEOUT = 60_000;
const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;

/** The same choice Flutter's loader makes between its two CanvasKit builds. */
const chromium =
  (navigator.vendor === 'Google Inc.' || navigator.userAgent.includes('Edg/')) &&
  'ImageDecoder' in window &&
  'v8BreakIterator' in Intl;

const files = app.files.filter((f) => f.variant === undefined || f.variant === (chromium ? 'chromium' : 'full'));

export interface PhoneEvents {
  /** True while the phone is blank. */
  loading(on: boolean): void;
  /** The network is free for other things. */
  downloaded(): void;
}

let run = 0;
let activeReady: (() => void) | null = null;

/** Dismiss the loading screen as soon as the app connects to the demo relay. */
export function markPhoneReady(): void {
  activeReady?.();
}

async function download(onProgress: (fraction: number) => void): Promise<void> {
  const total = files.reduce((sum, f) => sum + f.size, 0);
  let received = 0;
  await Promise.all(
    files.map(async (f) => {
      const res = await fetch(f.url);
      if (!res.ok || !res.body) throw new Error(`${f.url}: HTTP ${res.status}`);
      const reader = res.body.getReader();
      for (;;) {
        const { done, value } = await reader.read();
        if (done) return;
        received += value.length;
        onProgress(Math.min(1, received / total));
      }
    }),
  );
}

/** Whether Flutter has drawn its first frame. */
function painted(frame: HTMLIFrameElement): boolean {
  try {
    const root = frame.contentDocument?.querySelector('flt-glass-pane')?.shadowRoot;
    return Boolean(root?.querySelector('flt-scene-host flt-scene > *'));
  } catch {
    return false;
  }
}

// Each phone is a new device, so it must not come back to the room of the last one.
function forgetRooms(): void {
  try {
    for (const key of Object.keys(sessionStorage)) {
      if (key.startsWith('logspy.room.')) sessionStorage.removeItem(key);
    }
  } catch {
    // Storage is blocked, so no room is remembered.
  }
}

export async function loadPhone(frame: HTMLIFrameElement, url: string, events: PhoneEvents): Promise<void> {
  const mine = ++run;
  const box = $('phone-loading');
  const bar = $<HTMLProgressElement>('phone-progress');
  const status = $('phone-status');
  const retry = $<HTMLButtonElement>('phone-retry');

  box.hidden = false;
  box.dataset.failed = 'false';
  retry.hidden = true;
  retry.onclick = () => void loadPhone(frame, url, events);
  $('phone-heading').textContent = 'Starting the app';
  status.textContent = files.length ? 'Downloading, 0%' : 'Downloading';
  if (files.length) bar.value = 0;
  else bar.removeAttribute('value');
  frame.src = 'about:blank';
  events.loading(true);

  let poll = 0;
  let finished = false;
  const finishReady = () => {
    if (mine !== run || finished) return;
    finished = true;
    activeReady = null;
    clearInterval(poll);
    clearTimeout(timeout);
    box.hidden = true;
    events.loading(false);
  };
  activeReady = finishReady;
  const fail = (why: string) => {
    if (mine !== run || finished) return;
    finished = true;
    activeReady = null;
    clearInterval(poll);
    box.dataset.failed = 'true';
    $('phone-heading').textContent = 'The app did not start';
    status.textContent = why;
    retry.hidden = false;
    events.downloaded();
  };
  const timeout = setTimeout(() => fail('It took more than a minute. Check your connection.'), TIMEOUT);

  try {
    await download((fraction) => {
      if (mine !== run) return;
      bar.value = fraction;
      status.textContent = `Downloading, ${Math.floor(fraction * 100)}%`;
    });
  } catch {
    clearTimeout(timeout);
    return fail('A download failed. Check your connection.');
  }
  if (mine !== run || box.dataset.failed === 'true') return clearTimeout(timeout);

  status.textContent = 'Opening';
  bar.removeAttribute('value');
  forgetRooms();
  frame.src = url;
  events.downloaded();
  poll = window.setInterval(() => {
    if (mine !== run) return clearInterval(poll);
    if (!painted(frame)) return;
    finishReady();
  }, 150);
}
