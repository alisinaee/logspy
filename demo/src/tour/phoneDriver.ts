/**
 * Same-origin postMessage bridge to the Flutter web example app.
 * Queries live widget bounding boxes (after smoothly scrolling them into view)
 * and dispatches real Flutter pointer events & TextField edits so the phone
 * responds natively with real ink splashes, dialogs, tabs, and routes.
 */
import type { OverlayRect } from './overlay';

export interface PhoneTargetRect extends OverlayRect {
  /** Logical center X inside Flutter viewport (for hover / tap). */
  logicalX: number;
  /** Logical center Y inside Flutter viewport (for hover / tap). */
  logicalY: number;
  /** Optional current value (e.g. for text fields). */
  value?: string;
}

interface PendingRequest {
  resolve: (value: any) => void;
  timer: number;
}

export class PhoneDriver {
  private frame: HTMLIFrameElement;
  private pending = new Map<string, PendingRequest>();
  private nextId = 1;
  private onMessage: (e: MessageEvent) => void;

  constructor(frame: HTMLIFrameElement) {
    this.frame = frame;
    this.onMessage = (e: MessageEvent) => {
      if (e.origin !== location.origin || e.source !== this.frame.contentWindow) return;
      const data = e.data as { type?: unknown; id?: unknown } | null;
      if (!data || data.type !== 'logspy-demo-reply' || typeof data.id !== 'string') return;
      const req = this.pending.get(data.id);
      if (!req) return;
      req.resolve(data);
    };
    window.addEventListener('message', this.onMessage);
  }

  dispose(): void {
    window.removeEventListener('message', this.onMessage);
    for (const req of Array.from(this.pending.values())) {
      req.resolve(null);
    }
    this.pending.clear();
  }

  private send(payload: Record<string, unknown>, timeoutMs = 2500, signal?: AbortSignal): Promise<any> {
    const win = this.frame.contentWindow;
    if (!win || signal?.aborted) return Promise.resolve(null);
    const id = `d-${this.nextId++}`;
    return new Promise((resolve) => {
      const finish = (val: any) => {
        if (!this.pending.has(id)) return;
        this.pending.delete(id);
        clearTimeout(timer);
        signal?.removeEventListener('abort', onAbort);
        resolve(val);
      };
      const onAbort = () => finish(null);
      const timer = window.setTimeout(() => finish(null), timeoutMs);
      this.pending.set(id, { resolve: finish, timer });
      signal?.addEventListener('abort', onAbort, { once: true });
      try {
        win.postMessage({ type: 'logspy-demo-cmd', id, ...payload }, location.origin);
      } catch {
        finish(null);
      }
    });
  }

  private fire(payload: Record<string, unknown>): void {
    const win = this.frame.contentWindow;
    if (!win) return;
    try {
      win.postMessage({ type: 'logspy-demo-cmd', id: `f-${this.nextId++}`, ...payload }, location.origin);
    } catch {
      /* ignore */
    }
  }

  /**
   * Smoothly scrolls the target widget into view inside Flutter and returns its
   * exact viewport bounding box mapped onto `deviceFrame.getBoundingClientRect()`.
   */
  async prepareTarget(target: string, signal?: AbortSignal): Promise<PhoneTargetRect | null> {
    const reply = await this.send({ action: 'prepare_target', target }, 2600, signal);
    if (!reply?.ok || !reply.rect || !reply.viewport) return null;

    const frameRect = this.frame.getBoundingClientRect();
    const vw = Number(reply.viewport.width);
    const vh = Number(reply.viewport.height);
    if (vw <= 0 || vh <= 0 || frameRect.width <= 0 || frameRect.height <= 0) return null;

    const sx = frameRect.width / vw;
    const sy = frameRect.height / vh;
    const r = reply.rect as { left: number; top: number; width: number; height: number };

    return {
      left: frameRect.left + r.left * sx,
      top: frameRect.top + r.top * sy,
      width: r.width * sx,
      height: r.height * sy,
      logicalX: r.left + r.width / 2,
      logicalY: r.top + r.height / 2,
      value: typeof reply.value === 'string' ? reply.value : undefined,
    };
  }

  /** Send a real mouse hover event so Flutter highlights the target button. */
  hover(logicalX: number, logicalY: number): void {
    this.fire({ action: 'hover', x: logicalX, y: logicalY });
  }

  /** Dispatch a real touch tap (down -> hold -> up) at exact logical coords. */
  async tap(logicalX: number, logicalY: number, signal?: AbortSignal): Promise<boolean> {
    const reply = await this.send({ action: 'tap', x: logicalX, y: logicalY }, 1600, signal);
    return Boolean(reply?.ok);
  }

  /** Live-update a registered Flutter TextField (character by character). */
  async typeText(target: string, text: string, signal?: AbortSignal): Promise<boolean> {
    const reply = await this.send({ action: 'type', target, text }, 1200, signal);
    return Boolean(reply?.ok);
  }

  /** Pop back to the home route and optionally switch the bottom tab. */
  async resetHome(tab?: number, signal?: AbortSignal): Promise<boolean> {
    const reply = await this.send({ action: 'reset_home', tab }, 1800, signal);
    return Boolean(reply?.ok);
  }
}
