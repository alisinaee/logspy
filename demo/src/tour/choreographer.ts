/**
 * Pixel-accurate AI computer-use choreography scripts for every tour step.
 * Uses `PhoneDriver` (live Flutter widget rects + real scrolling + real
 * pointer hover/tap + live TextField edits) and `panelDriver` (real DOM
 * elements inside the same-origin LOGSPY panel iframe).
 * Zero hardcoded screen coordinates!
 */
import { ask, command, showInPanel } from '../wire';
import type { AgentOverlay, OverlayRect } from './overlay';
import {
  clickPanelEl,
  findButtonByText,
  findConsoleLatestError,
  findConsoleLatestExpandable,
  findConsoleLatestRow,
  findConsoleSearchInput,
  findConsoleTextarea,
  findDialogSubmitButton,
  findDialogTextarea,
  findLabScenariosCard,
  findLiveStatusBadge,
  findMenuItem,
  findNavTab,
  findNetworkRow,
  findNetworkRowMenuTrigger,
  findRouteTimelineNode,
  findSettingsTab,
  findStorageRow,
  findSystemSections,
  findTopNavLink,
  findTrackingSwitch,
  panelElementRect,
  rectCenter,
  safePanelDoc,
  setReactValue,
  waitForPanelEl,
} from './panelDriver';
import type { PhoneDriver, PhoneTargetRect } from './phoneDriver';
import { STEPS, type Step } from './steps';

export const TOUR_RECORDING_NOTE = 'Checkout walkthrough from the tour';
const TOUR_UPLOAD_NOTE = 'Cart total looks wrong';

export interface ChoreographerDeps {
  overlay: AgentOverlay;
  phoneDriver: PhoneDriver;
  deviceFrame: HTMLIFrameElement;
  panelFrame: HTMLIFrameElement;
  getRoom: () => string | null;
  getUploadedFileId: () => string;
  onSubStep: (subIndex: number, total: number, label: string) => void;
  onStepComplete: (stepId: string, detail: string) => void;
  onHint: (text: string) => void;
  onEnsureTab: (tab: 'device' | 'panel') => void;
  onFocusFleetButton: () => OverlayRect | null;
}

export class TourChoreographer {
  private deps: ChoreographerDeps;
  private activeBadge = '';

  constructor(deps: ChoreographerDeps) {
    this.deps = deps;
  }

  private sub(step: Step, index: number, hudLabel?: string): void {
    const total = step.subSteps.length;
    const label = hudLabel ?? step.subSteps[index]?.label ?? step.label;
    this.deps.onSubStep(index, total, label);
    this.deps.overlay.setHud({
      badge: this.activeBadge || `${STEPS.findIndex((s) => s.id === step.id) + 1}/${STEPS.length}`,
      label: `${index + 1}/${total} · ${label}`,
      progress: (index + 0.5) / Math.max(1, total),
    });
  }

  /**
   * Scrolls a real Flutter widget into view, glides the cursor straight to its
   * exact live bounding box center, hovers it, and dispatches a real touch tap
   * synchronously with the visual ripple.
   */
  private async interactPhoneTarget(
    target: string,
    label: string,
    signal: AbortSignal,
    options?: {
      fallbackCmd?: string;
      accent?: 'violet' | 'cyan' | 'emerald';
      waitBeforeMs?: number;
      timeoutAttempts?: number;
      retryDelayMs?: number;
    },
  ): Promise<PhoneTargetRect | null> {
    const { overlay, phoneDriver } = this.deps;
    this.deps.onEnsureTab('device');
    if (options?.waitBeforeMs) await overlay.wait(options.waitBeforeMs, signal);

    const attempts = options?.timeoutAttempts ?? 3;
    const retryDelay = options?.retryDelayMs ?? 220;
    let rect: PhoneTargetRect | null = null;
    for (let i = 0; i < attempts; i++) {
      if (signal.aborted) return null;
      rect = await phoneDriver.prepareTarget(target, signal);
      if (rect) break;
      await overlay.wait(retryDelay, signal);
    }

    if (rect) {
      overlay.highlightRect(rect, options?.accent ?? 'violet');
      const cx = rect.left + rect.width / 2;
      const cy = rect.top + rect.height / 2;
      await overlay.moveTo(cx, cy, label, 580, signal);
      phoneDriver.hover(rect.logicalX, rect.logicalY);
      await overlay.wait(90, signal);
      // Fire real Flutter tap right as cursor clicks.
      overlay.spawnRipple(cx, cy, 'tap');
      const tapPromise = phoneDriver.tap(rect.logicalX, rect.logicalY, signal);
      await overlay.wait(120, signal);
      await tapPromise;
      await overlay.wait(140, signal);
      return rect;
    }

    const room = this.deps.getRoom();
    if (room && options?.fallbackCmd) {
      await command(room, options.fallbackCmd);
    }
    return null;
  }

  private async pointPhoneTarget(
    target: string,
    label: string,
    accent: 'violet' | 'cyan' | 'emerald',
    signal: AbortSignal,
  ): Promise<PhoneTargetRect | null> {
    const { overlay, phoneDriver } = this.deps;
    this.deps.onEnsureTab('device');
    const rect = await phoneDriver.prepareTarget(target, signal);
    if (!rect) return null;
    overlay.highlightRect(rect, accent);
    const cx = rect.left + rect.width / 2;
    const cy = rect.top + rect.height / 2;
    await overlay.moveTo(cx, cy, label, 580, signal);
    phoneDriver.hover(rect.logicalX, rect.logicalY);
    await overlay.wait(800, signal);
    return rect;
  }

  private async clickPanelTab(tabName: string, label: string, signal: AbortSignal): Promise<void> {
    this.deps.onEnsureTab('panel');
    const tabEl = await waitForPanelEl(
      this.deps.panelFrame,
      (doc) => findNavTab(doc, tabName),
      2000,
      signal,
    );
    if (tabEl) {
      const rect = panelElementRect(this.deps.panelFrame, tabEl);
      if (rect) {
        this.deps.overlay.highlightRect(rect, 'cyan');
        const c = rectCenter(rect);
        await this.deps.overlay.clickAt(c.x, c.y, label, 'click', signal);
        clickPanelEl(tabEl);
        return;
      }
    }
    const room = this.deps.getRoom();
    if (room) showInPanel(this.deps.panelFrame, room, tabName);
  }

  private async clickPanelElement(
    el: HTMLElement | null,
    label: string,
    accent: 'violet' | 'cyan' | 'emerald',
    signal: AbortSignal,
  ): Promise<boolean> {
    if (!el) return false;
    const rect = panelElementRect(this.deps.panelFrame, el);
    if (!rect) return false;
    this.deps.overlay.highlightRect(rect, accent);
    const c = rectCenter(rect);
    await this.deps.overlay.clickAt(c.x, c.y, label, 'click', signal);
    return clickPanelEl(el);
  }

  async runStep(
    step: Step,
    signal: AbortSignal,
    stepIndex?: number,
    totalSteps?: number,
  ): Promise<boolean> {
    const { overlay } = this.deps;
    const idx = stepIndex ?? Math.max(0, STEPS.findIndex((s) => s.id === step.id));
    const total = totalSteps ?? STEPS.length;
    this.activeBadge = `${idx + 1}/${total}`;
    const room = this.deps.getRoom();
    if (!room && step.id !== 'many-devices') {
      this.deps.onHint('The phone is still connecting. Try again in a moment.');
      return false;
    }

    const startRect = this.deps.deviceFrame.getBoundingClientRect();
    overlay.show({
      x: Math.max(80, startRect.left + startRect.width * 0.5),
      y: Math.max(80, startRect.top + startRect.height * 0.45),
    });

    try {
      switch (step.id) {
        case 'general-live':
          await this.runGeneralLive(step, signal);
          break;
        case 'general-network':
          await this.runGeneralNetwork(step, signal);
          break;
        case 'general-crash-routes':
          await this.runGeneralCrashRoutes(step, signal);
          break;
        case 'general-remote':
          await this.runGeneralRemote(step, room!, signal);
          break;
        case 'general-scale':
          await this.runGeneralScale(step, room!, signal);
          break;
        case 'console':
          await this.runConsole(step, signal);
          break;
        case 'network':
          await this.runNetwork(step, signal);
          break;
        case 'errors':
          await this.runErrors(step, signal);
          break;
        case 'routes':
          await this.runRoutes(step, signal);
          break;
        case 'storage':
          await this.runStorage(step, room!, signal);
          break;
        case 'system':
          await this.runSystem(step, signal);
          break;
        case 'viewer':
          await this.runViewer(step, signal);
          break;
        case 'remote-control':
          await this.runRemoteControl(step, room!, signal);
          break;
        case 'actions':
          await this.runActions(step, room!, signal);
          break;
        case 'recording':
          await this.runRecording(step, room!, signal);
          break;
        case 'phone-upload':
          await this.runPhoneUpload(step, signal);
          break;
        case 'admin-lab':
          await this.runAdminLab(step, room!, signal);
          break;
        case 'many-devices':
          await this.runManyDevices(step, signal);
          break;
        default:
          return false;
      }
      if (signal.aborted) return false;
      overlay.setHud({
        badge: this.activeBadge,
        label: `Done · ${step.label}`,
        progress: 1,
      });
      overlay.clearHighlight();
      await overlay.wait(600, signal);
      return true;
    } catch (err) {
      if ((err as Error)?.name === 'AbortError' || signal.aborted) return false;
      throw err;
    } finally {
      overlay.hide();
    }
  }

  private async runGeneralLive(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;
    this.sub(step, 0, 'Tap Hoodie + on phone');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('shop.hoodie_add', 'Tap Hoodie +', signal, {
      fallbackCmd: '/run Add to cart',
    });
    await overlay.wait(400, signal);

    this.sub(step, 1, 'Watch structured log arrive in Console');
    await this.clickPanelTab('Console', 'Open Console tab', signal);
    const row = await waitForPanelEl(
      panelFrame,
      (doc) => findConsoleLatestRow(doc, /Cart updated/i),
      2200,
      signal,
    );
    if (row) {
      const r = panelElementRect(panelFrame, row);
      if (r) {
        overlay.highlightRect(r, 'emerald');
        await overlay.moveTo(r.left + Math.min(180, r.width * 0.4), r.top + r.height / 2, 'Live log streamed!', 520, signal);
        await overlay.wait(650, signal);
      }
    }

    this.sub(step, 2, 'Expand JSON payload');
    const doc = safePanelDoc(panelFrame);
    const exp = doc ? findConsoleLatestExpandable(doc) : null;
    if (exp) {
      await this.clickPanelElement(exp, 'Expand payload map', 'violet', signal);
      await overlay.wait(850, signal);
    }
    this.deps.onStepComplete(step.id, 'Phone tap streamed live structured JSON to Console.');
  }

  private async runGeneralNetwork(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;
    this.sub(step, 0, 'Scroll & tap Checkout on phone');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('shop.hoodie_add', 'Ensure item in cart', signal, {
      fallbackCmd: '/run Add to cart',
    });
    await this.interactPhoneTarget('shop.checkout', 'Tap Checkout button', signal, {
      fallbackCmd: '/run Checkout',
      accent: 'emerald',
    });

    this.sub(step, 1, 'Close Order confirmed dialog');
    await this.interactPhoneTarget('dialog.close', 'Close Order confirmed dialog', signal, {
      waitBeforeMs: 400,
      timeoutAttempts: 18,
      retryDelayMs: 300,
      accent: 'cyan',
    });

    this.sub(step, 2, 'Inspect redacted auth & copy cURL');
    await this.clickPanelTab('Network', 'Open Network tab', signal);
    const netRow = await waitForPanelEl(
      panelFrame,
      (doc) => findNetworkRow(doc, /posts|jsonplaceholder/i),
      2800,
      signal,
    );
    if (netRow) {
      await this.clickPanelElement(netRow, 'Inspect POST /posts', 'cyan', signal);
      await overlay.wait(650, signal);
    }
    const doc = safePanelDoc(panelFrame);
    let curlBtn = doc ? findButtonByText(doc, /copy as curl/i) : null;
    if (!curlBtn && netRow) {
      const menuBtn = findNetworkRowMenuTrigger(netRow);
      if (menuBtn) {
        await this.clickPanelElement(menuBtn, 'Open request menu', 'violet', signal);
        await overlay.wait(350, signal);
        curlBtn = await waitForPanelEl(panelFrame, (d) => findMenuItem(d, /copy as curl/i), 1200, signal);
      }
    }
    if (curlBtn) {
      await this.clickPanelElement(curlBtn, 'Copy as cURL · Auth redacted', 'emerald', signal);
      await overlay.wait(650, signal);
    }
    this.deps.onStepComplete(step.id, 'Captured POST /posts with auth header redacted.');
  }

  private async runGeneralCrashRoutes(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;
    this.sub(step, 0, 'Push & pop /product screen');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('shop.hoodie_card', 'Open /product', signal, {
      fallbackCmd: '/run Open product',
    });
    await overlay.wait(650, signal);
    await this.interactPhoneTarget('product.back', 'Pop back to Shop', signal, {
      fallbackCmd: '/run Go back',
      accent: 'cyan',
    });

    this.sub(step, 1, 'Trigger checkout crash on phone');
    await this.interactPhoneTarget('shop.crash', 'Simulate crash', signal, {
      fallbackCmd: '/run Break checkout',
      accent: 'violet',
    });
    await overlay.wait(500, signal);

    this.sub(step, 2, 'Check the flow map & stack trace');
    await this.clickPanelTab('Routing', 'Review the flow map', signal);
    const node = await waitForPanelEl(panelFrame, findRouteTimelineNode, 1600, signal);
    if (node) {
      const r = panelElementRect(panelFrame, node);
      if (r) {
        overlay.highlightRect(r, 'emerald');
        const c = rectCenter(r);
        await overlay.moveTo(c.x, c.y, 'Flow map recorded', 500, signal);
        await overlay.wait(650, signal);
      }
    }
    await this.clickPanelTab('Console', 'Inspect crash stack trace', signal);
    const errRow = await waitForPanelEl(panelFrame, findConsoleLatestError, 2200, signal);
    if (errRow) {
      await this.clickPanelElement(errRow, 'Expand Dart stack trace', 'cyan', signal);
      await overlay.wait(850, signal);
    }
    this.deps.onStepComplete(step.id, 'Captured route journey and uncaught Dart stack trace.');
  }

  private async runGeneralRemote(step: Step, room: string, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;
    await phoneDriver.resetHome(0, signal);

    this.sub(step, 0, 'Type /run Add to cart in Console');
    await this.clickPanelTab('Console', 'Open Console tab', signal);
    const ta = await waitForPanelEl(panelFrame, findConsoleTextarea, 2000, signal);
    if (ta) {
      await this.clickPanelElement(ta, 'Focus command bar', 'cyan', signal);
      await overlay.typeText('/run Add to cart', {
        label: 'Running remote action…',
        enterKey: true,
        onUpdate: (val) => setReactValue(ta, val),
        signal,
      });
      const runBtn = safePanelDoc(panelFrame)
        ? findButtonByText(safePanelDoc(panelFrame)!, /^run$/i)
        : null;
      if (runBtn) await this.clickPanelElement(runBtn, 'Execute command', 'emerald', signal);
      else await command(room, '/run Add to cart');
    } else {
      await command(room, '/run Add to cart');
    }

    this.sub(step, 1, 'Watch phone cart update live');
    await overlay.wait(450, signal);
    await this.pointPhoneTarget('shop.cart_badge', 'Cart updated remotely!', 'emerald', signal);

    this.sub(step, 2, 'Tap floating LS bubble for on-device viewer');
    await this.interactPhoneTarget('viewer.bubble', 'Open on-device LS viewer', signal, {
      fallbackCmd: '/run Open viewer',
      accent: 'violet',
      timeoutAttempts: 4,
    });
    await overlay.wait(1000, signal);
    this.deps.onStepComplete(step.id, 'Ran remote action & opened on-device LS viewer.');
  }

  private async runGeneralScale(step: Step, room: string, signal: AbortSignal): Promise<void> {
    const { overlay, panelFrame } = this.deps;
    this.deps.onEnsureTab('panel');

    this.sub(step, 0, 'Open remote Admin Settings');
    if (panelFrame.contentWindow) panelFrame.contentWindow.location.hash = '#/settings';
    const captureTab = await waitForPanelEl(
      panelFrame,
      (doc) => findSettingsTab(doc, /^capture$/i),
      2200,
      signal,
    );
    if (captureTab) {
      await this.clickPanelElement(captureTab, 'Capture policy rules', 'violet', signal);
      await overlay.wait(700, signal);
    }

    this.sub(step, 1, 'Preview rules in LOGSPY Lab');
    const labLink = await waitForPanelEl(panelFrame, (doc) => findTopNavLink(doc, /^lab$/i), 1500, signal);
    if (labLink) await this.clickPanelElement(labLink, 'Open LOGSPY Lab', 'cyan', signal);
    else if (panelFrame.contentWindow) panelFrame.contentWindow.location.hash = '#/lab';
    const scenarios = await waitForPanelEl(panelFrame, findLabScenariosCard, 2000, signal);
    if (scenarios) {
      const r = panelElementRect(panelFrame, scenarios);
      if (r) {
        overlay.highlightRect(r, 'cyan');
        await overlay.moveTo(r.left + Math.min(200, r.width * 0.4), r.top + 32, 'Dry-run draft rules', 520, signal);
        await overlay.wait(800, signal);
      }
    }

    this.sub(step, 2, 'Launch Many Devices Fleet Wall');
    showInPanel(panelFrame, room, 'Console');
    const fleetRect = this.deps.onFocusFleetButton();
    if (fleetRect) {
      overlay.highlightRect(fleetRect, 'emerald');
      const c = rectCenter(fleetRect);
      await overlay.moveTo(c.x, c.y, 'Open Fleet Wall →', 520, signal);
      await overlay.wait(800, signal);
    }
    this.deps.onStepComplete(step.id, 'Completed general overview across policy, Lab & Fleet.');
  }

  private async runConsole(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;

    // 1. Tap real Add / + button on LOGSPY Hoodie
    this.sub(step, 0, 'Tap real "Add" button on LOGSPY Hoodie');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('shop.hoodie_add', 'Tap Hoodie Add (+)', signal, {
      fallbackCmd: '/run Add to cart',
    });
    await overlay.wait(400, signal);

    // 2. Open Console & highlight live Cart updated row
    this.sub(step, 1, 'Open Console & inspect structured log');
    await this.clickPanelTab('Console', 'Open Console tab', signal);
    const row = await waitForPanelEl(
      panelFrame,
      (doc) => findConsoleLatestRow(doc, /Cart updated/i),
      2200,
      signal,
    );
    if (row) {
      const rect = panelElementRect(panelFrame, row);
      if (rect) {
        overlay.highlightRect(rect, 'emerald');
        await overlay.moveTo(
          rect.left + Math.min(180, rect.width * 0.4),
          rect.top + rect.height / 2,
          'Structured payload arrived',
          520,
          signal,
        );
        await overlay.wait(650, signal);
      }
    }

    // 3. Expand JSON payload & filter live with Virtual Keyboard
    this.sub(step, 2, 'Expand payload & filter logs');
    const doc = safePanelDoc(panelFrame);
    const exp = doc ? findConsoleLatestExpandable(doc) : null;
    if (exp) {
      await this.clickPanelElement(exp, 'Expand payload map', 'violet', signal);
      await overlay.wait(650, signal);
    }

    const search = await waitForPanelEl(panelFrame, findConsoleSearchInput, 1400, signal);
    if (search) {
      await this.clickPanelElement(search, 'Focus Keyword filter', 'cyan', signal);
      await overlay.typeText('Cart', {
        label: 'Filtering Console logs…',
        onUpdate: (val) => setReactValue(search, val),
        signal,
      });
      await overlay.wait(1100, signal);
      setReactValue(search, '');
    }
    this.deps.onStepComplete('console', 'Tapped Hoodie Add on phone & filtered Cart log in Console.');
  }

  private async runNetwork(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;

    // 1. Ensure cart has an item, smoothly scroll to Checkout, tap it & dismiss dialog
    this.sub(step, 0, 'Scroll to Checkout & tap it live');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('shop.hoodie_add', 'Ensure item in cart', signal, {
      fallbackCmd: '/run Add to cart',
    });
    await this.interactPhoneTarget('shop.checkout', 'Tap Checkout button', signal, {
      fallbackCmd: '/run Checkout',
      accent: 'emerald',
    });
    // Wait for POST /posts -> Order confirmed dialog and click its real Close button!
    await this.interactPhoneTarget('dialog.close', 'Close Order confirmed dialog', signal, {
      waitBeforeMs: 400,
      timeoutAttempts: 18,
      retryDelayMs: 300,
      accent: 'cyan',
    });

    // 2. Open Network tab & click POST /posts row
    this.sub(step, 1, 'Open Network & inspect redacted header');
    await this.clickPanelTab('Network', 'Open Network tab', signal);
    const netRow = await waitForPanelEl(
      panelFrame,
      (doc) => findNetworkRow(doc, /posts|jsonplaceholder/i),
      2800,
      signal,
    );
    if (netRow) {
      await this.clickPanelElement(netRow, 'Inspect POST /posts', 'cyan', signal);
      await overlay.wait(700, signal);
    }

    // 3. Copy as cURL
    this.sub(step, 2, 'Copy request as cURL (secrets hidden)');
    const doc = safePanelDoc(panelFrame);
    let curlBtn = doc ? findButtonByText(doc, /copy as curl/i) : null;
    if (!curlBtn && netRow) {
      const menuBtn = findNetworkRowMenuTrigger(netRow);
      if (menuBtn) {
        await this.clickPanelElement(menuBtn, 'Open request menu', 'violet', signal);
        await overlay.wait(350, signal);
        curlBtn = await waitForPanelEl(panelFrame, (d) => findMenuItem(d, /copy as curl/i), 1200, signal);
      }
    }
    if (curlBtn) {
      await this.clickPanelElement(curlBtn, 'Copy as cURL · Auth redacted', 'emerald', signal);
      await overlay.wait(650, signal);
    }
    this.deps.onStepComplete('network', 'POST /posts sent via real Checkout with auth redacted.');
  }

  private async runErrors(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;

    // 1. Scroll down to real "Simulate checkout crash" button & tap it
    this.sub(step, 0, 'Scroll to Simulate checkout crash & tap');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('shop.crash', 'Tap Simulate checkout crash', signal, {
      fallbackCmd: '/run Break checkout',
      accent: 'violet',
    });
    await overlay.wait(600, signal);

    // 2. Open Console & highlight red error row
    this.sub(step, 1, 'Spot uncaught error in Console');
    await this.clickPanelTab('Console', 'Switch to Console', signal);
    const errRow = await waitForPanelEl(panelFrame, findConsoleLatestError, 2400, signal);
    if (errRow) {
      const rect = panelElementRect(panelFrame, errRow);
      if (rect) {
        overlay.highlightRect(rect, 'violet');
        await overlay.moveTo(
          rect.left + Math.min(200, rect.width * 0.4),
          rect.top + rect.height / 2,
          'Uncaught StateError arrived',
          520,
          signal,
        );
        await overlay.wait(600, signal);
      }

      // 3. Click error row to expand full Dart stack trace
      this.sub(step, 2, 'Inspect full stack trace');
      await this.clickPanelElement(errRow, 'Expand Dart stack trace', 'cyan', signal);
      await overlay.wait(900, signal);
    }
    this.deps.onStepComplete('errors', 'Triggered real crash button & inspected Dart stack trace.');
  }

  private async runRoutes(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;

    // 1. Scroll up to Hoodie card & tap it to push /product
    this.sub(step, 0, 'Tap LOGSPY Hoodie card (/product)');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('shop.hoodie_card', 'Tap Hoodie card', signal, {
      fallbackCmd: '/run Open product',
    });
    await overlay.wait(900, signal);

    // 2. Tap real AppBar back arrow to pop /product
    this.sub(step, 1, 'Tap Back arrow to return to Shop');
    await this.interactPhoneTarget('product.back', 'Tap AppBar Back', signal, {
      fallbackCmd: '/run Go back',
      accent: 'cyan',
    });
    await overlay.wait(600, signal);

    // 3. Open Routes tab & highlight real timeline item
    this.sub(step, 2, 'Review the flow map in Routes');
    await this.clickPanelTab('Routing', 'Open the flow map', signal);
    const node = await waitForPanelEl(panelFrame, findRouteTimelineNode, 1800, signal);
    if (node) {
      const r = panelElementRect(panelFrame, node);
      if (r) {
        overlay.highlightRect(r, 'emerald');
        const c = rectCenter(r);
        await overlay.moveTo(c.x, c.y, 'Recorded push & pop', 520, signal);
        await overlay.wait(900, signal);
      }
    }
    this.deps.onStepComplete('routes', 'Pushed & popped /product live; flow map updated.');
  }

  private async runStorage(step: Step, room: string, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;

    // 1. Tap real Prefs bottom tab, type new demo_user live, tap Save, toggle switch
    this.sub(step, 0, 'Open Prefs, type demo_user & save');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('nav.prefs', 'Tap Prefs tab', signal, {
      accent: 'cyan',
    });
    await overlay.wait(350, signal);

    const inputRect = await this.interactPhoneTarget('prefs.user_input', 'Focus demo_user field', signal, {
      accent: 'violet',
    });
    const nextUser = inputRect?.value === 'Sara' ? 'Alex' : 'Sara';
    await overlay.typeText(nextUser, {
      label: `Typing "${nextUser}" in Flutter TextField…`,
      delayMs: 70,
      onUpdate: (val) => {
        void phoneDriver.typeText('prefs.user_input', val, signal);
      },
      signal,
    });
    await this.interactPhoneTarget('prefs.user_save', 'Tap Save button', signal, {
      fallbackCmd: '/run Change a setting',
      accent: 'emerald',
    });
    await this.interactPhoneTarget('prefs.beta_switch', 'Toggle feature_beta_ui', signal, {
      accent: 'violet',
    });

    // 2. Open Storage tab
    this.sub(step, 1, 'Switch to Storage tab in panel');
    await this.clickPanelTab('Storage', 'Open Storage tab', signal);
    await overlay.wait(400, signal);

    // 3. Click real Refresh button & highlight updated demo_user row
    this.sub(step, 2, 'Refresh live SharedPreferences');
    const refreshBtn = await waitForPanelEl(
      panelFrame,
      (doc) => findButtonByText(doc, /refresh/i),
      1800,
      signal,
    );
    if (refreshBtn) {
      await this.clickPanelElement(refreshBtn, 'Refresh AppStorage', 'emerald', signal);
    } else {
      void ask(room, 'refresh', 'AppStorage');
    }
    await overlay.wait(700, signal);

    const userRow = await waitForPanelEl(
      panelFrame,
      (doc) => findStorageRow(doc, /demo_user/i),
      2600,
      signal,
    );
    if (userRow) {
      const r = panelElementRect(panelFrame, userRow);
      if (r) {
        overlay.highlightRect(r, 'emerald');
        await overlay.moveTo(r.left + r.width * 0.4, r.top + r.height / 2, `demo_user = "${nextUser}"`, 520, signal);
        await overlay.wait(850, signal);
      }
    }
    this.deps.onStepComplete('storage', `Saved demo_user="${nextUser}" live & refreshed Storage.`);
  }

  private async runSystem(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, panelFrame } = this.deps;

    // 1. Open System tab
    this.sub(step, 0, 'Open System diagnostics tab');
    await this.clickPanelTab('System', 'Open System tab', signal);
    await overlay.wait(600, signal);

    // 2. Highlight real .system-content sections
    this.sub(step, 1, 'Inspect OS, model & SDK version');
    const doc = safePanelDoc(panelFrame);
    const sections = doc ? findSystemSections(doc) : [];
    for (const section of sections.slice(0, 2)) {
      const r = panelElementRect(panelFrame, section);
      if (r) {
        overlay.highlightRect(r, 'cyan');
        const heading = (section.querySelector('h3')?.textContent ?? 'System info').trim();
        await overlay.moveTo(r.left + Math.min(180, r.width * 0.4), r.top + 28, heading, 560, signal);
        await overlay.wait(700, signal);
      }
    }

    // 3. Highlight real Live badge in panel header
    this.sub(step, 2, 'Verify live connection telemetry');
    const liveBadge = doc ? findLiveStatusBadge(doc) : null;
    if (liveBadge) {
      const r = panelElementRect(panelFrame, liveBadge);
      if (r) {
        overlay.highlightRect(r, 'emerald');
        const c = rectCenter(r);
        await overlay.moveTo(c.x, c.y, 'Live WebSocket active', 520, signal);
        await overlay.wait(700, signal);
      }
    }
    this.deps.onStepComplete('system', 'Inspected OS, device info and live SDK telemetry.');
  }

  private async runViewer(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver } = this.deps;

    // 1. Locate exact live floating LS bubble and tap it natively!
    this.sub(step, 0, 'Tap floating purple LS bubble');
    await phoneDriver.resetHome(0, signal);
    await this.interactPhoneTarget('viewer.bubble', 'Tap live LS bubble', signal, {
      fallbackCmd: '/run Open viewer',
      accent: 'violet',
      timeoutAttempts: 4,
    });
    await overlay.wait(1100, signal);

    // 2. Highlight open viewer inside the phone frame
    this.sub(step, 1, 'Browse logs directly on the phone');
    const frameRect = this.deps.deviceFrame.getBoundingClientRect();
    overlay.highlightRect(
      {
        left: frameRect.left + 8,
        top: frameRect.top + frameRect.height * 0.14,
        width: frameRect.width - 16,
        height: frameRect.height * 0.82,
      },
      'emerald',
    );
    await overlay.moveTo(
      frameRect.left + frameRect.width * 0.5,
      frameRect.top + frameRect.height * 0.48,
      'On-device LS viewer open',
      520,
      signal,
    );
    await overlay.wait(1200, signal);

    // 3. Done
    this.sub(step, 2, 'Ready for remote control');
    this.deps.onStepComplete('viewer', 'Tapped live LS bubble & opened on-device viewer.');
  }

  private async runRemoteControl(step: Step, room: string, signal: AbortSignal): Promise<void> {
    const { overlay, panelFrame } = this.deps;
    this.deps.onEnsureTab('panel');

    this.sub(step, 0, 'Switch Tracking OFF in panel');
    let sw = await waitForPanelEl(panelFrame, findTrackingSwitch, 2000, signal);
    if (sw) {
      await this.clickPanelElement(sw, 'Switch Tracking OFF', 'violet', signal);
    } else {
      await command(room, '/tracking off');
    }

    this.sub(step, 1, 'Capture paused — phone stays silent');
    await overlay.wait(1500, signal);

    this.sub(step, 2, 'Switch Tracking back ON');
    sw = await waitForPanelEl(panelFrame, findTrackingSwitch, 1800, signal);
    if (sw) {
      await this.clickPanelElement(sw, 'Switch Tracking ON', 'emerald', signal);
    } else {
      await command(room, '/tracking on');
    }
    await overlay.wait(600, signal);
    this.deps.onStepComplete('remote-control', 'Tracking went off and came back on.');
  }

  private async runActions(step: Step, room: string, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;

    // 1. Show Shop so user sees live cart badge update!
    await phoneDriver.resetHome(0, signal);

    this.sub(step, 0, 'Type /run Add to cart in Console');
    await this.clickPanelTab('Console', 'Open Console tab', signal);
    const ta = await waitForPanelEl(panelFrame, findConsoleTextarea, 2000, signal);
    if (ta) {
      await this.clickPanelElement(ta, 'Focus Console command bar', 'cyan', signal);
      await overlay.typeText('/run Add to cart', {
        label: 'Running remote command…',
        enterKey: true,
        onUpdate: (val) => setReactValue(ta, val),
        signal,
      });
      const runBtn = safePanelDoc(panelFrame)
        ? findButtonByText(safePanelDoc(panelFrame)!, /^run$/i)
        : null;
      if (runBtn) {
        await this.clickPanelElement(runBtn, 'Execute command', 'emerald', signal);
      } else {
        await command(room, '/run Add to cart');
      }
    } else {
      await command(room, '/run Add to cart');
    }

    // 2. Point cursor directly at the real cart_badge on the phone!
    this.sub(step, 1, 'Watch phone cart badge update live');
    await overlay.wait(450, signal);
    await this.pointPhoneTarget('shop.cart_badge', 'Cart updated remotely!', 'emerald', signal);

    // 3. Open Actions dropdown menu
    this.sub(step, 2, 'Open Actions dropdown menu');
    const actionsBtn = await waitForPanelEl(
      panelFrame,
      (doc) => findButtonByText(doc, /^actions$/i),
      1500,
      signal,
    );
    if (actionsBtn) {
      await this.clickPanelElement(actionsBtn, 'View registered Actions', 'violet', signal);
      await overlay.wait(1100, signal);
      safePanelDoc(panelFrame)?.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
    }
    this.deps.onStepComplete('actions', 'Executed /run Add to cart remotely on the phone.');
  }

  private async runRecording(step: Step, room: string, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver, panelFrame } = this.deps;

    // 1. Start recording
    this.sub(step, 0, 'Press Record in panel toolbar');
    await phoneDriver.resetHome(0, signal);
    await this.clickPanelTab('Console', 'Prepare Console', signal);
    const recBtn = await waitForPanelEl(
      panelFrame,
      (doc) => findButtonByText(doc, /^record$/i),
      2000,
      signal,
    );
    if (recBtn) {
      await this.clickPanelElement(recBtn, 'Start recording session', 'violet', signal);
    } else {
      await command(room, '/record start');
    }
    await overlay.wait(450, signal);

    // 2. Real interactive taps on Hoodie Add + Checkout + close dialog
    this.sub(step, 1, 'Reproduce cart & checkout live');
    await this.interactPhoneTarget('shop.hoodie_add', 'Add Hoodie (recording)', signal, {
      fallbackCmd: '/run Add to cart',
    });
    await this.interactPhoneTarget('shop.checkout', 'Checkout (recording)', signal, {
      fallbackCmd: '/run Checkout',
      accent: 'emerald',
    });
    await this.interactPhoneTarget('dialog.close', 'Close dialog', signal, {
      waitBeforeMs: 400,
      timeoutAttempts: 18,
      retryDelayMs: 300,
      accent: 'cyan',
    });

    // 3. Save recording with note typed via Virtual Keyboard
    this.sub(step, 2, 'Type bug note & save recording');
    const saveBtn = await waitForPanelEl(
      panelFrame,
      (doc) => findButtonByText(doc, /^save(\s+recording)?$/i),
      1800,
      signal,
    );
    let savedViaDialog = false;
    if (saveBtn) {
      await this.clickPanelElement(saveBtn, 'Open Save dialog', 'cyan', signal);
      const dialogTa = await waitForPanelEl(panelFrame, findDialogTextarea, 1800, signal);
      if (dialogTa) {
        await this.clickPanelElement(dialogTa, 'Focus recording note', 'violet', signal);
        await overlay.typeText(TOUR_RECORDING_NOTE, {
          label: 'Writing bug note…',
          delayMs: 36,
          onUpdate: (val) => setReactValue(dialogTa, val),
          signal,
        });
        const submit = safePanelDoc(panelFrame) ? findDialogSubmitButton(safePanelDoc(panelFrame)!) : null;
        if (submit) {
          await this.clickPanelElement(submit, 'Save recording', 'emerald', signal);
          savedViaDialog = true;
        }
      }
    }
    if (!savedViaDialog) {
      await command(room, `/record save ${TOUR_RECORDING_NOTE}`);
    }
    await overlay.wait(650, signal);

    // 4. Open replay view
    this.sub(step, 3, 'Replay saved session in Recordings');
    const fileId = this.deps.getUploadedFileId();
    if (fileId && panelFrame.contentWindow) {
      const url = `${location.protocol}//relay.logspy.demo/api/v1/log/download?fileId=${fileId}`;
      panelFrame.contentWindow.location.hash = `#/recordings/view?${new URLSearchParams({ url, device: room })}`;
      this.deps.onEnsureTab('panel');
      await overlay.wait(1200, signal);
    }
    if (fileId) this.deps.onStepComplete('recording', 'Recorded real checkout flow & opened replay.');
  }

  private async runPhoneUpload(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay, phoneDriver } = this.deps;
    const tap = (target: string, label: string) =>
      this.interactPhoneTarget(target, label, signal, { timeoutAttempts: 6 });
    const failed = () => {
      if (!signal.aborted) this.deps.onHint('Could not finish the upload. Try it by hand on the phone.');
    };

    this.sub(step, 0, 'Open the LS menu');
    await phoneDriver.resetHome(0, signal);
    if (!(await tap('viewer.bubble', 'Tap LS bubble'))) return failed();
    await overlay.wait(600, signal);

    this.sub(step, 1, 'Tap Upload logs');
    if (!(await tap('viewer.upload', 'Upload logs'))) return failed();
    await overlay.wait(600, signal);

    this.sub(step, 2, 'Write the note');
    if (!(await tap('viewer.upload.note', 'Add a note'))) return failed();
    await overlay.typeText(TOUR_UPLOAD_NOTE, {
      label: 'Writing note…',
      delayMs: 36,
      onUpdate: (val) => void phoneDriver.typeText('viewer.upload.note', val, signal),
      signal,
    });

    this.sub(step, 3, 'Send the upload');
    if (!(await tap('viewer.upload.send', 'Upload'))) return failed();
    await overlay.wait(1600, signal);
    await phoneDriver.resetHome(0, signal);
  }

  private async runAdminLab(step: Step, room: string, signal: AbortSignal): Promise<void> {
    const { overlay, panelFrame } = this.deps;
    this.deps.onEnsureTab('panel');

    // 1. Open Settings and click real Capture tab
    this.sub(step, 0, 'Open Settings for remote privacy rules');
    if (panelFrame.contentWindow) {
      panelFrame.contentWindow.location.hash = '#/settings';
    }
    const captureTab = await waitForPanelEl(
      panelFrame,
      (doc) => findSettingsTab(doc, /^capture$/i),
      2200,
      signal,
    );
    if (captureTab) {
      await this.clickPanelElement(captureTab, 'Inspect Capture policy tab', 'violet', signal);
      await overlay.wait(850, signal);
    } else {
      await overlay.wait(850, signal);
    }

    // 2. Click real Lab top nav link & highlight Simulation Scenarios card
    this.sub(step, 1, 'Open LOGSPY Lab to test draft rules');
    const labLink = await waitForPanelEl(
      panelFrame,
      (doc) => findTopNavLink(doc, /^lab$/i),
      1500,
      signal,
    );
    if (labLink) {
      await this.clickPanelElement(labLink, 'Open LOGSPY Lab', 'cyan', signal);
    } else if (panelFrame.contentWindow) {
      panelFrame.contentWindow.location.hash = '#/lab';
    }
    const scenarios = await waitForPanelEl(panelFrame, findLabScenariosCard, 2000, signal);
    if (scenarios) {
      const r = panelElementRect(panelFrame, scenarios);
      if (r) {
        overlay.highlightRect(r, 'cyan');
        await overlay.moveTo(r.left + Math.min(200, r.width * 0.4), r.top + 32, 'Dry-run draft rules', 560, signal);
        await overlay.wait(900, signal);
      }
    }

    // 3. Return to live device panel
    this.sub(step, 2, 'Return to live device panel');
    showInPanel(panelFrame, room, 'Console');
    await overlay.wait(650, signal);
    this.deps.onStepComplete('admin-lab', 'Explored remote Admin Settings and LOGSPY Lab.');
  }

  private async runManyDevices(step: Step, signal: AbortSignal): Promise<void> {
    const { overlay } = this.deps;
    this.sub(step, 0, 'Open Many Devices fleet wall');
    const fleetRect = this.deps.onFocusFleetButton();
    if (fleetRect) {
      overlay.highlightRect(fleetRect, 'emerald');
      const c = rectCenter(fleetRect);
      await overlay.moveTo(c.x, c.y, 'Click to launch Fleet Wall →', 600, signal);
      await overlay.wait(900, signal);
    }
  }
}
