import './style.css';

type Device = 'iphone' | 'android';
type Tab = 'device' | 'panel';

const DEVICES: Device[] = ['iphone', 'android'];
const GUIDE_KEY = 'logspy-demo-guide-dismissed';
const FRAME = { iphone: { w: 414, h: 868 }, android: { w: 432, h: 935 } } as const;

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;

const phone = $<HTMLDivElement>('phone');
const stage = $<HTMLDivElement>('stage');
const frame = $<HTMLIFrameElement>('device-frame');
const openDevice = $<HTMLAnchorElement>('open-device');
const seg = $<HTMLDivElement>('device-seg');
const guide = $<HTMLDivElement>('guide');
const segButtons = Array.from(seg.querySelectorAll<HTMLButtonElement>('button'));
const tabButtons = Array.from(document.querySelectorAll<HTMLButtonElement>('[role="tab"]'));

const wide = window.matchMedia('(min-width: 1024px)');
const tiny = window.matchMedia('(max-width: 639.98px)');

let device: Device = 'iphone';

function readDevice(): Device {
  const value = new URLSearchParams(location.search).get('device');
  return DEVICES.includes(value as Device) ? (value as Device) : 'iphone';
}

function appUrl(d: Device): string {
  return `app/?device=${d}`;
}

function fit(): void {
  if (tiny.matches) {
    stage.style.removeProperty('--scale');
    return;
  }
  const { w, h } = FRAME[device];
  const cs = getComputedStyle(stage);
  const padY = parseFloat(cs.paddingTop) + parseFloat(cs.paddingBottom);
  const padX = parseFloat(cs.paddingLeft) + parseFloat(cs.paddingRight);
  let scale = Math.min(1, (stage.clientHeight - padY) / h);
  if (!wide.matches) scale = Math.min(scale, (stage.clientWidth - padX) / w);
  scale = Math.max(0.3, scale);
  stage.style.setProperty('--scale', scale.toFixed(4));
}

function setDevice(next: Device, reload: boolean): void {
  device = next;
  phone.dataset.device = next;
  (phone.parentElement as HTMLElement).dataset.device = next;
  openDevice.href = appUrl(next);
  segButtons.forEach((b) => {
    const on = b.dataset.device === next;
    b.setAttribute('aria-checked', String(on));
    b.tabIndex = on ? 0 : -1;
  });
  if (reload) {
    frame.src = appUrl(next);
    const url = new URL(location.href);
    url.searchParams.set('device', next);
    history.replaceState(null, '', url);
  }
  fit();
}

segButtons.forEach((b, i) => {
  b.addEventListener('click', () => setDevice(b.dataset.device as Device, true));
  b.addEventListener('keydown', (e) => {
    if (!['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(e.key)) return;
    e.preventDefault();
    const step = e.key === 'ArrowLeft' || e.key === 'ArrowUp' ? -1 : 1;
    const target = segButtons[(i + step + segButtons.length) % segButtons.length];
    target.focus();
    setDevice(target.dataset.device as Device, true);
  });
});

function setTab(tab: Tab, focus = false): void {
  document.body.dataset.tab = tab;
  tabButtons.forEach((b) => {
    const on = b.dataset.tab === tab;
    b.setAttribute('aria-selected', String(on));
    b.tabIndex = on ? 0 : -1;
    if (on && focus) b.focus();
  });
  fit();
}

tabButtons.forEach((b, i) => {
  b.addEventListener('click', () => setTab(b.dataset.tab as Tab));
  b.addEventListener('keydown', (e) => {
    if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
    e.preventDefault();
    const next = tabButtons[(i + (e.key === 'ArrowLeft' ? -1 : 1) + tabButtons.length) % tabButtons.length];
    setTab(next.dataset.tab as Tab, true);
  });
});

// Guide strip: dismiss once, remember it.
try {
  if (localStorage.getItem(GUIDE_KEY) === '1') guide.hidden = true;
} catch {
  /* storage can be blocked; show the guide */
}
$('guide-close').addEventListener('click', () => {
  guide.hidden = true;
  try {
    localStorage.setItem(GUIDE_KEY, '1');
  } catch {
    /* ignore */
  }
});

// Auto-open: when the phone's app joins its room, the relay in that iframe
// posts the room address here. Point the panel at that device, unless the
// visitor has moved the panel somewhere else themselves.
const panelFrame = $<HTMLIFrameElement>('panel-frame');
let autoHash = '#/room-list';

function panelHash(): string | null {
  try {
    return panelFrame.contentWindow?.location.hash ?? null;
  } catch {
    return null;
  }
}

window.addEventListener('message', (e: MessageEvent) => {
  if (e.origin !== location.origin || e.source !== frame.contentWindow) return;
  const data = e.data as { type?: unknown; address?: unknown } | null;
  if (!data || data.type !== 'logspy-demo-room' || typeof data.address !== 'string') return;
  // The panel keeps its own tab after a second '#', as in `#/devtools?address=…#System`.
  const current = panelHash()?.replace(/^(#[^#]*)#.*$/, '$1') ?? null;
  if (current !== null && current !== '' && current !== '#/' && current !== '#/room-list' && current !== autoHash) return;
  const address = encodeURIComponent(data.address);
  autoHash = `#/devtools?address=${address}`;
  // A new query string loads the panel afresh, so it drops the previous device.
  panelFrame.src = `panel/?room=${address}${autoHash}`;
});

new ResizeObserver(fit).observe(stage);
wide.addEventListener('change', fit);
tiny.addEventListener('change', fit);

// Start: the iframe already points at the iPhone app. Only reload if the URL asks for another device.
const initial = readDevice();
setDevice(initial, initial !== 'iphone');
