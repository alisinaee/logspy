import '../style.css';
import { initTabs, setTab } from '../tabs';
import { AgentOverlay } from '../tour/overlay';
import {
  clickPanelEl,
  findNavTab,
  findTrackingSwitch,
  panelElementRect,
  rectCenter,
  waitForPanelEl,
} from '../tour/panelDriver';
import { loadProgress, saveProgress } from '../tour/progress';
import { STEPS } from '../tour/steps';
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
const overlay = new AgentOverlay();
let demoRunning = false;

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
const manyDevicesIdx = Math.max(0, STEPS.findIndex((s) => s.id === 'many-devices'));

function finishTour(focus: boolean): void {
  $('fleet-task').hidden = true;
  $('fleet-done').hidden = false;
  if (focus) $('fleet-done-title').focus();
}

if (touring) {
  tourBox.hidden = false;
  progress.current = manyDevicesIdx;
  saveProgress(progress);
  if (progress.done['many-devices']) finishTour(false);
  else $('fleet-tour-title').focus();
}

async function runFleetShowMe(): Promise<void> {
  if (demoRunning) return;
  const targetTile = tiles.find((t) => t.device.persona.problem) ?? tiles[0];
  const device = targetTile?.device;
  if (!device?.room) return;

  demoRunning = true;
  const showBtn = $<HTMLButtonElement>('fleet-show');
  showBtn.disabled = true;
  const abort = new AbortController();
  overlay.onControls({ onStop: () => abort.abort() });

  try {
    const tileBtn = targetTile.li.firstElementChild as HTMLElement;
    const tileRect = tileBtn.getBoundingClientRect();
    overlay.show({ x: window.innerWidth * 0.4, y: window.innerHeight * 0.25 });
    overlay.setHud({
      badge: `${manyDevicesIdx + 1}/${STEPS.length}`,
      label: `Selecting ${device.persona.userName}'s device`,
      progress: 0.3,
    });

    // 1. Click failing device tile
    overlay.highlightRect(tileRect, 'violet');
    await overlay.clickAt(tileRect.left + tileRect.width / 2, tileRect.top + tileRect.height / 2, `Open ${device.persona.userName}`, 'click', abort.signal);
    open(device);

    // 2. Click Tracking switch in panel
    overlay.setHud({
      badge: `${manyDevicesIdx + 1}/${STEPS.length}`,
      label: 'Enabling Tracking on demand',
      progress: 0.65,
    });
    const sw = await waitForPanelEl(panel, findTrackingSwitch, 2200, abort.signal);
    if (sw) {
      const r = panelElementRect(panel, sw);
      if (r) {
        overlay.highlightRect(r, 'emerald');
        const c = rectCenter(r);
        await overlay.clickAt(c.x, c.y, 'Turn Tracking ON', 'click', abort.signal);
        clickPanelEl(sw);
      }
    }
    if (!device.tracking) await command(device.room, '/tracking on');
    await overlay.wait(500, abort.signal);

    // 3. Switch panel to Network tab
    overlay.setHud({
      badge: `${manyDevicesIdx + 1}/${STEPS.length}`,
      label: 'Inspecting failing request in Network',
      progress: 0.95,
    });
    const netTab = await waitForPanelEl(panel, (doc) => findNavTab(doc, 'Network'), 1800, abort.signal);
    if (netTab) {
      const r = panelElementRect(panel, netTab);
      if (r) {
        overlay.highlightRect(r, 'cyan');
        const c = rectCenter(r);
        await overlay.clickAt(c.x, c.y, 'Open Network tab', 'click', abort.signal);
        clickPanelEl(netTab);
      }
    } else {
      showInPanel(panel, device.room, 'Network');
    }
    await overlay.wait(800, abort.signal);
  } catch {
    /* aborted */
  } finally {
    overlay.hide();
    showBtn.disabled = false;
    demoRunning = false;
  }
}

$('fleet-show').addEventListener('click', () => void runFleetShowMe());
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
