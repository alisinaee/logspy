import './style.css';

type Device = 'iphone' | 'android';
type Tab = 'device' | 'panel';

interface TourStep {
  id: string;
  label: string;
  pkg: string;
  title: string;
  hint: string;
  code: string;
  panelTarget: string;
}

const DEVICES: Device[] = ['iphone', 'android'];
const GUIDE_KEY = 'logspy-demo-guide-dismissed';
const FRAME = { iphone: { w: 414, h: 868 }, android: { w: 432, h: 935 } } as const;

const TOUR_STEPS: TourStep[] = [
  {
    id: 'console',
    label: 'Console',
    pkg: 'logspy',
    title: 'Console & structured logs',
    hint: 'On the phone, tap Add (+) on a product in Shop or try print/LogSpy.log in Lab. Expandable JSON maps appear right away.',
    code: "LogSpy.log('Cart updated', data: {'items': 2, 'total': 64});",
    panelTarget: 'Console',
  },
  {
    id: 'network',
    label: 'Network',
    pkg: 'logspy_dio',
    title: 'Network & header redaction',
    hint: 'Tap Checkout (201 POST) or Promo TRY404 (404 GET) in Shop, or Fetch posts in Feed. Authorization headers are automatically redacted.',
    code: 'dio.interceptors.add(LogSpyDioInterceptor());',
    panelTarget: 'Network',
  },
  {
    id: 'talker',
    label: 'Talker',
    pkg: 'logspy_talker',
    title: 'Coexists with Talker',
    hint: 'Tap Promo TRY404 in Shop or Talker logs in Lab. Info, warnings and handled errors stream without replacing your Talker observer.',
    code: 'LogSpyTalker.attach(talker);',
    panelTarget: 'Console',
  },
  {
    id: 'errors',
    label: 'Errors',
    pkg: 'logspy',
    title: 'Flutter & async error capture',
    hint: 'Tap Simulate checkout crash in Shop or Flutter error in Lab. Stack traces arrive in Console alongside Sentry/Crashlytics.',
    code: 'LogSpy.run(() => SentryFlutter.init(...));',
    panelTarget: 'Console',
  },
  {
    id: 'routes',
    label: 'Routes',
    pkg: 'logspy',
    title: 'Navigation & route timeline',
    hint: 'Tap any product in Shop or any post in Feed, then tap back. Every push, pop, dialog and modal sheet is recorded in Routes.',
    code: 'navigatorObservers: [LogSpy.navigatorObserver]',
    panelTarget: 'Routing',
  },
  {
    id: 'storage',
    label: 'Storage',
    pkg: 'logspy',
    title: 'Live SharedPreferences',
    hint: 'Open Prefs on the phone, edit demo_user or flip switches, then tap AppStorage → Refresh here in the panel.',
    code: '// SharedPreferences keys are read on demand',
    panelTarget: 'Storage',
  },
  {
    id: 'system',
    label: 'System',
    pkg: 'logspy',
    title: 'System & device metadata',
    hint: 'OS version, Flutter/LOGSPY SDK info and device tags are captured automatically for filtering across devices.',
    code: '// Zero extra config needed',
    panelTarget: 'System',
  },
  {
    id: 'mcp',
    label: 'Viewer & MCP',
    pkg: 'logspy_mcp',
    title: 'On-device viewer, recordings & AI',
    hint: 'Tap the purple LS button on the phone to inspect logs or upload a recording, or let an AI agent read live devices over MCP.',
    code: 'dart run logspy_mcp',
    panelTarget: '#/recordings',
  },
];

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;

const phone = $<HTMLDivElement>('phone');
const stage = $<HTMLDivElement>('stage');
const frame = $<HTMLIFrameElement>('device-frame');
const openDevice = $<HTMLAnchorElement>('open-device');
const seg = $<HTMLDivElement>('device-seg');
const guide = $<HTMLDivElement>('guide');
const tourBar = $<HTMLDivElement>('tour-bar');
const tourToggle = $<HTMLButtonElement>('tour-toggle');
const tourPkg = $<HTMLSpanElement>('tour-pkg');
const tourCounter = $<HTMLSpanElement>('tour-counter');
const tourTitle = $<HTMLElement>('tour-title');
const tourHint = $<HTMLParagraphElement>('tour-hint');
const tourCode = $<HTMLElement>('tour-code');
const tourCopy = $<HTMLButtonElement>('tour-copy');
const tourPills = $<HTMLDivElement>('tour-pills');
const tourPrev = $<HTMLButtonElement>('tour-prev');
const tourNext = $<HTMLButtonElement>('tour-next');
const tourClose = $<HTMLButtonElement>('tour-close');
const segButtons = Array.from(seg.querySelectorAll<HTMLButtonElement>('button'));
const tabButtons = Array.from(document.querySelectorAll<HTMLButtonElement>('[role="tab"]'));

const wide = window.matchMedia('(min-width: 1024px)');
const tiny = window.matchMedia('(max-width: 639.98px)');

let device: Device = 'iphone';
let connectedAddress: string | null = null;
let tourIndex = 0;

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
    connectedAddress = null;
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

// Auto-open & Guided Tour integration.
const panelFrame = $<HTMLIFrameElement>('panel-frame');
let autoHash = '#/room-list';

function panelHash(): string | null {
  try {
    return panelFrame.contentWindow?.location.hash ?? null;
  } catch {
    return null;
  }
}

function navigatePanelForStep(step: TourStep): void {
  if (step.panelTarget.startsWith('#/')) {
    if (panelFrame.contentWindow) {
      panelFrame.contentWindow.location.hash = step.panelTarget;
    } else {
      panelFrame.src = `panel/${step.panelTarget}`;
    }
    return;
  }
  if (!connectedAddress) return;
  const target = `#/devtools?address=${encodeURIComponent(connectedAddress)}#${step.panelTarget}`;
  autoHash = `#/devtools?address=${encodeURIComponent(connectedAddress)}`;
  if (panelFrame.contentWindow && panelHash()?.includes('/devtools')) {
    panelFrame.contentWindow.location.hash = target;
  } else {
    panelFrame.src = `panel/?room=${encodeURIComponent(connectedAddress)}${target}`;
  }
}

function renderTour(navigatePanel: boolean): void {
  const step = TOUR_STEPS[tourIndex];
  tourPkg.textContent = step.pkg;
  tourCounter.textContent = `${tourIndex + 1} / ${TOUR_STEPS.length}`;
  tourTitle.textContent = step.title;
  tourHint.textContent = step.hint;
  tourCode.textContent = step.code;
  tourPrev.disabled = tourIndex === 0;
  tourNext.textContent = tourIndex === TOUR_STEPS.length - 1 ? 'Restart' : 'Next';

  tourPills.innerHTML = TOUR_STEPS.map(
    (s, idx) =>
      `<button type="button" class="tour-pill${idx === tourIndex ? ' is-active' : ''}" role="tab" aria-selected="${idx === tourIndex}" data-step-idx="${idx}">${idx + 1}. ${s.label}</button>`,
  ).join('');

  tourPills.querySelectorAll<HTMLButtonElement>('[data-step-idx]').forEach((btn) => {
    btn.addEventListener('click', () => {
      tourIndex = Number(btn.dataset.stepIdx ?? 0);
      renderTour(true);
    });
  });

  if (navigatePanel) navigatePanelForStep(step);
}

function setTourOpen(open: boolean, navigatePanel = false): void {
  tourBar.hidden = !open;
  tourToggle.setAttribute('aria-expanded', String(open));
  tourToggle.dataset.active = String(open);
  if (open) {
    guide.hidden = true;
    renderTour(navigatePanel);
  }
}

tourToggle.addEventListener('click', () => setTourOpen(tourBar.hidden, tourBar.hidden));
tourClose.addEventListener('click', () => setTourOpen(false, false));
tourPrev.addEventListener('click', () => {
  if (tourIndex > 0) {
    tourIndex -= 1;
    renderTour(true);
  }
});
tourNext.addEventListener('click', () => {
  tourIndex = tourIndex === TOUR_STEPS.length - 1 ? 0 : tourIndex + 1;
  renderTour(true);
});

tourCopy.addEventListener('click', async () => {
  const txt = tourCode.textContent ?? '';
  try {
    await navigator.clipboard.writeText(txt);
    tourCopy.textContent = 'Copied';
    tourCopy.dataset.copied = 'true';
  } catch {
    tourCopy.textContent = 'Copy';
  }
  window.setTimeout(() => {
    tourCopy.textContent = 'Copy';
    delete tourCopy.dataset.copied;
  }, 1600);
});

window.addEventListener('message', (e: MessageEvent) => {
  if (e.origin !== location.origin || e.source !== frame.contentWindow) return;
  const data = e.data as { type?: unknown; address?: unknown } | null;
  if (!data || data.type !== 'logspy-demo-room' || typeof data.address !== 'string') return;
  connectedAddress = data.address;
  const step = !tourBar.hidden ? TOUR_STEPS[tourIndex] : null;
  if (step && !step.panelTarget.startsWith('#/')) {
    navigatePanelForStep(step);
    return;
  }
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

// Start: the iframe already points at the iPhone app. Only reload if URL asks for another device or tab.
const params = new URLSearchParams(location.search);
const initial = readDevice();
const initialTab = params.get('tab');
setDevice(initial, initial !== 'iphone' || Boolean(initialTab));

const requestedStep = params.get('step');
if (requestedStep) {
  const found = TOUR_STEPS.findIndex((s) => s.id === requestedStep);
  if (found >= 0) tourIndex = found;
}
if (params.get('tour') === '1' || Boolean(requestedStep)) {
  setTourOpen(true, false);
}
