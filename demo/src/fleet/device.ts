/**
 * A simulated device. It does on the wire what the LOGSPY SDK does: creates
 * and joins a room, sends the same tags, keeps a history, answers the panel
 * and its remote commands, and uploads recordings. Nothing it "requests" is
 * ever sent anywhere.
 */
import { api, shortId, socketUrl, type Atom, type Message } from '../wire';
import { script, type Call, type Persona, type Step } from './personas';

const VERSION = '1.1.0';
const HISTORY = 400;
const RECORDING = 2000;
const NO_EVAL = 'LOGSPY cannot run code sent from the panel: Dart does not evaluate code at runtime. Type /help for what you can do.';

interface Connection {
  address: string;
  userId: string;
}

interface Item {
  type: string;
  timestamp: number;
  data: unknown;
}

export class SimDevice {
  readonly persona: Persona;
  readonly name: string;
  room = '';
  tracking = false;
  recordingSince = 0;
  screen = '/shop';
  sent = 0;
  last = '';
  failed = false;
  /** Called whenever something a tile shows has changed. */
  onChange: () => void = () => {};

  private ws: WebSocket | null = null;
  private self: Connection | null = null;
  private history: Message[] = [];
  private recording: Item[] = [];
  private values = new Map<string, unknown>();
  private steps: Step[] = [];
  private round = 0;
  private cart = 1;
  private nextStep: number;
  private nextPing = 0;
  private pending: { at: number; run: () => void }[] = [];
  private disposed = false;

  constructor(persona: Persona, index: number) {
    this.persona = persona;
    this.name = `${persona.os}/${persona.osVersion} logspy/${VERSION}`;
    this.nextStep = performance.now() + 600 + (index % 12) * 230;
    this.round = index;
  }

  async start(): Promise<void> {
    const query = new URLSearchParams({ name: this.name, group: this.persona.project, title: this.persona.app });
    const res = await fetch(api(`/room/create?${query}`), { method: 'POST', body: '{"useSecret":false,"secret":""}' });
    this.room = (await res.json()).data.address;
    if (!this.disposed) this.join();
  }

  dispose(): void {
    this.disposed = true;
    this.ws?.close();
  }

  private join(): void {
    const ws = new WebSocket(
      socketUrl({ address: this.room, name: `client:${shortId()}`, userId: 'Client', forceCreate: 'true', useSecret: 'false', secret: '' }),
    );
    this.ws = ws;
    ws.onmessage = (e) => this.receive(JSON.parse(String(e.data)));
    ws.onclose = () => {
      if (!this.disposed) setTimeout(() => this.join(), 2000);
    };
  }

  private frame(type: string, content: unknown): void {
    if (this.ws?.readyState === 1) this.ws.send(JSON.stringify({ type, content }));
  }

  private receive({ type, content }: { type: string; content: any }): void {
    if (type === 'connect') {
      this.self = content.selfConnection;
      this.publish();
      if (content.roomConnections.some((c: Connection) => c.userId === 'Debugger')) this.clientInfo();
    } else if (type === 'join') {
      if (content.connection.userId === 'Debugger') this.clientInfo();
    } else if (type === 'message' && content.to?.address === this.self?.address) {
      void this.request(content.data, content.from);
    }
  }

  private publish(): void {
    const p = this.persona;
    const tags: Record<string, string> = {
      title: p.app,
      name: this.name,
      group: p.project,
      tracking: this.tracking ? 'on' : 'off',
      user: p.userId,
      traits: JSON.stringify({ name: p.userName, plan: p.plan }),
      actions: JSON.stringify(p.actions),
    };
    if (this.recordingSince) tags.recording = String(this.recordingSince);
    this.frame('updateRoomInfo', { info: { name: this.name, group: p.project, tags } });
    this.onChange();
  }

  private message(type: string, data: Record<string, unknown>, withId = true): Message {
    return { role: 'client', type, data: withId ? { id: shortId(), ...data } : data };
  }

  private clientInfo(): void {
    this.frame('broadcast', {
      data: this.message('client-info', {
        sdk: 'logspy',
        isDevTools: false,
        ua: this.name,
        plugins: ['ConsolePlugin', 'NetworkPlugin', 'SystemPlugin', 'StoragePlugin'],
      }),
    });
  }

  private reply(message: Message, to: Connection): void {
    this.frame('message', { data: message, from: this.self, to });
  }

  private system(): Record<string, unknown> {
    const p = this.persona;
    return {
      system: {
        ua: this.name,
        platform: p.os,
        details: {
          Runtime: { LOGSPY: VERSION, Platform: p.os, 'Build mode': 'debug', Runtime: 'simulated in the browser' },
          Screen: { Size: /macos|windows|linux/.test(p.os) ? '1440 × 900 dp' : '390 × 844 dp', Locale: 'en-GB', Brightness: 'dark' },
          App: { Name: p.app, Version: '3.4.0', Build: '214' },
          Device: { Model: p.model, OS: p.osLabel },
        },
      },
      features: {},
    };
  }

  // Capture ---------------------------------------------------------------

  /** Keeps and sends one captured message. Nothing happens while tracking is off. */
  private emit(message: Message, record = true): void {
    if (!this.tracking) return;
    this.history.push(message);
    if (this.history.length > HISTORY) this.history.shift();
    if (record && this.recordingSince && this.recording.length < RECORDING) {
      this.recording.push({ type: message.type, timestamp: Date.now(), data: message.data });
    }
    this.frame('broadcast', { data: message });
    this.sent += 1;
    this.onChange();
  }

  private atom(value: unknown): Atom {
    const id = shortId();
    if (value === null || value === undefined) return { id, type: 'null', value: null };
    if (typeof value === 'object') {
      this.values.set(id, value);
      if (this.values.size > 300) this.values.delete(this.values.keys().next().value!);
      const short = (v: unknown) => (typeof v === 'string' ? `"${v}"` : typeof v === 'object' && v ? (Array.isArray(v) ? '[…]' : '{…}') : String(v));
      const preview = Array.isArray(value)
        ? `(${value.length}) [${value.slice(0, 8).map(short).join(', ')}]`
        : `{${Object.entries(value).slice(0, 5).map(([k, v]) => `${k}: ${short(v)}`).join(', ')}}`;
      return { id, type: 'atom', __atomId: id, value: preview.slice(0, 80) };
    }
    return { id, type: typeof value === 'string' ? 'string' : typeof value === 'number' ? 'number' : 'boolean', value };
  }

  private consoleData(logType: string, parts: unknown[]): Record<string, unknown> {
    return { logType, logs: parts.map((p) => this.atom(p)), time: Date.now(), url: this.screen };
  }

  log(level: string, text: string, data?: unknown): void {
    this.emit(this.message('console', this.consoleData(level, data === undefined ? [text] : [text, data])));
    if (this.tracking) this.note(text.split('\n')[0]);
  }

  private note(text: string): void {
    this.last = text;
    this.onChange();
  }

  private go(route: string, operation = 'push'): void {
    this.screen = route;
    const marker = ['[ROUTE]', operation, 'page', route, route, '', String(Date.now())].join('\x1f');
    this.emit(this.message('console', this.consoleData('debug', [marker])));
    this.onChange();
  }

  private network(call: Call): void {
    const id = shortId();
    const start = Date.now();
    const json = call.body === undefined ? null : JSON.stringify(call.body);
    const item = {
      id,
      method: call.method,
      url: `https://api.${this.persona.project}.example.com${call.path}`,
      requestType: 'fetch',
      requestHeader: [
        ['accept', 'application/json'],
        ['authorization', '<redacted>'],
        ['x-app-version', '3.4.0'],
        ...(json ? [['content-type', 'application/json']] : []),
      ],
      requestPayload: json,
      postData: json,
      withCredentials: false,
      status: 0,
      statusText: '',
      readyState: 1,
      response: '',
      responseReason: null,
      responseType: 'text',
      responseHeader: null as string[][] | null,
      startTime: start,
      endTime: 0,
      costTime: 0,
      lastEventId: '',
    };
    const open = this.tracking;
    this.emit({ role: 'client', type: 'network', data: { ...item } }, false);
    this.pending.push({
      at: performance.now() + 250 + Math.random() * 500,
      run: () => {
        if (!open || !this.tracking) return;
        const end = Date.now();
        const statusText: Record<number, string> = { 200: 'OK', 201: 'Created', 401: 'Unauthorized', 413: 'Content Too Large', 500: 'Internal Server Error' };
        this.emit({
          role: 'client',
          type: 'network',
          data: {
            ...item,
            status: call.status,
            statusText: statusText[call.status] ?? '',
            readyState: 4,
            response: JSON.stringify(call.response),
            responseHeader: [['content-type', 'application/json'], ['x-request-id', shortId()]],
            endTime: end,
            costTime: end - start,
          },
        });
        if (call.status >= 400) this.failed = true;
        this.note(`${call.method} ${call.path.split('?')[0]} ${call.status}`);
      },
    });
  }

  // The script ------------------------------------------------------------

  /** Driven by the page's one timer. */
  tick(now: number): void {
    if (now >= this.nextPing) {
      this.nextPing = now + 5000;
      this.frame('ping', null);
    }
    this.pending = this.pending.filter((job) => (job.at > now ? true : (job.run(), false)));
    if (now < this.nextStep) return;
    this.nextStep = now + 1400 + Math.random() * 1600;
    if (!this.steps.length) this.steps = script(this.persona, this.round++);
    const step = this.steps.shift()!;
    if ('go' in step) this.go(step.go);
    else if ('call' in step) this.network(step.call);
    else if ('error' in step) this.log('error', step.error);
    else this.log(step.level ?? 'info', step.log, step.data);
  }

  // Panel requests --------------------------------------------------------

  private async request({ type, data }: Message, from: Connection): Promise<void> {
    if (type === 'debugger-online') {
      const at = this.history.findIndex((m) => m.data.id === data?.latestId);
      for (const m of this.history.slice(at + 1)) this.reply(m, from);
    } else if (type === 'refresh' && data === 'system') {
      this.reply(this.message('system', this.system()), from);
    } else if (type === 'refresh' && /^(AppStorage|asyncStorage|mpStorage)$/.test(data) && this.tracking) {
      const p = this.persona;
      const values = { cart_items: this.cart, locale: 'en-GB', plan: p.plan, theme: 'dark', user_id: p.userId };
      this.reply(this.message('storage', { type: 'AppStorage', action: 'get', data: Object.entries(values).map(([name, value]) => ({ name, value: String(value) })) }), from);
    } else if (type === 'atom-detail') {
      const value = this.values.get(data);
      const children = value && typeof value === 'object' ? Object.fromEntries(Object.entries(value).map(([k, v]) => [k, this.atom(v)])) : {};
      this.reply(this.message(`atom-detail-${data}`, children, false), from);
    } else if (type === 'debug' && data !== 'console.clear()') {
      const [ok, text] = await this.command(String(data));
      const level = ok ? 'info' : String(data).startsWith('/') ? 'error' : 'warn';
      this.reply(this.message('console', this.consoleData(level, [text])), from);
    }
  }

  /** The user tries the broken thing again soon, so the tester does not wait a whole round. */
  private jumpToProblem(): void {
    const screen = { checkout: '/checkout', session: '/feed', upload: '/profile' }[this.persona.problem!];
    const steps = script(this.persona, this.round++);
    this.steps = steps.slice(steps.findIndex((s) => 'go' in s && s.go === screen));
    this.nextStep = performance.now() + 1500;
  }

  private setTracking(on: boolean): void {
    if (on && !this.tracking && this.persona.problem) this.jumpToProblem();
    this.tracking = on;
    if (on) this.note('Tracking turned on');
    this.publish();
  }

  private async command(input: string): Promise<[boolean, string]> {
    if (!input.startsWith('/')) return [false, NO_EVAL];
    const [, name = '', rest = ''] = /^\/(\S*)\s*([\s\S]*)$/.exec(input.trim())!;
    const arg = rest.trim();
    switch (name) {
      case 'help':
        return [true, `/status\n/tracking on | off\n/record start | save <note> | cancel\n/actions\n/run <action name>\n\nActions: ${this.persona.actions.join(', ')}`];
      case 'status':
        return [true, `Tracking: ${this.tracking ? 'on' : 'off'}\nRecording: ${this.recordingSince ? 'yes' : 'no'}\nUser: ${this.persona.userId}\nRoute: ${this.screen}`];
      case 'tracking':
        if (arg !== 'on' && arg !== 'off') break;
        this.setTracking(arg === 'on');
        return [true, `Tracking is ${arg}.`];
      case 'record':
        return this.record(arg);
      case 'actions':
        return [true, this.persona.actions.join('\n')];
      case 'run': {
        const action = this.persona.actions.find((a) => a.toLowerCase() === arg.toLowerCase());
        if (!action) return [false, `${arg} failed: no action with that name`];
        return this.run(action);
      }
    }
    return [false, 'Unknown command. Type /help.'];
  }

  private run(action: string): [boolean, string] {
    if (action === 'Retry checkout') {
      this.steps = script(this.persona, this.round).slice(4);
      this.nextStep = 0;
    } else if (action === 'Clear cart') {
      this.cart = 0;
      this.log('info', 'Cart cleared', { items: 0 });
    } else if (action === 'Open product') {
      this.go('/product/kt-01');
    } else if (action === 'Open profile') {
      this.go('/profile');
    } else {
      this.log('info', `${action}: started by the tester`);
    }
    return [true, `${action}: done.`];
  }

  private async record(arg: string): Promise<[boolean, string]> {
    if (arg === 'start') {
      if (!this.tracking) this.setTracking(true);
      this.recordingSince = Date.now();
      this.recording = [{ type: 'system', timestamp: this.recordingSince, data: this.system() }];
      this.publish();
      return [true, 'Recording started.'];
    }
    if (!this.recordingSince) return [false, 'Nothing is being recorded. Type /record start first.'];
    if (arg === 'cancel') {
      this.endRecording();
      return [true, 'Recording cancelled.'];
    }
    const note = /^save\s+([\s\S]+)$/.exec(arg)?.[1].trim();
    if (!note) return [false, 'Add a note: /record save <note>'];
    try {
      const count = await this.upload(note);
      this.endRecording();
      return [true, `Recording saved: ${count} items.`];
    } catch (e) {
      return [false, `Upload failed: ${String(e)}`];
    }
  }

  private endRecording(): void {
    this.recordingSince = 0;
    this.recording = [];
    this.publish();
  }

  private async upload(note: string): Promise<number> {
    const end = Date.now();
    const title = `Recording ${new Date().toTimeString().slice(0, 5)}`;
    const count = this.recording.length;
    const meta = { ua: this.name, title: this.persona.app, url: this.screen, startTime: this.recordingSince, endTime: end, logTitle: title, remark: note };
    const items = [...this.recording, { type: 'meta', timestamp: end, data: meta }];
    const form = new FormData();
    form.append('log', new File([JSON.stringify(items)], `${end}.json`));
    const query = new URLSearchParams({ project: this.persona.project, title: this.persona.app, deviceId: this.room, userAgent: this.name, logTitle: title, remark: note });
    const res = await fetch(api(`/log/upload?${query}`), { method: 'POST', body: form });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    return count;
  }
}
