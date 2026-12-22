import '../style.css';
import { initTabs, setTab } from '../tabs';
import { loadProgress, saveProgress } from '../tour/progress';
import { command, copyText, showInPanel, tap } from '../wire';
import { SimDevice } from './device';
import { persona, REPORTS } from './personas';

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;
const wall = $<HTMLUListElement>('wall');
const count = $<HTMLInputElement>('count');
const panel = $<HTMLIFrameElement>('panel-frame');
const params = new URLSearchParams(location.search);

interface Tile {
  device: SimDevice;
  li: HTMLLIElement;
  dirty: boolean;
}

const tiles: Tile[] = [];
const clamp = (n: number) => Math.min(24, Math.max(3, Math.round(n) || 8));
let selected: SimDevice | null = null;

function addTile(index: number): void {
  const device = new SimDevice(persona(index), index);
  const p = device.persona;
  const li = document.createElement('li');
  li.innerHTML = `<button type="button" class="tile">
    <span class="tile-os"></span>
    <span class="tile-user"></span>
    <span class="tile-app"></span>
    <span class="tile-screen"></span>
    ${p.problem ? `<span class="tile-report">${REPORTS[p.problem]}</span>` : ''}
    <span class="tile-state"></span>
    <span class="tile-last"></span>
  </button>`;
  const set = (cls: string, text: string) => (li.querySelector(`.${cls}`)!.textContent = text);
  set('tile-os', p.osLabel);
  set('tile-user', p.userName);
  set('tile-app', p.app);
  const tile: Tile = { device, li, dirty: true };
  device.onChange = () => (tile.dirty = true);
  li.firstElementChild!.addEventListener('click', () => open(device));
  tiles.push(tile);
  wall.append(li);
  void device.start();
}

function open(device: SimDevice): void {
  if (!device.room) return;
  selected = device;
  for (const t of tiles) {
    t.li.firstElementChild!.setAttribute('aria-current', String(t.device === device));
  }
  showInPanel(panel, device.room);
  setTab('panel');
}

function paint(t: Tile): void {
  const { device: d, li } = t;
  const button = li.firstElementChild as HTMLButtonElement;
  button.dataset.tracking = String(d.tracking);
  button.dataset.recording = String(Boolean(d.recordingSince));
  const set = (cls: string, text: string) => (button.querySelector(`.${cls}`)!.textContent = text);
  set('tile-screen', d.screen);
  set('tile-state', d.recordingSince ? `Recording, ${d.sent} sent` : d.tracking ? `Tracking, ${d.sent} sent` : 'Not tracked');
  set('tile-last', d.tracking ? d.last : '');
  t.dirty = false;
}

function setCount(n: number): void {
  while (tiles.length < n) addTile(tiles.length);
  while (tiles.length > n) {
    const t = tiles.pop()!;
    t.device.dispose();
    t.li.remove();
  }
  count.value = String(n);
  $('count-out').textContent = String(n);
}

count.addEventListener('input', () => {
  const n = clamp(Number(count.value));
  setCount(n);
  const url = new URL(location.href);
  url.searchParams.set('devices', String(n));
  history.replaceState(null, '', url);
});

// Guide and tour ----------------------------------------------------------

const ticked = new Set<string>();
function tick(id: string, text: string): void {
  if (ticked.has(id)) return;
  ticked.add(id);
  const li = $(id);
  li.dataset.done = 'true';
  li.querySelector('.step-num')!.textContent = '✓';
  li.insertAdjacentHTML('beforeend', '<span class="sr-only">, done</span>');
  $('fleet-status').textContent = text;
}

const progress = loadProgress();
const touring = params.get('tour') === '1' || params.get('step') === 'many-devices';
const tourBox = $('fleet-tour');

function finishTour(focus: boolean): void {
  $('fleet-task').hidden = true;
  $('fleet-done').hidden = false;
  if (focus) $('fleet-done-title').focus();
}

if (touring) {
  tourBox.hidden = false;
  progress.current = 9;
  saveProgress(progress);
  if (progress.done['many-devices']) finishTour(false);
  else $('fleet-tour-title').focus();
}

$('fleet-show').addEventListener('click', async () => {
  const device = tiles[0]?.device;
  if (!device?.room) return;
  open(device);
  await command(device.room, '/tracking on');
});
$('fleet-copy').addEventListener('click', (e) => void copyText($('fleet-install').textContent ?? '', e.currentTarget as HTMLElement));

/** The panel is showing this failing device's network list. */
function findingIt(): boolean {
  let hash = '';
  try {
    hash = panel.contentWindow?.location.hash ?? '';
  } catch {
    return false;
  }
  if (!hash.endsWith('#Network')) return false;
  return tiles.some((t) => t.device.failed && hash.includes(encodeURIComponent(t.device.room)));
}

tap((e) => {
  if (e.kind === 'upload') tick('guide-record', `Recording saved: ${e.tags.remark ?? ''}`);
});

// One timer for the whole wall. It stops while the tab is hidden.
let timer = 0;
let beat = 0;
function loop(): void {
  const now = performance.now();
  let tracked = 0;
  for (const t of tiles) {
    t.device.tick(now);
    if (t.dirty) paint(t);
    if (t.device.tracking) tracked += 1;
  }
  if (beat++ % 4 === 0) {
    $('summary').textContent = `${tracked} of ${tiles.length} tracked`;
    if (tracked > 0) {
      tick('guide-track', 'Tracking is on.');
      if (touring && !progress.done['many-devices']) {
        progress.done['many-devices'] = `${tracked} of ${tiles.length} tracked`;
        saveProgress(progress);
        finishTour(true);
      }
    }
    if (findingIt()) tick('guide-find', `Found the failing request${selected ? ` on ${selected.persona.userName}'s device` : ''}.`);
  }
}
function run(): void {
  clearInterval(timer);
  if (!document.hidden) timer = window.setInterval(loop, 250);
}
document.addEventListener('visibilitychange', run);

initTabs();
setCount(clamp(Number(params.get('devices') ?? 8)));
run();
