/**
 * Safe coordinate mapping and semantic DOM helpers for driving the Flutter
 * phone iframe (normalized screen regions) and the same-origin LOGSPY panel
 * iframe (real DOM elements and React controlled inputs).
 */
import type { OverlayRect } from './overlay';

export function safePanelDoc(frame: HTMLIFrameElement): Document | null {
  try {
    return frame.contentDocument ?? null;
  } catch {
    return null;
  }
}

export function isVisible(el: HTMLElement | null | undefined): el is HTMLElement {
  if (!el) return false;
  const r = el.getBoundingClientRect();
  return r.width > 0 && r.height > 0;
}

/** Map a normalized `(nx, ny)` point inside the phone screen to viewport coords. */
export function phoneViewportPoint(
  frame: HTMLIFrameElement,
  nx: number,
  ny: number,
): { x: number; y: number } {
  const r = frame.getBoundingClientRect();
  return {
    x: r.left + r.width * nx,
    y: r.top + r.height * ny,
  };
}

/** Map a normalized box inside the phone screen to a viewport rect. */
export function phoneViewportRect(
  frame: HTMLIFrameElement,
  nx: number,
  ny: number,
  nw: number,
  nh: number,
): OverlayRect {
  const r = frame.getBoundingClientRect();
  return {
    left: r.left + r.width * nx,
    top: r.top + r.height * ny,
    width: r.width * nw,
    height: r.height * nh,
  };
}

/** Map an element inside the same-origin panel iframe to a viewport rect. */
export function panelElementRect(
  frame: HTMLIFrameElement,
  el: HTMLElement | null | undefined,
): OverlayRect | null {
  if (!el) return null;
  try {
    el.scrollIntoView({ block: 'nearest', inline: 'nearest' });
  } catch {
    /* ignore */
  }
  const f = frame.getBoundingClientRect();
  const r = el.getBoundingClientRect();
  if (r.width <= 0 || r.height <= 0 || f.width <= 0 || f.height <= 0) return null;

  const rawLeft = f.left + r.left;
  const rawTop = f.top + r.top;
  const rawRight = rawLeft + r.width;
  const rawBottom = rawTop + r.height;

  const left = Math.max(f.left, rawLeft);
  const top = Math.max(f.top, rawTop);
  const right = Math.min(f.right, rawRight);
  const bottom = Math.min(f.bottom, rawBottom);

  if (right - left <= 2 || bottom - top <= 2) return null;
  return { left, top, width: right - left, height: bottom - top };
}

export function rectCenter(rect: OverlayRect): { x: number; y: number } {
  return {
    x: rect.left + rect.width / 2,
    y: rect.top + rect.height / 2,
  };
}

export async function waitForPanelEl<T extends HTMLElement>(
  frame: HTMLIFrameElement,
  finder: (doc: Document) => T | null,
  timeoutMs = 3000,
  signal?: AbortSignal,
): Promise<T | null> {
  const started = performance.now();
  while (performance.now() - started < timeoutMs) {
    if (signal?.aborted) return null;
    const doc = safePanelDoc(frame);
    if (doc) {
      const found = finder(doc);
      if (found && isVisible(found)) return found;
    }
    await new Promise((r) => setTimeout(r, 90));
  }
  return null;
}

/** Update a React controlled input/textarea using the native prototype setter. */
export function setReactValue(
  el: HTMLInputElement | HTMLTextAreaElement,
  value: string,
): void {
  const view = el.ownerDocument.defaultView ?? window;
  const proto =
    el.tagName === 'TEXTAREA'
      ? view.HTMLTextAreaElement.prototype
      : view.HTMLInputElement.prototype;
  const setter = Object.getOwnPropertyDescriptor(proto, 'value')?.set;
  if (setter) setter.call(el, value);
  else el.value = value;
  el.dispatchEvent(new view.Event('input', { bubbles: true }));
  el.dispatchEvent(new view.Event('change', { bubbles: true }));
}

export function clickPanelEl(el: HTMLElement | null | undefined): boolean {
  if (!el) return false;
  try {
    el.focus?.();
    el.click();
    return true;
  } catch {
    return false;
  }
}

// ---------- Semantic finders inside panel iframe ----------

export function findNavTab(doc: Document, name: string): HTMLElement | null {
  const target = name === 'Routing' ? 'Routes' : name;
  const buttons = Array.from(doc.querySelectorAll<HTMLElement>('nav button'));
  return (
    buttons.find((b) => isVisible(b) && (b.textContent ?? '').trim() === target) ??
    buttons.find((b) => isVisible(b) && (b.textContent ?? '').trim().toLowerCase() === target.toLowerCase()) ??
    null
  );
}

export function findTrackingSwitch(doc: Document): HTMLElement | null {
  const switches = Array.from(doc.querySelectorAll<HTMLElement>('button[role="switch"], [role="switch"]'));
  return switches.find((s) => isVisible(s)) ?? null;
}

export function findButtonByText(doc: Document, pattern: RegExp): HTMLElement | null {
  const buttons = Array.from(doc.querySelectorAll<HTMLElement>('button'));
  return (
    buttons.find((b) => {
      if (!isVisible(b)) return false;
      const label = (b.getAttribute('aria-label') ?? '').trim();
      const text = (b.textContent ?? '').trim();
      return pattern.test(text) || pattern.test(label);
    }) ?? null
  );
}

export function findMenuItem(doc: Document, pattern: RegExp): HTMLElement | null {
  const items = Array.from(doc.querySelectorAll<HTMLElement>('[role="menuitem"]'));
  return (
    items.find((item) => isVisible(item) && pattern.test((item.textContent ?? '').trim())) ??
    null
  );
}

export function findTopNavLink(doc: Document, pattern: RegExp): HTMLElement | null {
  const links = Array.from(doc.querySelectorAll<HTMLElement>('header nav a, header nav button'));
  return (
    links.find((el) => isVisible(el) && pattern.test((el.textContent ?? '').trim())) ??
    null
  );
}

export function findConsoleTextarea(doc: Document): HTMLTextAreaElement | null {
  const el = doc.querySelector<HTMLTextAreaElement>('.logspy-input textarea');
  return el && isVisible(el) ? el : null;
}

export function findConsoleSearchInput(doc: Document): HTMLInputElement | null {
  const inputs = Array.from(
    doc.querySelectorAll<HTMLInputElement>(
      'input[placeholder*="filter" i], input[placeholder*="keyword" i], input[type="search"]',
    ),
  );
  return inputs.find((i) => isVisible(i)) ?? null;
}

export function findConsoleLatestRow(doc: Document, pattern: RegExp): HTMLElement | null {
  const rows = Array.from(doc.querySelectorAll<HTMLElement>('.console-item, [class*="console-item"]'));
  const matches = rows.filter((r) => isVisible(r) && pattern.test(r.textContent ?? ''));
  return matches.pop() ?? null;
}

export function findConsoleLatestExpandable(doc: Document): HTMLElement | null {
  // Prefer clicking inside the latest Cart updated row (never toolbar/footer buttons).
  const cartRow = findConsoleLatestRow(doc, /Cart updated/i);
  if (cartRow) {
    const rjv = cartRow.querySelector<HTMLElement>('.rjv-node, [data-expanded], .cursor-pointer');
    if (rjv && isVisible(rjv)) return rjv;
    return cartRow;
  }
  const candidates = Array.from(
    doc.querySelectorAll<HTMLElement>(
      '.console-item[role="button"], .console-item .rjv-node, .console-item [data-expanded]',
    ),
  ).filter((el) => {
    if (!isVisible(el) || el.closest('.logspy-input')) return false;
    const label = ((el.textContent ?? '') + ' ' + (el.getAttribute('aria-label') ?? '')).toLowerCase();
    if (/copy|download|clear|delete|trash|shortcut/.test(label)) return false;
    return true;
  });
  return candidates.pop() ?? null;
}

export function findConsoleLatestError(doc: Document): HTMLElement | null {
  const rows = Array.from(doc.querySelectorAll<HTMLElement>('.console-item, [class*="console-item"]'));
  const errors = rows.filter(
    (r) =>
      isVisible(r) &&
      (/Payment sheet failed|uncaught|Bad state|StateError/i.test(r.textContent ?? '') ||
        r.className.includes('error')),
  );
  return errors.pop() ?? null;
}

export function findNetworkRow(doc: Document, pattern: RegExp): HTMLElement | null {
  const rows = Array.from(doc.querySelectorAll<HTMLElement>('table tbody tr, [role="row"]'));
  const matches = rows.filter((r) => isVisible(r) && pattern.test(r.textContent ?? ''));
  return matches.pop() ?? null;
}

export function findNetworkRowMenuTrigger(row: HTMLElement): HTMLElement | null {
  const btns = Array.from(row.querySelectorAll<HTMLElement>('button'));
  return btns.reverse().find((b) => isVisible(b)) ?? null;
}

export function findDialogTextarea(doc: Document): HTMLTextAreaElement | null {
  const el = doc.querySelector<HTMLTextAreaElement>('[role="dialog"] textarea');
  return el && isVisible(el) ? el : null;
}

export function findDialogSubmitButton(doc: Document): HTMLElement | null {
  const el = doc.querySelector<HTMLElement>('[role="dialog"] button[type="submit"]');
  return el && isVisible(el) ? el : null;
}

export function findLiveStatusBadge(doc: Document): HTMLElement | null {
  const els = Array.from(doc.querySelectorAll<HTMLElement>('header span, header div, header button'));
  return (
    els.find((el) => isVisible(el) && /^(live|connected)$/i.test((el.textContent ?? '').trim())) ??
    null
  );
}

export function findSystemSections(doc: Document): HTMLElement[] {
  return Array.from(doc.querySelectorAll<HTMLElement>('.system-content section')).filter(isVisible);
}

export function findRouteTimelineNode(doc: Document): HTMLElement | null {
  const flowNodes = Array.from(doc.querySelectorAll<HTMLElement>('[data-flow-node-id]')).filter(isVisible);
  if (flowNodes.length > 0) {
    const productNode = flowNodes.find((n) => /\/product|LOGSPY Hoodie/i.test(n.textContent ?? ''));
    return productNode ?? flowNodes[flowNodes.length - 1];
  }
  const nodes = Array.from(doc.querySelectorAll<HTMLElement>('main ol li')).filter(isVisible);
  return nodes.pop() ?? null;
}

export function findSettingsTab(doc: Document, pattern: RegExp): HTMLElement | null {
  const tabs = Array.from(doc.querySelectorAll<HTMLElement>('[role="tab"]'));
  return tabs.find((t) => isVisible(t) && pattern.test((t.textContent ?? '').trim())) ?? null;
}

export function findLabScenariosCard(doc: Document): HTMLElement | null {
  const headings = Array.from(doc.querySelectorAll<HTMLElement>('h1, h2, h3'));
  const target = headings.find((h) => isVisible(h) && /Simulation Scenarios/i.test(h.textContent ?? ''));
  return target?.closest<HTMLElement>('div, section') ?? target ?? null;
}

export function findStorageRow(doc: Document, pattern: RegExp): HTMLElement | null {
  const rows = Array.from(doc.querySelectorAll<HTMLElement>('table tbody tr, [role="row"]'));
  return rows.find((r) => isVisible(r) && pattern.test(r.textContent ?? '')) ?? null;
}
