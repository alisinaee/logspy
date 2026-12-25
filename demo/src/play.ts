import './style.css';
import { initTabs } from './tabs';
import { initTour, phoneConnected, phoneLoading } from './tour/tour';
import { loadPhone, markPhoneReady } from './phone';

type Device = 'iphone' | 'android';

const DEVICES: Device[] = ['iphone', 'android'];
const FRAME = { iphone: { w: 414, h: 868 }, android: { w: 432, h: 935 } } as const;

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;

const phone = $<HTMLDivElement>('phone');
const stage = $<HTMLDivElement>('stage');
const frame = $<HTMLIFrameElement>('device-frame');
const openDevice = $<HTMLAnchorElement>('open-device');
const seg = $<HTMLDivElement>('device-seg');
const segButtons = Array.from(seg.querySelectorAll<HTMLButtonElement>('button'));
const connPill = $('device-conn-pill');
const connText = $('device-conn-text');

const wide = window.matchMedia('(min-width: 1024px)');
const tiny = window.matchMedia('(max-width: 639.98px)');

let device: Device = 'iphone';
const panelFrame = $<HTMLIFrameElement>('panel-frame');

function setConnState(state: 'booting' | 'live', label: string): void {
  connPill.dataset.state = state;
  connText.textContent = label;
}

/** The panel waits for the phone's downloads, so it does not slow them down. */
function startPhone(d: Device): void {
  setConnState('booting', 'Starting…');
  void loadPhone(frame, appUrl(d), {
    loading: (on) => {
      if (on) setConnState('booting', 'Loading…');
      phoneLoading(on);
    },
    downloaded: () => {
      if (!panelFrame.src) panelFrame.src = 'panel/#/room-list';
    },
  });
}

function readDevice(): Device {
  const value = new URLSearchParams(location.search).get('device');
  return DEVICES.includes(value as Device) ? (value as Device) : 'iphone';
}

function appUrl(d: Device): string {
  const tab = new URLSearchParams(location.search).get('tab');
  return tab ? `app/?device=${d}&tab=${encodeURIComponent(tab)}` : `app/?device=${d}`;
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
  let scale = Math.min(1, (stage.clientHeight - padY) / h, (stage.clientWidth - padX) / w);
  scale = Math.max(0.32, scale);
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
    startPhone(next);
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

// The panel opens the phone's room by itself, unless the visitor moved elsewhere.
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
  markPhoneReady();
  setConnState('live', 'Live');
  const touring = document.body.dataset.tour === 'true';
  // The tour opens the panel at the step's tab itself.
  if (touring) return phoneConnected(data.address);
  phoneConnected(data.address);
  const current = panelHash()?.replace(/^(#[^#]*)#.*$/, '$1') ?? null;
  // `/` opens the overview; it and the device list count as not moved.
  const untouched = ['', '#/', '#/overview', '#/room-list'];
  if (current !== null && current !== autoHash && !untouched.includes(current.split('?')[0])) return;
  const address = encodeURIComponent(data.address);
  autoHash = `#/devtools?address=${address}`;
  panelFrame.src = `panel/?room=${address}${autoHash}`;
});

new ResizeObserver(fit).observe(stage);
window.addEventListener('resize', fit);
wide.addEventListener('change', fit);
tiny.addEventListener('change', fit);

const initial = readDevice();
setDevice(initial, false);

initTabs();
initTour();
startPhone(initial);
