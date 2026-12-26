import {
  LogSpyClient,
  randomId,
} from '../../core/src/index.ts';
import type {
  LogSpyConfig,
  LogSpyLevel,
  LogSpyOs,
} from '../../core/src/index.ts';

export interface LogSpyWebConfig extends Omit<LogSpyConfig, 'sdk'> {
  captureConsole?: boolean;
  captureErrors?: boolean;
  captureFetch?: boolean;
  captureXhr?: boolean;
  captureRoutes?: boolean;
  captureStorage?: boolean;
}

export interface LogSpyWebHandle {
  client: LogSpyClient;
  dispose: () => void;
}

function detectBrowserOs(): LogSpyOs {
  if (typeof navigator === 'undefined') return 'web';
  const ua = navigator.userAgent.toLowerCase();
  if (ua.includes('iphone') || ua.includes('ipad')) return 'ios';
  if (ua.includes('android')) return 'android';
  if (ua.includes('mac os')) return 'macos';
  if (ua.includes('windows')) return 'windows';
  if (ua.includes('linux')) return 'linux';
  return 'web';
}

export function initLogSpyWeb(config: LogSpyWebConfig): LogSpyWebHandle {
  const client = new LogSpyClient({
    ...config,
    os: config.os ?? detectBrowserOs(),
    sdk: 'logspy-js',
  });

  if (!client.isEnabled) {
    return {
      client,
      dispose: () => {},
    };
  }

  const cleanups: Array<() => void> = [];

  if (config.captureStorage !== false && typeof localStorage !== 'undefined') {
    client.setStorageProvider(() => {
      const items: Array<{ name: string; value: string }> = [];
      for (let i = 0; i < localStorage.length; i += 1) {
        const key = localStorage.key(i);
        if (key && !key.startsWith('logspy.')) {
          items.push({ name: key, value: localStorage.getItem(key) ?? '' });
        }
      }
      return items.sort((a, b) => a.name.localeCompare(b.name));
    });
  }

  if (config.captureConsole !== false && typeof console !== 'undefined') {
    const levels: LogSpyLevel[] = ['debug', 'log', 'info', 'warn', 'error'];
    for (const level of levels) {
      const original = console[level].bind(console);
      console[level] = (...args: unknown[]) => {
        try {
          client.log(level, args, typeof location !== 'undefined' ? location.pathname : '');
        } catch {
          // Never interfere with host console.
        }
        original(...args);
      };
      cleanups.push(() => {
        console[level] = original;
      });
    }
  }

  if (config.captureErrors !== false && typeof window !== 'undefined') {
    const onError = (event: ErrorEvent) => {
      client.log('error', [event.error ?? event.message], location.pathname);
    };
    const onRejection = (event: PromiseRejectionEvent) => {
      client.log('error', [event.reason], location.pathname);
    };
    window.addEventListener('error', onError);
    window.addEventListener('unhandledrejection', onRejection);
    cleanups.push(() => {
      window.removeEventListener('error', onError);
      window.removeEventListener('unhandledrejection', onRejection);
    });
  }

  if (config.captureFetch !== false && typeof window !== 'undefined' && typeof window.fetch === 'function') {
    const originalFetch = window.fetch.bind(window);
    window.fetch = async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = typeof input === 'string' ? input : input instanceof URL ? input.toString() : input.url;
      if (url.includes(config.server)) {
        return originalFetch(input, init);
      }
      const id = randomId();
      const method = (init?.method ?? (input instanceof Request ? input.method : 'GET')).toUpperCase();
      const startTime = Date.now();
      const reqHeaders: Array<[string, string]> = [];
      try {
        new Headers(init?.headers ?? (input instanceof Request ? input.headers : undefined)).forEach(
          (value, name) => reqHeaders.push([name, value]),
        );
      } catch {
        // Ignore header extraction errors.
      }
      try {
        const res = await originalFetch(input, init);
        const endTime = Date.now();
        const resHeaders: Array<[string, string]> = [];
        res.headers.forEach((value, name) => resHeaders.push([name, value]));
        client.network({
          id,
          method,
          url,
          requestType: 'fetch',
          requestHeader: reqHeaders,
          requestPayload: typeof init?.body === 'string' ? init.body : null,
          postData: null,
          withCredentials: init?.credentials === 'include',
          status: res.status,
          statusText: res.statusText,
          readyState: 4,
          response: null,
          responseReason: null,
          responseType: res.headers.get('content-type') ?? '',
          responseHeader: resHeaders,
          startTime,
          endTime,
          costTime: endTime - startTime,
        });
        return res;
      } catch (err) {
        const endTime = Date.now();
        client.network({
          id,
          method,
          url,
          requestType: 'fetch',
          requestHeader: reqHeaders,
          requestPayload: typeof init?.body === 'string' ? init.body : null,
          postData: null,
          withCredentials: init?.credentials === 'include',
          status: 0,
          statusText: '',
          readyState: 4,
          response: null,
          responseReason: err instanceof Error ? err.message : String(err),
          responseType: '',
          responseHeader: null,
          startTime,
          endTime,
          costTime: endTime - startTime,
        });
        throw err;
      }
    };
    cleanups.push(() => {
      window.fetch = originalFetch;
    });
  }

  if (config.captureRoutes !== false && typeof window !== 'undefined' && typeof history !== 'undefined') {
    const emitRoute = (op: 'push' | 'pop' | 'replace' | 'remove') => {
      try {
        client.route(op, 'page', location.pathname, location.pathname + location.search);
      } catch {
        // Never break host navigation.
      }
    };
    const origPush = history.pushState.bind(history);
    const origReplace = history.replaceState.bind(history);
    history.pushState = (...args: Parameters<History['pushState']>) => {
      origPush(...args);
      emitRoute('push');
    };
    history.replaceState = (...args: Parameters<History['replaceState']>) => {
      origReplace(...args);
      emitRoute('replace');
    };
    const onPop = () => emitRoute('pop');
    window.addEventListener('popstate', onPop);
    cleanups.push(() => {
      history.pushState = origPush;
      history.replaceState = origReplace;
      window.removeEventListener('popstate', onPop);
    });
  }

  if (config.captureXhr !== false && typeof XMLHttpRequest !== 'undefined') {
    const proto = XMLHttpRequest.prototype;
    const origOpen = proto.open;
    const origSend = proto.send;
    const meta = new WeakMap<XMLHttpRequest, { id: string; method: string; url: string; start: number }>();

    proto.open = function (method: string, url: string | URL, ...rest: unknown[]) {
      meta.set(this, {
        id: randomId(),
        method: method.toUpperCase(),
        url: String(url),
        start: Date.now(),
      });
      return (origOpen as (...a: unknown[]) => void).apply(this, [method, url, ...rest]);
    };
    proto.send = function (body?: Document | XMLHttpRequestBodyInit | null) {
      const info = meta.get(this);
      if (info && !info.url.includes(config.server)) {
        const done = () => {
          const endTime = Date.now();
          client.network({
            id: info.id,
            method: info.method,
            url: info.url,
            requestType: 'xhr',
            requestHeader: [],
            requestPayload: typeof body === 'string' ? body : null,
            postData: null,
            withCredentials: this.withCredentials,
            status: this.status,
            statusText: this.statusText,
            readyState: 4,
            response: null,
            responseReason: null,
            responseType: this.getResponseHeader?.('content-type') ?? '',
            responseHeader: null,
            startTime: info.start,
            endTime,
            costTime: endTime - info.start,
          });
        };
        this.addEventListener('loadend', done, { once: true });
      }
      return origSend.call(this, body);
    };
    cleanups.push(() => {
      proto.open = origOpen;
      proto.send = origSend;
    });
  }

  client.start();
  void client.refreshRemoteSettings();

  return {
    client,
    dispose: () => {
      for (const cleanup of cleanups) {
        cleanup();
      }
      client.stop();
    },
  };
}
