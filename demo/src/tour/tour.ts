import { setTab } from '../tabs';
import { ask, command, copyText, roomTags, showInPanel, tap, type Atom, type WireEvent } from '../wire';
import { TourChoreographer } from './choreographer';
import { AgentOverlay } from './overlay';
import { PhoneDriver } from './phoneDriver';
import { loadProgress, saveProgress } from './progress';
import { ALIASES, GENERAL_STEPS, getTourData, STEPS, type Step, type TourMode } from './steps';

const SKIP_KEY = 'logspy-demo-tour-skipped';
const NUDGE_KEY = 'logspy-demo-nudge-dismissed';

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;

const coach = $('coach');
const title = $<HTMLHeadingElement>('coach-title');
const toggle = $<HTMLButtonElement>('tour-toggle');
const toggleBadge = $('tour-toggle-badge');
const outline = $('coach-outline');
const progressFill = $('coach-progress-fill');
const autoplayBtn = $<HTMLButtonElement>('coach-autoplay');
const countdownBox = $('coach-countdown');
const countdownText = $('coach-countdown-text');
const countdownCancel = $<HTMLButtonElement>('coach-countdown-cancel');
const countdownNow = $<HTMLButtonElement>('coach-countdown-now');
const next = $<HTMLButtonElement>('coach-next');
const skipStepBtn = $<HTMLButtonElement>('coach-skip-step');
const back = $<HTMLButtonElement>('coach-back');
const show = $<HTMLButtonElement>('coach-show');
const showLabel = $('coach-show-label');
const done = $<HTMLButtonElement>('coach-done');
const nudge = $('coach-nudge');
const collapse = $<HTMLButtonElement>('coach-collapse');
const openFleet = $<HTMLAnchorElement>('coach-open-fleet');
const switchAllBtn = $<HTMLButtonElement>('coach-switch-all');
const modeSwitch = $('coach-mode-switch');
const modeButtons = Array.from(modeSwitch.querySelectorAll<HTMLButtonElement>('[data-mode]'));
const deviceFrame = $<HTMLIFrameElement>('device-frame');
const panel = $<HTMLIFrameElement>('panel-frame');
const panelTabChip = $('panel-tab-chip');
const narrow = window.matchMedia('(max-width: 1023.98px)');

const progress = loadProgress();
if (!progress.skipped) progress.skipped = {};

let mode: TourMode = 'general';
let pendingAutoplay = false;
let autoPlaySingleOnly = false;
let room: string | null = null;
let waiting = false;
let playbackAbort: AbortController | null = null;
let isPlaying = false;
let autoPlayAll = false;
let countdownTimer = 0;
let activeSubIndex = -1;
let nudgeDismissed = false;

try {
  nudgeDismissed = localStorage.getItem(NUDGE_KEY) === '1';
} catch {
  /* ignore */
}

// Which sections are expanded in the sidebar tree (all expanded by default).
const collapsedSections = new Set<string>();

// Live detection state per current step.
let seenOff = false;
let uploaded = '';
let storageBase: string | null = null;
let awaitingRun = false;

const activeData = () => getTourData(mode);
const activeSteps = () => activeData().steps;
const step = (): Step => {
  const list = activeSteps();
  const idx = Math.min(list.length - 1, Math.max(0, progress.current));
  return list[idx];
};
const isOpen = () => !coach.hidden;
const completedCount = () => activeSteps().filter((s) => progress.done[s.id] !== undefined).length;

const overlay = new AgentOverlay();
const phoneDriver = new PhoneDriver(deviceFrame);
overlay.onControls({
  onSkip: () => {
    stopPlayback();
    skipStep();
  },
  onStop: () => {
    setAutoPlay(false);
    stopPlayback();
  },
});

const choreographer = new TourChoreographer({
  overlay,
  phoneDriver,
  deviceFrame,
  panelFrame: panel,
  getRoom: () => room,
  getUploadedFileId: () => uploaded,
  onSubStep: (subIndex) => {
    activeSubIndex = subIndex;
    renderOutline();
  },
  onStepComplete: (id, detail) => {
    complete(id, detail);
  },
  onHint: (text) => hint(text),
  onEnsureTab: (tab) => {
    if (narrow.matches) setTab(tab);
  },
  onFocusFleetButton: () => {
    const r = openFleet.getBoundingClientRect();
    return r.width > 0 && r.height > 0
      ? { left: r.left, top: r.top, width: r.width, height: r.height }
      : null;
  },
});

function say(text: string): void {
  $('coach-live').textContent = text;
}

function hint(text: string): void {
  $('coach-hint').textContent = text;
  if (text) say(text);
}

function clearCountdown(): void {
  if (countdownTimer) {
    window.clearInterval(countdownTimer);
    countdownTimer = 0;
  }
  countdownBox.hidden = true;
}

function setAutoPlay(on: boolean): void {
  autoPlayAll = on;
  autoplayBtn.setAttribute('aria-pressed', String(on));
  autoplayBtn.classList.toggle('is-active', on);
  autoplayBtn.querySelector('span')!.textContent = on ? 'Auto: ON' : 'Watch all';
  if (!on) clearCountdown();
}

function stopPlayback(): void {
  clearCountdown();
  if (playbackAbort) {
    playbackAbort.abort();
    playbackAbort = null;
  }
  isPlaying = false;
  activeSubIndex = -1;
  overlay.hide();
  renderShowButton();
  renderOutline();
}

function dismissNudge(): void {
  if (nudgeDismissed) return;
  nudgeDismissed = true;
  try {
    localStorage.setItem(NUDGE_KEY, '1');
  } catch {
    /* ignore */
  }
  nudge.hidden = true;
}

function complete(id: string, detail: string): void {
  if (progress.done[id] !== undefined) return;
  progress.done[id] = detail.length > 110 ? `${detail.slice(0, 109)}…` : detail;
  if (progress.skipped) delete progress.skipped[id];
  saveProgress(progress);
  $('coach-hint').textContent = '';
  render();
  say(`Step ${activeSteps().findIndex((s) => s.id === id) + 1} done. ${progress.done[id]}`);
  if (narrow.matches && !isPlaying && step().where === 'phone' && step().tab) {
    setTab('panel');
  }
}

function onWire(e: WireEvent): void {
  if (!isOpen()) return;
  const id = step().id;
  if ('fileId' in e) {
    if (e.kind === 'upload') {
      uploaded = e.fileId;
      if (id === 'phone-upload') {
        complete(id, `Uploaded from the phone with note “${e.tags.remark ?? ''}”.`);
      } else if (id === 'recording') {
        hint(`Saved with note “${e.tags.remark ?? ''}”. Now open it in Recordings.`);
      }
    } else if (id === 'recording' && e.fileId === uploaded) {
      complete(id, 'Saved with a note and replayed.');
    }
    return;
  }
  if (!('msg' in e) || e.room !== room) return;
  const { type, data } = e.msg;

  if (e.kind === 'request') {
    if ((id === 'actions' || id === 'general-remote') && type === 'debug' && String(data).startsWith('/run ')) awaitingRun = true;
    return;
  }
  if (type === 'console') {
    const logs = data.logs as Atom[];
    const text = String(logs[0]?.value ?? '');
    const marker = text.startsWith('[ROUTE]') ? text.split('\x1f') : null;
    if (marker) {
      const [, operation, , name] = marker;
      if (id === 'routes' && operation === 'pop') complete(id, `Routes captured return from ${name || 'product'}.`);
    } else if ((id === 'console' || id === 'general-live') && logs.some((a) => a.type === 'atom')) {
      complete(id, `Console received: ${logs.map((a) => a.value).join(' ')}`);
    } else if (id === 'errors' && data.logType === 'error' && logs.some((a) => String(a.value).includes('\n'))) {
      const message = logs.map((a) => String(a.value)).find((v) => !/^\[[\w-]+\]$/.test(v)) ?? text;
      complete(id, `Error arrived with stack: ${message.split('\n')[0]}`);
    } else if (awaitingRun && data.logType === 'info' && /: /.test(text)) {
      awaitingRun = false;
      if (id === 'actions') complete('actions', `Phone answered: ${text}`);
    } else if (awaitingRun && data.logType !== 'info') {
      awaitingRun = false;
      hint(`Phone answered: ${text}`);
    } else if (id === 'viewer' && text.startsWith('Open viewer:')) {
      complete(id, 'Viewer opened on the phone.');
    }
  } else if (type === 'network' && (id === 'network' || id === 'general-network') && data.readyState === 4) {
    const hidden = (data.requestHeader as string[][] | null)?.find(([, v]) => v === '<redacted>');
    if (hidden) complete(id, `${data.method} ${new URL(data.url).pathname} ${data.status}, ${hidden[0]} redacted`);
  } else if (type === 'storage' && id === 'storage') {
    const values = JSON.stringify(data.data);
    if (storageBase === null) storageBase = values;
    else if (values !== storageBase) complete(id, `Storage updated (${(data.data as unknown[]).length} keys).`);
  }
}

function watchPanelAndTags(): void {
  if (!isOpen() || !room) return;
  const s = step();
  if (s.id === 'remote-control') {
    const tracking = roomTags(room).tracking;
    if (tracking === 'off' && !seenOff) {
      seenOff = true;
      hint('Tracking is off. Now turn it back on.');
    } else if (tracking === 'on' && seenOff) {
      complete('remote-control', 'Tracking went off and came back on.');
    }
  }

  // Keep panel tab badge in sync and detect manual visits to System / Settings / Lab.
  try {
    const hash = panel.contentWindow?.location.hash ?? '';
    const subTab = hash.split('#')[2] || '';
    if (subTab) panelTabChip.textContent = subTab === 'Routing' ? 'Routes' : subTab;
    else if (hash.startsWith('#/settings')) panelTabChip.textContent = 'Settings';
    else if (hash.startsWith('#/lab')) panelTabChip.textContent = 'Lab';
    else if (hash.startsWith('#/recordings')) panelTabChip.textContent = 'Recordings';

    if (s.id === 'system' && hash.endsWith('#System') && progress.done.system === undefined) {
      // Wait only when user manually visits System tab; clicking Show me also completes.
    }
    if (s.id === 'admin-lab' && (hash.startsWith('#/lab') || hash.startsWith('#/settings'))) {
      // Keep clean passive state without jumping ahead prematurely.
    }
  } catch {
    /* ignore */
  }
}

function spotlight(): void {
  const current = isOpen() && !waiting && !isPlaying && progress.done[step().id] === undefined ? step() : null;
  document.querySelector('.phone-box')!.classList.toggle('is-spot', current?.where === 'phone');
  $('pane-panel').classList.toggle('is-spot', current?.where === 'panel');
  try {
    for (const b of panel.contentDocument?.querySelectorAll<HTMLElement>('nav button') ?? []) {
      const name = step().tab === 'Routing' ? 'Routes' : step().tab;
      const on = isOpen() && !isPlaying && Boolean(name) && b.textContent?.trim() === name;
      b.style.boxShadow = on ? 'inset 0 0 0 2px #a78bfa' : '';
    }
  } catch {
    /* another origin or not loaded yet */
  }
}

async function prepare(): Promise<void> {
  seenOff = false;
  uploaded = '';
  storageBase = null;
  awaitingRun = false;
  $('coach-hint').textContent = '';
  const s = step();
  if (narrow.matches && s.where !== 'coach') setTab(s.where === 'panel' ? 'panel' : 'device');
  if (!room || waiting) return;
  if (s.id !== 'remote-control' && roomTags(room).tracking === 'off') {
    await command(room, '/tracking on');
  }
  if (s.tab) showInPanel(panel, room, s.tab);
  if (s.id === 'storage') void ask(room, 'refresh', 'AppStorage');
}

function go(index: number, focus = false, stopCurrent = true): void {
  if (stopCurrent) stopPlayback();
  const list = activeSteps();
  progress.current = Math.min(list.length - 1, Math.max(0, index));
  saveProgress(progress);
  collapsedSections.delete(step().sectionId);
  setCollapsed(false);
  render();
  void prepare();
  scrollActiveStepIntoView();
  if (focus) title.focus();
}

function setMode(nextMode: TourMode, targetIndex = 0): void {
  if (mode === nextMode && targetIndex === progress.current) return;
  setAutoPlay(false);
  stopPlayback();
  mode = nextMode;
  const list = activeSteps();
  progress.current = Math.min(list.length - 1, Math.max(0, targetIndex));
  saveProgress(progress);
  const url = new URL(location.href);
  url.searchParams.set('mode', mode);
  url.searchParams.delete('step');
  url.searchParams.delete('autoplay');
  history.replaceState(null, '', url);
  render();
  void prepare();
  scrollActiveStepIntoView();
}

function skipStep(): void {
  const s = step();
  if (progress.done[s.id] === undefined) {
    if (!progress.skipped) progress.skipped = {};
    progress.skipped[s.id] = true;
    saveProgress(progress);
  }
  if (progress.current < activeSteps().length - 1) {
    go(progress.current + 1, false);
  } else {
    render();
  }
}

function scrollActiveStepIntoView(): void {
  requestAnimationFrame(() => {
    const active = outline.querySelector<HTMLElement>('.tour-step-btn[aria-current="step"]');
    active?.scrollIntoView({ block: 'nearest', behavior: 'smooth' });
  });
}

function renderShowButton(): void {
  const s = step();
  const isDone = progress.done[s.id] !== undefined;
  show.classList.toggle('is-playing', isPlaying);
  show.classList.toggle('is-pulse', !isPlaying && !isDone && !nudgeDismissed && !waiting);
  show.disabled = waiting && s.id !== 'many-devices';
  if (isPlaying) {
    showLabel.textContent = 'Stop demo';
  } else if (s.id === 'many-devices') {
    showLabel.textContent = 'Highlight Fleet button';
  } else if (isDone) {
    showLabel.textContent = 'Replay demo';
  } else {
    showLabel.textContent = 'Show me live';
  }
}

function renderOutline(): void {
  const { sections, steps } = activeData();
  const activeStep = step();
  const html = sections.map((sec) => {
    const items = steps.map((item, idx) => ({ item, idx })).filter(({ item }) => item.sectionId === sec.id);
    const secDone = items.filter(({ item }) => progress.done[item.id] !== undefined).length;
    const isSecCollapsed = collapsedSections.has(sec.id);
    const hasActive = items.some(({ item }) => item.id === activeStep.id);

    const stepsHtml = items
      .map(({ item, idx }) => {
        const isCurrent = item.id === activeStep.id;
        const isDone = progress.done[item.id] !== undefined;
        const isSkipped = Boolean(progress.skipped?.[item.id]) && !isDone;
        const statusClass = isDone ? 'is-done' : isSkipped ? 'is-skipped' : isCurrent ? 'is-active' : '';

        const subHtml = isCurrent
          ? `<ul class="tour-substeps" aria-label="Sub-steps for ${item.label}">
              ${item.subSteps
                .map((sub, si) => {
                  let st = 'pending';
                  if (isDone) st = 'done';
                  else if (isPlaying && activeSubIndex === si) st = 'active';
                  else if (isPlaying && activeSubIndex > si) st = 'done';
                  return `<li class="tour-substep" data-state="${st}">
                    <span class="tour-substep-dot" aria-hidden="true">${st === 'done' ? '✓' : si + 1}</span>
                    <span>${sub.label}</span>
                  </li>`;
                })
                .join('')}
            </ul>`
          : '';

        return `<li class="tour-step-item">
          <button type="button" class="tour-step-btn ${statusClass}" data-step-index="${idx}"${isCurrent ? ' aria-current="step"' : ''}>
            <span class="tour-step-num" aria-hidden="true">${isDone ? '✓' : isSkipped ? '–' : idx + 1}</span>
            <span class="tour-step-copy">
              <span class="tour-step-title">${item.label}${item.usesKeyboard ? '<span class="tour-step-kb" title="Uses virtual keyboard">⌨</span>' : ''}</span>
              <span class="tour-step-desc">${item.shortDesc}</span>
            </span>
          </button>
          ${subHtml}
        </li>`;
      })
      .join('');

    return `<div class="tour-section" data-collapsed="${isSecCollapsed}" data-has-active="${hasActive}">
      <button type="button" class="tour-section-head" data-section-id="${sec.id}" aria-expanded="${!isSecCollapsed}">
        <span class="tour-section-num">${sec.num}</span>
        <span class="tour-section-meta">
          <span class="tour-section-title">${sec.title}</span>
          <span class="tour-section-sub">${sec.subtitle}</span>
        </span>
        <span class="tour-section-count">${secDone}/${items.length}</span>
      </button>
      <ol class="tour-step-list"${isSecCollapsed ? ' hidden' : ''}>${stepsHtml}</ol>
    </div>`;
  }).join('');

  outline.innerHTML = html;
}

function render(): void {
  const list = activeSteps();
  const safeIdx = Math.min(list.length - 1, Math.max(0, progress.current));
  progress.current = safeIdx;
  const s = list[safeIdx];
  const result = progress.done[s.id];
  const isDone = result !== undefined;
  const doneTotal = completedCount();
  const last = safeIdx === list.length - 1;

  for (const b of modeButtons) {
    const on = b.dataset.mode === mode;
    b.setAttribute('aria-selected', String(on));
    b.classList.toggle('is-active', on);
  }

  coach.dataset.waiting = String(waiting);
  $('coach-wait').hidden = !waiting;
  $('coach-count').textContent = `${safeIdx + 1}/${list.length}`;
  toggleBadge.textContent = `${doneTotal}/${list.length}`;
  progressFill.style.transform = `scaleX(${Math.max(0.06, doneTotal / list.length).toFixed(3)})`;

  const whereMap: Record<Step['where'], string> = {
    phone: 'Phone',
    panel: 'Panel',
    both: 'Phone + Panel',
    coach: 'Next: Fleet Wall',
  };
  $('coach-where').textContent = whereMap[s.where];
  $('coach-kb-pill').hidden = !s.usesKeyboard;
  title.textContent = s.label;
  $('coach-task').textContent = s.task;
  $('coach-code').textContent = s.code;
  $('coach-note').textContent = s.extra ?? '';
  $('coach-result').hidden = !isDone;
  $('coach-result-text').textContent = result ?? '';
  nudge.hidden = nudgeDismissed || isDone || isPlaying || waiting;

  back.disabled = safeIdx === 0;
  next.hidden = last;
  next.classList.toggle('is-ready', isDone);
  skipStepBtn.hidden = last || isDone;
  switchAllBtn.hidden = !(last && mode === 'general');
  openFleet.hidden = !last;
  done.hidden = s.id !== 'viewer' || isDone;

  if (s.tab) {
    panelTabChip.textContent = s.tab === 'Routing' ? 'Routes' : s.tab;
  }

  renderShowButton();
  renderOutline();
  spotlight();
}

function scheduleAutoAdvance(): void {
  clearCountdown();
  if (!autoPlayAll || progress.current >= activeSteps().length - 1) {
    if (progress.current >= activeSteps().length - 1) setAutoPlay(false);
    return;
  }
  let secs = 2;
  countdownBox.hidden = false;
  countdownText.textContent = `Next step in ${secs}s…`;
  countdownTimer = window.setInterval(() => {
    secs -= 1;
    if (secs <= 0) {
      clearCountdown();
      go(progress.current + 1, false, false);
      void startShowMe();
    } else {
      countdownText.textContent = `Next step in ${secs}s…`;
    }
  }, 1000);
}

async function startShowMe(): Promise<void> {
  if (isPlaying) {
    setAutoPlay(false);
    stopPlayback();
    return;
  }
  dismissNudge();
  clearCountdown();
  const s = step();
  if (!room && s.id !== 'many-devices') {
    hint('The phone is still connecting. Try again in a moment.');
    return;
  }

  const abort = new AbortController();
  playbackAbort = abort;
  isPlaying = true;
  activeSubIndex = 0;
  $('coach-hint').textContent = '';
  renderShowButton();
  renderOutline();
  spotlight();

  let finished = false;
  try {
    finished = await choreographer.runStep(s, abort.signal, progress.current, activeSteps().length);
  } finally {
    if (playbackAbort === abort) {
      playbackAbort = null;
      isPlaying = false;
      activeSubIndex = -1;
      renderShowButton();
      renderOutline();
      spotlight();
    }
  }

  if (finished && autoPlayAll) {
    scheduleAutoAdvance();
  }
}

function setCollapsed(on: boolean): void {
  coach.dataset.collapsed = String(on);
  collapse.setAttribute('aria-expanded', String(!on));
  collapse.setAttribute('aria-label', on ? 'Expand tour sidebar' : 'Collapse tour sidebar');
  window.dispatchEvent(new Event('resize'));
}

function setOpen(open: boolean): void {
  if (!open) {
    setAutoPlay(false);
    stopPlayback();
  }
  coach.hidden = !open;
  document.body.dataset.tour = String(open);
  toggle.setAttribute('aria-expanded', String(open));
  toggle.dataset.active = String(open);
  try {
    if (open) localStorage.removeItem(SKIP_KEY);
    else localStorage.setItem(SKIP_KEY, '1');
  } catch {
    /* ignore */
  }
  spotlight();
  window.dispatchEvent(new Event('resize'));
}

function maybeTriggerAutoplay(): void {
  if (!pendingAutoplay || !room || waiting || isPlaying || !isOpen()) return;
  pendingAutoplay = false;
  window.setTimeout(() => {
    if (!room || waiting || isPlaying || !isOpen()) return;
    if (!autoPlaySingleOnly) setAutoPlay(true);
    void startShowMe();
  }, 450);
}

export function phoneConnected(address: string): void {
  room = address;
  if (isOpen()) void prepare();
  maybeTriggerAutoplay();
}

export function phoneLoading(on: boolean): void {
  if (waiting === on) return;
  waiting = on;
  if (on) {
    room = null;
    stopPlayback();
  }
  render();
  if (!on && isOpen()) {
    say('The phone is ready. Press Show me live to start the interactive tour.');
    void prepare();
    maybeTriggerAutoplay();
  }
}

export function initTour(): void {
  toggle.addEventListener('click', () => {
    const open = coach.hidden;
    setOpen(open);
    if (open) go(progress.current, true);
  });

  $('coach-skip').addEventListener('click', () => {
    setOpen(false);
    toggle.focus();
  });

  collapse.addEventListener('click', () => setCollapsed(coach.dataset.collapsed !== 'true'));

  autoplayBtn.addEventListener('click', () => {
    const nextState = !autoPlayAll;
    setAutoPlay(nextState);
    if (nextState && !isPlaying && !waiting) {
      void startShowMe();
    }
  });

  countdownCancel.addEventListener('click', () => setAutoPlay(false));
  countdownNow.addEventListener('click', () => {
    clearCountdown();
    if (progress.current < activeSteps().length - 1) {
      go(progress.current + 1, false, false);
      if (autoPlayAll) void startShowMe();
    }
  });

  modeSwitch.addEventListener('click', (e) => {
    const btn = (e.target as HTMLElement).closest<HTMLButtonElement>('[data-mode]');
    if (btn) setMode(btn.dataset.mode as TourMode, 0);
  });
  switchAllBtn.addEventListener('click', () => setMode('all', 0));

  outline.addEventListener('click', (e) => {
    const secBtn = (e.target as HTMLElement).closest<HTMLButtonElement>('[data-section-id]');
    if (secBtn) {
      const id = secBtn.dataset.sectionId!;
      if (collapsedSections.has(id)) collapsedSections.delete(id);
      else collapsedSections.add(id);
      renderOutline();
      return;
    }
    const stepBtn = (e.target as HTMLElement).closest<HTMLButtonElement>('[data-step-index]');
    if (stepBtn) {
      go(Number(stepBtn.dataset.stepIndex), false);
    }
  });

  back.addEventListener('click', () => go(progress.current - 1, false));
  skipStepBtn.addEventListener('click', () => skipStep());
  next.addEventListener('click', () => go(progress.current + 1, false));
  show.addEventListener('click', () => void startShowMe());

  done.addEventListener('click', () => {
    complete('viewer', 'Opened the viewer on the phone.');
    next.focus();
  });

  $('coach-copy').addEventListener('click', (e) => void copyText(step().code, e.currentTarget as HTMLElement));

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && isOpen()) {
      if (isPlaying) {
        setAutoPlay(false);
        stopPlayback();
      } else {
        setCollapsed(true);
        collapse.focus();
      }
    }
  });

  tap(onWire);
  setInterval(() => {
    watchPanelAndTags();
    spotlight();
  }, 500);

  const params = new URLSearchParams(location.search);
  const reqMode = params.get('mode');
  const requested = params.get('step');
  const aliased = ALIASES[requested ?? ''] ?? requested;
  const foundAll = aliased ? STEPS.findIndex((s) => s.id === aliased) : -1;
  const foundGeneral = aliased ? GENERAL_STEPS.findIndex((s) => s.id === aliased) : -1;

  if (reqMode === 'all' || foundAll >= 0) {
    mode = 'all';
    if (foundAll >= 0) progress.current = foundAll;
    else progress.current = Math.min(STEPS.length - 1, Math.max(0, progress.current));
  } else {
    mode = 'general';
    if (foundGeneral >= 0) progress.current = foundGeneral;
    else progress.current = Math.min(GENERAL_STEPS.length - 1, Math.max(0, progress.current));
  }

  if (params.get('autoplay') === '1') {
    pendingAutoplay = true;
    autoPlaySingleOnly = Boolean(requested);
    // "Watch the tour" is the whole tour, also for someone who did it before.
    if (!requested) progress.current = 0;
  }

  let skipped = false;
  try {
    skipped = localStorage.getItem(SKIP_KEY) === '1';
  } catch {
    /* show it */
  }
  const open = foundAll >= 0 || foundGeneral >= 0 || params.get('tour') === '1' || reqMode !== null || !skipped;
  if (open) setOpen(true);
  else document.body.dataset.tour = 'false';

  render();
  scrollActiveStepIntoView();
  if (open) void prepare();
}
