import { setTab } from '../tabs';
import { ask, command, copyText, roomTags, showInPanel, tap, type Atom, type WireEvent } from '../wire';
import { loadProgress, saveProgress } from './progress';
import { ALIASES, STEPS, type Step } from './steps';

const SKIP_KEY = 'logspy-demo-tour-skipped';
const NOTE = 'Checkout walkthrough from the tour';

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const coach = $('coach');
const title = $<HTMLHeadingElement>('coach-title');
const toggle = $<HTMLButtonElement>('tour-toggle');
const next = $<HTMLButtonElement>('coach-next');
const back = $<HTMLButtonElement>('coach-back');
const show = $<HTMLButtonElement>('coach-show');
const done = $<HTMLButtonElement>('coach-done');
const collapse = $<HTMLButtonElement>('coach-collapse');
const listToggle = $<HTMLButtonElement>('coach-count');
const list = $<HTMLOListElement>('coach-steps');
const panel = $<HTMLIFrameElement>('panel-frame');
const narrow = window.matchMedia('(max-width: 1023.98px)');

const progress = loadProgress();
let room: string | null = null;
/** True while the phone is blank: the tour waits. */
let waiting = false;

// What the current step has seen so far.
let seenOff = false;
let uploaded = '';
let storageBase: string | null = null;
let awaitingRun = false;

const step = (): Step => STEPS[progress.current];
const isOpen = () => !coach.hidden;

function say(text: string): void {
  $('coach-live').textContent = text;
}

function hint(text: string): void {
  $('coach-hint').textContent = text;
  say(text);
}

/** `detail` is what arrived, shown next to the tick. */
function complete(id: string, detail: string): void {
  if (step().id !== id || progress.done[id] !== undefined) return;
  progress.done[id] = detail.length > 110 ? `${detail.slice(0, 109)}…` : detail;
  saveProgress(progress);
  $('coach-hint').textContent = '';
  render();
  say(`Step ${progress.current + 1} done. ${progress.done[id]}`);
  if (narrow.matches && step().where === 'phone' && step().tab) setTab('panel');
}

function onWire(e: WireEvent): void {
  if (!isOpen()) return;
  const id = step().id;
  if ('fileId' in e) {
    if (id !== 'recording') return;
    if (e.kind === 'upload') {
      uploaded = e.fileId;
      hint(`Saved with the note “${e.tags.remark ?? ''}”. Now open it in Recordings.`);
    } else if (e.fileId === uploaded) {
      complete(id, 'Saved with a note and replayed.');
    }
    return;
  }
  if (!('msg' in e) || e.room !== room) return;
  const { type, data } = e.msg;

  if (e.kind === 'request') {
    if (id === 'actions' && type === 'debug' && String(data).startsWith('/run ')) awaitingRun = true;
    return;
  }
  if (type === 'console') {
    const logs = data.logs as Atom[];
    const text = String(logs[0]?.value ?? '');
    const marker = text.startsWith('[ROUTE]') ? text.split('\x1f') : null;
    if (marker) {
      const [, operation, , name] = marker;
      if (id === 'routes' && operation === 'pop') complete(id, `Routes got the way back from ${name || 'the product'}.`);
    } else if (id === 'console' && logs.some((a) => a.type === 'atom')) {
      complete(id, `Console got: ${logs.map((a) => a.value).join(' ')}`);
    } else if (id === 'errors' && data.logType === 'error' && logs.some((a) => String(a.value).includes('\n'))) {
      // The SDK may put a tag such as [uncaught] first.
      const message = logs.map((a) => String(a.value)).find((v) => !/^\[[\w-]+\]$/.test(v)) ?? text;
      complete(id, `Error arrived with its stack: ${message.split('\n')[0]}`);
    } else if (awaitingRun && data.logType === 'info' && /: /.test(text)) {
      awaitingRun = false;
      complete('actions', `The phone answered: ${text}`);
    } else if (awaitingRun && data.logType !== 'info') {
      awaitingRun = false;
      hint(`The phone answered: ${text}`);
    } else if (id === 'viewer' && text.startsWith('Open viewer:')) {
      complete(id, 'The viewer is open on the phone.');
    }
  } else if (type === 'network' && id === 'network' && data.readyState === 4) {
    const hidden = (data.requestHeader as string[][] | null)?.find(([, v]) => v === '<redacted>');
    if (hidden) complete(id, `${data.method} ${new URL(data.url).pathname} ${data.status}, ${hidden[0]} hidden`);
  } else if (type === 'storage' && id === 'storage') {
    const values = JSON.stringify(data.data);
    if (storageBase === null) storageBase = values;
    else if (values !== storageBase) complete(id, `Storage has new values (${(data.data as unknown[]).length} keys).`);
  }
}

/** Tracking is a tag on the room, however it was switched. */
function watchTags(): void {
  if (!isOpen() || step().id !== 'remote-control' || !room) return;
  const tracking = roomTags(room).tracking;
  if (tracking === 'off' && !seenOff) {
    seenOff = true;
    hint('Tracking is off. Now turn it on again.');
  } else if (tracking === 'on' && seenOff) {
    complete('remote-control', 'Tracking went off and came back on.');
  }
}

// Spotlight ---------------------------------------------------------------

function spotlight(): void {
  const current = isOpen() && !waiting && progress.done[step().id] === undefined ? step() : null;
  document.querySelector('.phone-box')!.classList.toggle('is-spot', current?.where === 'phone');
  $('pane-panel').classList.toggle('is-spot', current?.where === 'panel');
  try {
    for (const b of panel.contentDocument?.querySelectorAll<HTMLElement>('nav button') ?? []) {
      // The panel calls its Routing tab "Routes".
      const name = step().tab === 'Routing' ? 'Routes' : step().tab;
      const on = isOpen() && b.textContent?.trim() === name;
      b.style.boxShadow = on ? 'inset 0 0 0 2px #a78bfa' : '';
    }
  } catch {
    /* another origin, or not loaded yet */
  }
}

// Steps -------------------------------------------------------------------

/** Brings the phone and panel to where the step starts. */
async function prepare(): Promise<void> {
  seenOff = false;
  uploaded = '';
  storageBase = null;
  awaitingRun = false;
  $('coach-hint').textContent = '';
  if (narrow.matches && step().where !== 'coach') setTab(step().where === 'panel' ? 'panel' : 'device');
  if (!room || waiting) return;
  if (step().id !== 'remote-control' && roomTags(room).tracking === 'off') await command(room, '/tracking on');
  if (step().tab) showInPanel(panel, room, step().tab);
  // The values before the visitor changes anything.
  if (step().id === 'storage') void ask(room, 'refresh', 'AppStorage');
}

function go(index: number, focus: boolean): void {
  progress.current = Math.min(STEPS.length - 1, Math.max(0, index));
  saveProgress(progress);
  list.classList.remove('is-open');
  listToggle.setAttribute('aria-expanded', 'false');
  setCollapsed(false);
  render();
  void prepare();
  if (focus) title.focus();
}

function render(): void {
  const s = step();
  const result = progress.done[s.id];
  const isDone = result !== undefined;
  coach.dataset.waiting = String(waiting);
  listToggle.textContent = `${progress.current + 1} / ${STEPS.length}`;
  listToggle.setAttribute('aria-label', `Step ${progress.current + 1} of ${STEPS.length}, show all steps`);
  title.textContent = waiting ? 'A tour of ten short tasks' : s.label;
  $('coach-task').textContent = s.task;
  $('coach-code').textContent = s.code;
  $('coach-note').textContent = s.extra ?? '';
  $('coach-result').hidden = !isDone;
  $('coach-result-text').textContent = result ?? '';
  back.disabled = progress.current === 0;
  const last = progress.current === STEPS.length - 1;
  next.hidden = last;
  next.disabled = !isDone;
  $('coach-open-fleet').hidden = !last;
  $('coach-all').hidden = !last;
  show.hidden = last;
  done.hidden = s.id !== 'viewer' || isDone;
  list.innerHTML = STEPS.map((item, i) => {
    const ok = progress.done[item.id] !== undefined;
    return `<li><button type="button" data-i="${i}"${i === progress.current ? ' aria-current="step"' : ''}${ok ? ' data-done="true"' : ''}>
      <span aria-hidden="true">${ok ? '✓' : i + 1}</span><span class="step-label"><span class="sr-only">${i + 1}. </span>${item.label}${ok ? ', done' : ''}</span></button></li>`;
  }).join('');
  spotlight();
}

async function showMe(): Promise<void> {
  const s = step();
  if (!room) return hint('The phone is still connecting. Try again in a moment.');
  show.disabled = true;
  $('coach-hint').textContent = '';
  try {
    if (s.id === 'remote-control') {
      await command(room, '/tracking off');
      await pause(1600);
      await command(room, '/tracking on');
    } else if (s.id === 'recording') {
      const started = await command(room, '/record start');
      if (!started?.ok) return hint(older(started?.text));
      await command(room, '/run Add to cart');
      await command(room, '/run Checkout');
      await pause(1500);
      const saved = await command(room, `/record save ${NOTE}`);
      if (!saved?.ok) return hint(older(saved?.text));
      await pause(300);
      if (uploaded) {
        const url = `${location.protocol}//relay.logspy.demo/api/v1/log/download?fileId=${uploaded}`;
        panel.contentWindow!.location.hash = `#/recordings/view?${new URLSearchParams({ url, device: room })}`;
        if (narrow.matches) setTab('panel');
      }
    } else {
      if (s.id === 'actions') awaitingRun = true;
      for (const action of s.run ?? []) {
        const reply = await command(room, `/run ${action}`);
        if (!reply?.ok) return hint(older(reply?.text));
        await pause(700);
      }
      // Loading the tab again makes the panel ask the phone for fresh values.
      if (s.id === 'storage') panel.src = `panel/?room=${encodeURIComponent(room)}&r=${Date.now()}#/devtools?address=${encodeURIComponent(room)}#Storage`;
    }
  } finally {
    show.disabled = false;
  }
}

const older = (text?: string) =>
  text ? `The phone answered: ${text}` : 'The phone did not answer. Do it on the phone, or reload the page.';

const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

// Open, collapse, skip ----------------------------------------------------

function setCollapsed(on: boolean): void {
  coach.dataset.collapsed = String(on);
  collapse.setAttribute('aria-expanded', String(!on));
  collapse.setAttribute('aria-label', on ? 'Expand the tour' : 'Collapse the tour');
  window.dispatchEvent(new Event('resize'));
}

function setOpen(open: boolean): void {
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

export function phoneConnected(address: string): void {
  room = address;
  if (isOpen()) void prepare();
}

export function phoneLoading(on: boolean): void {
  if (waiting === on) return;
  waiting = on;
  if (on) room = null;
  render();
  if (!on && isOpen()) {
    say('The phone is ready. The tour starts.');
    void prepare();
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
  listToggle.addEventListener('click', () => {
    const open = !list.classList.contains('is-open');
    setCollapsed(false);
    list.classList.toggle('is-open', open);
    listToggle.setAttribute('aria-expanded', String(open));
  });
  list.addEventListener('click', (e) => {
    const b = (e.target as HTMLElement).closest<HTMLButtonElement>('[data-i]');
    if (b) go(Number(b.dataset.i), true);
  });
  back.addEventListener('click', () => go(progress.current - 1, true));
  next.addEventListener('click', () => go(progress.current + 1, true));
  show.addEventListener('click', () => void showMe());
  done.addEventListener('click', () => {
    complete('viewer', 'You opened the viewer.');
    next.focus();
  });
  $('coach-copy').addEventListener('click', (e) => void copyText(step().code, e.currentTarget as HTMLElement));
  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape' || !isOpen()) return;
    setCollapsed(true);
    collapse.focus();
  });

  tap(onWire);
  setInterval(() => {
    watchTags();
    spotlight();
  }, 500);

  const params = new URLSearchParams(location.search);
  const requested = params.get('step');
  const found = STEPS.findIndex((s) => s.id === (ALIASES[requested ?? ''] ?? requested));
  if (found >= 0) progress.current = found;
  let skipped = false;
  try {
    skipped = localStorage.getItem(SKIP_KEY) === '1';
  } catch {
    /* show it */
  }
  const open = found >= 0 || params.get('tour') === '1' || !skipped;
  if (open) setOpen(true);
  else document.body.dataset.tour = 'false';
  render();
  if (open) void prepare();
}
