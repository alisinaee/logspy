/**
 * AI Computer-Use visual overlay engine:
 * - Smooth Bezier virtual cursor with floating action pill
 * - Glowing target highlight reticle with corner brackets
 * - Dual-ring tap/click ripple feedback
 * - Docked dark-glass virtual keyboard synced to live typing
 * - Compact floating playback control HUD (Pause / Resume / Skip / Stop)
 */

export interface OverlayRect {
  left: number;
  top: number;
  width: number;
  height: number;
}

export interface HudState {
  badge: string;
  label: string;
  progress: number; // 0..1
  paused?: boolean;
}

export interface TypeOptions {
  label?: string;
  onUpdate?: (valueSoFar: string) => void;
  enterKey?: boolean;
  delayMs?: number;
  signal?: AbortSignal;
}

export interface OverlayControlCallbacks {
  onPauseToggle?: () => void;
  onSkip?: () => void;
  onStop?: () => void;
}

const KB_ROWS: string[][] = [
  ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '/'],
  ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
  ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l'],
  ['SHIFT', 'z', 'x', 'c', 'v', 'b', 'n', 'm', 'BKSP'],
  ['SPACE', 'ENTER'],
];

const KEY_LABELS: Record<string, string> = {
  SHIFT: '⇧',
  BKSP: '⌫',
  SPACE: 'Space',
  ENTER: '↵',
};

const reducedMotion = () => window.matchMedia('(prefers-reduced-motion: reduce)').matches;
const easeInOutCubic = (t: number) => (t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2);

function makeAbortError(): Error {
  const err = new Error('Playback aborted');
  err.name = 'AbortError';
  return err;
}

export class AgentOverlay {
  private root: HTMLDivElement | null = null;
  private targetEl: HTMLDivElement | null = null;
  private ripplesEl: HTMLDivElement | null = null;
  private cursorEl: HTMLDivElement | null = null;
  private cursorTagEl: HTMLSpanElement | null = null;
  private kbEl: HTMLDivElement | null = null;
  private kbLabelEl: HTMLSpanElement | null = null;
  private kbStreamEl: HTMLSpanElement | null = null;
  private hudEl: HTMLDivElement | null = null;
  private hudBadgeEl: HTMLSpanElement | null = null;
  private hudTextEl: HTMLSpanElement | null = null;
  private hudFillEl: HTMLSpanElement | null = null;
  private hudPauseBtn: HTMLButtonElement | null = null;

  private keyMap = new Map<string, HTMLSpanElement>();
  private pos = { x: 240, y: 240 };
  private paused = false;
  private pauseWaiters: Array<() => void> = [];
  private callbacks: OverlayControlCallbacks = {};

  private ensureMounted(): void {
    if (this.root) return;

    const root = document.createElement('div');
    root.id = 'agent-stage';
    root.setAttribute('aria-hidden', 'true');

    // Target highlight reticle
    const target = document.createElement('div');
    target.id = 'agent-target';
    target.dataset.accent = 'violet';
    target.innerHTML =
      '<i class="agent-corner tl"></i><i class="agent-corner tr"></i><i class="agent-corner bl"></i><i class="agent-corner br"></i>';

    // Ripple container
    const ripples = document.createElement('div');
    ripples.id = 'agent-ripples';

    // Virtual cursor + label pill
    const cursor = document.createElement('div');
    cursor.id = 'agent-cursor';
    cursor.innerHTML = `
      <svg class="agent-cursor-svg" width="28" height="28" viewBox="0 0 28 28" fill="none">
        <path d="M5.5 3.5L22.5 12.2L14.3 14.5L11.2 22.8L5.5 3.5Z" fill="#8b5cf6" stroke="#ffffff" stroke-width="2" stroke-linejoin="round"/>
      </svg>
      <span id="agent-cursor-tag"></span>
    `;
    const cursorTag = cursor.querySelector('#agent-cursor-tag') as HTMLSpanElement;

    // Virtual Keyboard HUD
    const kb = document.createElement('div');
    kb.id = 'agent-keyboard';
    const kbHead = document.createElement('div');
    kbHead.className = 'agent-kb-head';
    const kbLabel = document.createElement('span');
    kbLabel.className = 'agent-kb-label';
    kbLabel.textContent = 'Typing…';
    const kbStreamWrap = document.createElement('div');
    kbStreamWrap.className = 'agent-kb-stream-wrap';
    const kbStream = document.createElement('span');
    kbStream.id = 'agent-kb-stream';
    const caret = document.createElement('span');
    caret.className = 'agent-kb-caret';
    kbStreamWrap.append(kbStream, caret);
    kbHead.append(kbLabel, kbStreamWrap);
    kb.append(kbHead);

    const kbGrid = document.createElement('div');
    kbGrid.className = 'agent-kb-rows';
    for (const row of KB_ROWS) {
      const rowEl = document.createElement('div');
      rowEl.className = 'agent-kb-row';
      for (const key of row) {
        const keyEl = document.createElement('span');
        keyEl.className = 'agent-kb-key';
        if (key === 'SPACE') keyEl.classList.add('is-space');
        else if (key === 'ENTER') keyEl.classList.add('is-enter');
        else if (key === 'SHIFT' || key === 'BKSP') keyEl.classList.add('is-mod');
        keyEl.textContent = KEY_LABELS[key] ?? key.toUpperCase();
        keyEl.dataset.key = key;
        this.keyMap.set(key.toLowerCase(), keyEl);
        rowEl.append(keyEl);
      }
      kbGrid.append(rowEl);
    }
    kb.append(kbGrid);

    // Floating playback control HUD
    const hud = document.createElement('div');
    hud.id = 'agent-hud';
    hud.setAttribute('aria-hidden', 'false');
    hud.setAttribute('role', 'region');
    hud.setAttribute('aria-label', 'Automated demo playback controls');
    hud.innerHTML = `
      <span class="agent-hud-dot" aria-hidden="true"></span>
      <span class="agent-hud-badge"></span>
      <span class="agent-hud-text"></span>
      <div class="agent-hud-actions">
        <button type="button" class="agent-hud-btn" data-hud="pause" aria-label="Pause demo" title="Pause">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>
        </button>
        <button type="button" class="agent-hud-btn" data-hud="skip" aria-label="Skip step" title="Skip step">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M5 4l10 8-10 8V4zm12 0h2v16h-2V4z"/></svg>
        </button>
        <button type="button" class="agent-hud-btn is-stop" data-hud="stop" aria-label="Stop demo" title="Stop">
          <svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><rect x="5" y="5" width="14" height="14" rx="2"/></svg>
        </button>
      </div>
      <span class="agent-hud-track"><span class="agent-hud-fill"></span></span>
    `;

    const pauseBtn = hud.querySelector<HTMLButtonElement>('[data-hud="pause"]')!;
    const skipBtn = hud.querySelector<HTMLButtonElement>('[data-hud="skip"]')!;
    const stopBtn = hud.querySelector<HTMLButtonElement>('[data-hud="stop"]')!;

    pauseBtn.addEventListener('click', () => {
      this.togglePause();
      this.callbacks.onPauseToggle?.();
    });
    skipBtn.addEventListener('click', () => {
      this.setPaused(false);
      this.callbacks.onSkip?.();
    });
    stopBtn.addEventListener('click', () => {
      this.setPaused(false);
      this.callbacks.onStop?.();
    });

    root.append(target, ripples, cursor, kb, hud);
    document.body.append(root);

    this.root = root;
    this.targetEl = target;
    this.ripplesEl = ripples;
    this.cursorEl = cursor;
    this.cursorTagEl = cursorTag;
    this.kbEl = kb;
    this.kbLabelEl = kbLabel;
    this.kbStreamEl = kbStream;
    this.hudEl = hud;
    this.hudBadgeEl = hud.querySelector('.agent-hud-badge');
    this.hudTextEl = hud.querySelector('.agent-hud-text');
    this.hudFillEl = hud.querySelector('.agent-hud-fill');
    this.hudPauseBtn = pauseBtn;
  }

  onControls(callbacks: OverlayControlCallbacks): void {
    this.callbacks = callbacks;
  }

  isPaused(): boolean {
    return this.paused;
  }

  setPaused(next: boolean): void {
    if (this.paused === next) return;
    this.paused = next;
    if (this.hudEl) this.hudEl.dataset.paused = String(next);
    if (this.hudPauseBtn) {
      this.hudPauseBtn.setAttribute('aria-label', next ? 'Resume demo' : 'Pause demo');
      this.hudPauseBtn.title = next ? 'Resume' : 'Pause';
      this.hudPauseBtn.innerHTML = next
        ? '<svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M6 4l15 8-15 8V4z"/></svg>'
        : '<svg width="14" height="14" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><rect x="6" y="4" width="4" height="16" rx="1"/><rect x="14" y="4" width="4" height="16" rx="1"/></svg>';
    }
    if (!next) {
      const list = this.pauseWaiters.splice(0);
      for (const resolve of list) resolve();
    }
  }

  togglePause(): void {
    this.setPaused(!this.paused);
  }

  private async checkPause(signal?: AbortSignal): Promise<void> {
    if (signal?.aborted) throw makeAbortError();
    if (!this.paused) return;
    await new Promise<void>((resolve, reject) => {
      const onAbort = () => {
        const idx = this.pauseWaiters.indexOf(done);
        if (idx >= 0) this.pauseWaiters.splice(idx, 1);
        reject(makeAbortError());
      };
      const done = () => {
        signal?.removeEventListener('abort', onAbort);
        resolve();
      };
      signal?.addEventListener('abort', onAbort, { once: true });
      this.pauseWaiters.push(done);
    });
  }

  async wait(ms: number, signal?: AbortSignal): Promise<void> {
    if (signal?.aborted) throw makeAbortError();
    const slice = 50;
    let remaining = Math.max(0, ms);
    while (remaining > 0) {
      await this.checkPause(signal);
      const step = Math.min(slice, remaining);
      await new Promise<void>((resolve, reject) => {
        const id = window.setTimeout(() => {
          signal?.removeEventListener('abort', onAbort);
          resolve();
        }, step);
        const onAbort = () => {
          clearTimeout(id);
          reject(makeAbortError());
        };
        signal?.addEventListener('abort', onAbort, { once: true });
      });
      remaining -= step;
    }
  }

  private applyCursorPos(x: number, y: number): void {
    this.pos = { x, y };
    if (!this.cursorEl) return;
    this.cursorEl.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0)`;
    // Flip action pill to the left when close to the right edge.
    const nearRight = x > window.innerWidth - 240;
    const nearBottom = y > window.innerHeight - 64;
    this.cursorEl.dataset.flipX = String(nearRight);
    this.cursorEl.dataset.flipY = String(nearBottom);
  }

  show(startPoint?: { x: number; y: number }): void {
    this.ensureMounted();
    const point = startPoint ?? { x: window.innerWidth * 0.25, y: window.innerHeight * 0.7 };
    this.applyCursorPos(point.x, point.y);
    this.cursorEl?.classList.add('is-visible');
  }

  hide(): void {
    this.setPaused(false);
    this.cursorEl?.classList.remove('is-visible', 'is-clicking');
    this.clearHighlight();
    this.hideKeyboard();
    this.setHud(null);
  }

  setLabel(text: string): void {
    this.ensureMounted();
    if (!this.cursorTagEl) return;
    this.cursorTagEl.textContent = text;
    this.cursorTagEl.classList.toggle('is-visible', text.length > 0);
  }

  setHud(state: HudState | null): void {
    this.ensureMounted();
    if (!this.hudEl) return;
    if (!state) {
      this.hudEl.classList.remove('is-visible');
      return;
    }
    if (this.hudBadgeEl) this.hudBadgeEl.textContent = state.badge;
    if (this.hudTextEl) this.hudTextEl.textContent = state.label;
    if (this.hudFillEl) {
      this.hudFillEl.style.transform = `scaleX(${Math.max(0.04, Math.min(1, state.progress)).toFixed(3)})`;
    }
    if (typeof state.paused === 'boolean') this.setPaused(state.paused);
    this.hudEl.classList.add('is-visible');
  }

  highlightRect(rect: OverlayRect | null, accent: 'violet' | 'cyan' | 'emerald' = 'violet'): void {
    this.ensureMounted();
    if (!this.targetEl) return;
    if (!rect || rect.width <= 0 || rect.height <= 0) {
      this.clearHighlight();
      return;
    }
    const pad = 5;
    const x = Math.max(2, rect.left - pad);
    const y = Math.max(2, rect.top - pad);
    const w = Math.max(24, rect.width + pad * 2);
    const h = Math.max(24, rect.height + pad * 2);
    this.targetEl.dataset.accent = accent;
    this.targetEl.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0)`;
    this.targetEl.style.width = `${w.toFixed(1)}px`;
    this.targetEl.style.height = `${h.toFixed(1)}px`;
    this.targetEl.classList.add('is-visible');
  }

  clearHighlight(): void {
    this.targetEl?.classList.remove('is-visible');
  }

  spawnRipple(x: number, y: number, variant: 'click' | 'tap' = 'click'): void {
    this.ensureMounted();
    if (!this.ripplesEl) return;
    const r = document.createElement('span');
    r.className = `agent-ripple is-${variant}`;
    r.style.left = `${x}px`;
    r.style.top = `${y}px`;
    this.ripplesEl.append(r);
    window.setTimeout(() => r.remove(), 680);
  }

  async moveTo(
    tx: number,
    ty: number,
    label?: string,
    durationMs = 680,
    signal?: AbortSignal,
  ): Promise<void> {
    this.ensureMounted();
    this.cursorEl?.classList.add('is-visible');
    if (label !== undefined) this.setLabel(label);
    await this.checkPause(signal);

    if (reducedMotion() || durationMs <= 0) {
      this.applyCursorPos(tx, ty);
      await this.wait(120, signal);
      return;
    }

    const sx = this.pos.x;
    const sy = this.pos.y;
    const dx = tx - sx;
    const dy = ty - sy;
    const dist = Math.hypot(dx, dy);
    if (dist < 2) {
      this.applyCursorPos(tx, ty);
      return;
    }

    // Subtle organic arc perpendicular to the chord.
    const arc = Math.min(72, Math.max(18, dist * 0.16));
    const side = dx >= 0 ? -1 : 1;
    const cx = (sx + tx) / 2 + (-dy / dist) * arc * side;
    const cy = (sy + ty) / 2 + (dx / dist) * arc * side;

    const actualDuration = Math.min(920, Math.max(300, durationMs));
    let elapsed = 0;
    let last = performance.now();

    await new Promise<void>((resolve, reject) => {
      const tick = (now: number) => {
        if (signal?.aborted) return reject(makeAbortError());
        const dt = now - last;
        last = now;
        if (!this.paused) {
          elapsed += Math.min(dt, 64);
        }
        const rawT = Math.min(1, elapsed / actualDuration);
        const t = easeInOutCubic(rawT);
        const inv = 1 - t;
        const x = inv * inv * sx + 2 * inv * t * cx + t * t * tx;
        const y = inv * inv * sy + 2 * inv * t * cy + t * t * ty;
        this.applyCursorPos(x, y);
        if (rawT >= 1) resolve();
        else requestAnimationFrame(tick);
      };
      requestAnimationFrame(tick);
    });
  }

  async clickAt(
    x: number,
    y: number,
    label?: string,
    variant: 'click' | 'tap' = 'click',
    signal?: AbortSignal,
  ): Promise<void> {
    await this.moveTo(x, y, label, 580, signal);
    await this.wait(110, signal);
    this.cursorEl?.classList.add('is-clicking');
    this.spawnRipple(x, y, variant);
    await this.wait(170, signal);
    this.cursorEl?.classList.remove('is-clicking');
    await this.wait(120, signal);
  }

  private flashKey(keyName: string, ms = 115): void {
    const el = this.keyMap.get(keyName.toLowerCase());
    if (!el) return;
    el.classList.add('is-pressed');
    window.setTimeout(() => el.classList.remove('is-pressed'), ms);
  }

  showKeyboard(label = 'Typing…'): void {
    this.ensureMounted();
    if (this.kbLabelEl) this.kbLabelEl.textContent = label;
    if (this.kbStreamEl) this.kbStreamEl.textContent = '';
    this.kbEl?.classList.add('is-visible');
  }

  hideKeyboard(): void {
    this.kbEl?.classList.remove('is-visible');
  }

  async typeText(text: string, options: TypeOptions = {}): Promise<void> {
    const { label = 'Typing…', onUpdate, enterKey = false, delayMs = 48, signal } = options;
    this.showKeyboard(label);
    await this.wait(220, signal);

    let soFar = '';
    for (let i = 0; i < text.length; i++) {
      await this.checkPause(signal);
      const ch = text[i];
      soFar += ch;
      if (this.kbStreamEl) this.kbStreamEl.textContent = soFar;
      onUpdate?.(soFar);

      if (ch === ' ') {
        this.flashKey('space', 120);
      } else {
        const isUpper = ch >= 'A' && ch <= 'Z';
        if (isUpper) this.flashKey('shift', 140);
        this.flashKey(ch.toLowerCase(), 115);
      }

      const jitter = reducedMotion() ? 10 : Math.floor((i % 3) * 10);
      await this.wait(reducedMotion() ? 18 : delayMs + jitter, signal);
    }

    if (enterKey) {
      await this.wait(180, signal);
      this.flashKey('enter', 200);
      await this.wait(220, signal);
    } else {
      await this.wait(260, signal);
    }

    this.hideKeyboard();
  }
}
