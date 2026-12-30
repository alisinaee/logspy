import { existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { extname, resolve, sep } from 'node:path';
import type { IncomingMessage, ServerResponse } from 'node:http';
import tailwindcss from '@tailwindcss/vite';
import { Marked } from 'marked';
import { defineConfig, type Plugin } from 'vite';

interface DocSpec {
  slug: string;
  group: string;
  file: string;
  summary: string;
}

const DOC_SPECS: DocSpec[] = [
  {
    slug: 'features',
    group: 'Start',
    file: '../docs/features.md',
    summary: 'Every main feature, each with a short clip.',
  },
  {
    slug: 'getting-started',
    group: 'Start',
    file: '../docs/getting-started.md',
    summary: 'Run the server, add the SDK, wire three lines, and open the panel.',
  },
  {
    slug: 'platforms',
    group: 'Start',
    file: '../docs/platforms.md',
    summary: 'What logspy:setup changes on Android, iOS, web, macOS, Windows and Linux.',
  },
  {
    slug: 'configuration',
    group: 'Start',
    file: '../docs/configuration.md',
    summary: 'Build flags, LogSpyConfig, LogSpyCapture, time zones, theme and runtime API.',
  },
  {
    slug: 'integrations',
    group: 'Features',
    file: '../docs/integrations.md',
    summary: 'Dio, http, Talker, Sentry, Crashlytics, routers and coexistence rules.',
  },
  {
    slug: 'viewer',
    group: 'Features',
    file: '../docs/viewer.md',
    summary: 'The floating button, sheets and the six on-device viewer tabs.',
  },
  {
    slug: 'remote-control',
    group: 'Features',
    file: '../docs/remote-control.md',
    summary: 'Switch tracking on per device, record a bug and run app actions from the panel.',
  },
  {
    slug: 'recordings',
    group: 'Features',
    file: '../docs/recordings.md',
    summary: 'Upload the logs from the phone or record a bug, then replay it later in the panel.',
  },
  {
    slug: 'customization',
    group: 'Features',
    file: '../docs/customization.md',
    summary: 'Colours, texts and languages, the button, extra tabs and menu items.',
  },
  {
    slug: 'admin-panel',
    group: 'Features',
    file: '../docs/admin-panel.md',
    summary: 'The pages of the web panel, and settings that change what apps do without a new build.',
  },
  {
    slug: 'reports',
    group: 'Features',
    file: '../docs/reports.md',
    summary: 'Errors and failed requests kept on your server and grouped into issues.',
  },
  {
    slug: 'lab',
    group: 'Features',
    file: '../docs/lab.md',
    summary: 'See what a device would send under draft settings, without a phone, also in CI.',
  },
  {
    slug: 'cli',
    group: 'Features',
    file: '../docs/cli.md',
    summary: 'Read, control and wait for devices from a terminal or a script.',
  },
  {
    slug: 'agents',
    group: 'Features',
    file: '../docs/agents.md',
    summary: 'Set up Claude Code, Codex or Cursor to find bugs on real devices.',
  },
  {
    slug: 'mcp',
    group: 'Packages & Server',
    file: '../packages/logspy_mcp/README.md',
    summary: 'The tools AI agents use to read devices, and control them if you allow it.',
  },
  {
    slug: 'server',
    group: 'Packages & Server',
    file: '../server/README.md',
    summary: 'Self-hosted LOGSPY Go backend and React web panel.',
  },
  {
    slug: 'settings-reference',
    group: 'Reference',
    file: '../docs/settings-reference.md',
    summary: 'Every server setting with its limits and merge rule.',
  },
  {
    slug: 'security',
    group: 'Reference',
    file: '../docs/security.md',
    summary: 'What leaves the device, redaction, secrets and release builds.',
  },
  {
    slug: 'troubleshooting',
    group: 'Reference',
    file: '../docs/troubleshooting.md',
    summary: 'Diagnose connection, capture and build issues with logspy:doctor.',
  },
  {
    slug: 'protocol',
    group: 'Reference',
    file: '../docs/protocol.md',
    summary: 'WebSocket room protocol and wire message shapes.',
  },
  {
    slug: 'versioning',
    group: 'Reference',
    file: '../docs/versioning.md',
    summary: 'Beta, RC, stable releases and the shared monorepo version.',
  },
  {
    slug: 'migration',
    group: 'Reference',
    file: '../MIGRATION.md',
    summary: 'Breaking changes and upgrade notes between versions.',
  },
];

const FILE_TO_SLUG: Record<string, string> = {
  'features.md': 'features',
  'reports.md': 'reports',
  'getting-started.md': 'getting-started',
  'remote-control.md': 'remote-control',
  'customization.md': 'customization',
  'admin-panel.md': 'admin-panel',
  'lab.md': 'lab',
  'settings-reference.md': 'settings-reference',
  'cli.md': 'cli',
  'platforms.md': 'platforms',
  'configuration.md': 'configuration',
  'integrations.md': 'integrations',
  'viewer.md': 'viewer',
  'recordings.md': 'recordings',
  'agents.md': 'agents',
  'security.md': 'security',
  'troubleshooting.md': 'troubleshooting',
  'protocol.md': 'protocol',
  'versioning.md': 'versioning',
  'migration.md': 'migration',
};

function stripHtmlTags(text: string): string {
  let out = text;
  let prev: string;
  do {
    prev = out;
    out = out.replace(/<[^>]+>/g, '');
  } while (out !== prev);
  return out.replace(/[<>]/g, '');
}

function slugifyHeading(text: string): string {
  return stripHtmlTags(text.toLowerCase())
    .replace(/[^a-z0-9\s-]/g, '')
    .trim()
    .replace(/\s+/g, '-');
}

/** Pages are `#slug`, their headings `#slug/heading`. */
function rewriteHref(href: string, slug: string): string {
  if (/^https?:\/\//i.test(href)) return href;
  if (href.startsWith('#')) return `#${slug}/${href.slice(1)}`;
  const [rawPath, heading] = href.split('#');
  const at = heading ? `/${heading}` : '';
  const clean = rawPath.replace(/^\.\//, '').replace(/^(\.\.\/)+/, '');
  if (clean === 'README.md') return '../';
  if (clean.endsWith('logspy_mcp/README.md')) return `#mcp${at}`;
  if (clean.endsWith('server/README.md')) return `#server${at}`;
  const file = clean.split('/').pop()?.toLowerCase() ?? '';
  if (FILE_TO_SLUG[file]) return `#${FILE_TO_SLUG[file]}${at}`;
  if (clean.startsWith('docs/') || clean.startsWith('packages/')) {
    return `https://github.com/alisinaee/logspy/blob/main/${clean}`;
  }
  return href;
}

function stripMarkdown(md: string): string {
  return md
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/`([^`]+)`/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]+\)/g, '$1')
    .replace(/[#>*_|-]+/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

const usedDocAssets = new Set<string>();

function compileDocs() {
  usedDocAssets.clear();
  return DOC_SPECS.map((spec) => {
    const abs = resolve(__dirname, spec.file);
    const md = readFileSync(abs, 'utf8');
    const titleMatch = md.match(/^#\s+(.+)$/m);
    const title = titleMatch ? titleMatch[1].trim() : spec.slug;
    const headings: Array<{ id: string; text: string; depth: number }> = [];
    const seen = new Map<string, number>();

    const renderer = new Marked({ gfm: true, breaks: false });
    renderer.use({
      renderer: {
        heading(token) {
          const text = this.parser.parseInline(token.tokens);
          const plain = stripHtmlTags(text).trim();
          // Marked writes ' as &#39;, which would leave "39" in the id.
          let id = slugifyHeading(plain.replace(/&(amp;)?#39;/g, '')) || 'section';
          const count = seen.get(id) ?? 0;
          seen.set(id, count + 1);
          if (count > 0) id = `${id}-${count + 1}`;
          if (token.depth === 2 || token.depth === 3) {
            headings.push({ id, text: plain, depth: token.depth });
          }
          return `<h${token.depth} id="${id}">${text}</h${token.depth}>\n`;
        },
        image(token) {
          const alt = token.text.replace(/"/g, '&quot;');
          // The repo shows a GIF; the site has the same clip as a small video.
          const clip = token.href.match(/^assets\/features\/([\w-]+)\.gif$/)?.[1];
          if (clip && existsSync(resolve(__dirname, `public/media/${clip}.mp4`))) {
            return `<video class="docs-clip" src="../media/${clip}.mp4" poster="../media/${clip}.webp" aria-label="${alt}" controls muted loop playsinline preload="none"></video>`;
          }
          const docAsset =
            token.href.match(/^assets\/([\w.-]+\.(?:svg|png))$/)?.[1] ??
            token.href.match(/^https:\/\/raw\.githubusercontent\.com\/alisinaee\/logspy\/main\/docs\/assets\/([\w.-]+\.(?:svg|png))$/)?.[1];
          if (docAsset && existsSync(resolve(__dirname, '../docs/assets', docAsset))) {
            usedDocAssets.add(docAsset);
            return `<img src="../docs-assets/${docAsset}" alt="${alt}" loading="lazy">`;
          }
          return `<img src="${token.href}" alt="${alt}" loading="lazy">`;
        },
        link(token) {
          const inner = this.parser.parseInline(token.tokens);
          const nextHref = rewriteHref(token.href, spec.slug);
          const external = /^https?:\/\//i.test(nextHref);
          const attrs = external ? ' target="_blank" rel="noopener"' : '';
          const titleAttr = token.title ? ` title="${token.title.replace(/"/g, '&quot;')}"` : '';
          return `<a href="${nextHref}"${titleAttr}${attrs}>${inner}</a>`;
        },
      },
    });

    const html = renderer.parse(md) as string;
    return {
      slug: spec.slug,
      group: spec.group,
      title,
      summary: spec.summary,
      html,
      headings,
      plainText: stripMarkdown(md),
    };
  });
}

const SITE = 'https://alisinaee.github.io/logspy/';

const escapeAttr = (text: string) =>
  text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;');

/**
 * Search engines take `docs/#viewer` and `docs/#cli` for the same page. So each
 * guide is also written as `docs/<slug>/`, with its text already in the page.
 */
function writeDocPages(outDir: string): void {
  const template = readFileSync(resolve(outDir, 'docs/index.html'), 'utf8');
  const docs = compileDocs();
  const slugs = new Set(docs.map((d) => d.slug));
  const swap = (html: string, from: RegExp, to: string) => {
    if (!from.test(html)) throw new Error(`docs/index.html has no ${from}`);
    return html.replace(from, () => to);
  };
  for (const page of docs) {
    const title = escapeAttr(`${page.title} | LOGSPY docs`);
    const summary = escapeAttr(page.summary);
    const url = `${SITE}docs/${page.slug}/`;
    const article = page.html.replace(/href="#([\w-]+)[^"]*"/g, (all, slug: string) =>
      slugs.has(slug) ? `href="${slug}/"` : all,
    );
    const nav = docs.map((d) => `<a class="docs-nav-item" href="${d.slug}/">${escapeAttr(d.title)}</a>`).join('');
    let html = template;
    // Everything in the page is addressed from docs/, one folder up.
    html = swap(html, /<head>/, '<head>\n    <base href="../" />');
    html = swap(html, /<title>[^<]*<\/title>/, `<title>${title}</title>`);
    html = swap(html, /<meta name="description"[^>]*>/, `<meta name="description" content="${summary}" />`);
    html = swap(html, /<link rel="canonical"[^>]*>/, `<link rel="canonical" href="${url}" />`);
    html = swap(html, /<meta property="og:title"[^>]*>/, `<meta property="og:title" content="${title}" />`);
    html = swap(html, /<meta property="og:description"[^>]*>/, `<meta property="og:description" content="${summary}" />`);
    html = swap(html, /<meta property="og:url"[^>]*>/, `<meta property="og:url" content="${url}" />`);
    html = swap(html, /<body class="docs-body">/, `<body class="docs-body" data-page="${page.slug}">`);
    html = swap(html, /<nav id="docs-nav"><\/nav>/, `<nav id="docs-nav">${nav}</nav>`);
    html = swap(html, /(?<=id="docs-article">)(?=<\/article>)/, article);
    mkdirSync(resolve(outDir, 'docs', page.slug), { recursive: true });
    writeFileSync(resolve(outDir, 'docs', page.slug, 'index.html'), html);
  }
  const pages = ['', 'play.html', 'fleet.html', 'docs/', ...docs.map((d) => `docs/${d.slug}/`)];
  writeFileSync(
    resolve(outDir, 'sitemap.xml'),
    `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${pages
      .map((p) => `  <url><loc>${SITE}${p}</loc></url>`)
      .join('\n')}\n</urlset>\n`,
  );
}

const VIRTUAL_ID = 'virtual:logspy-docs';
const RESOLVED_VIRTUAL_ID = '\0' + VIRTUAL_ID;

function logspyDocsPlugin(): Plugin {
  return {
    name: 'logspy-docs',
    resolveId(id) {
      if (id === VIRTUAL_ID) return RESOLVED_VIRTUAL_ID;
      return null;
    },
    load(id) {
      if (id !== RESOLVED_VIRTUAL_ID) return null;
      return `export default ${JSON.stringify(compileDocs())};`;
    },
    configureServer(server) {
      server.middlewares.use('/docs-assets/', (req, res, next) => {
        const file = (req.url ?? '').replace(/^\//, '').split('?')[0];
        if (!/^[\w.-]+\.(svg|png)$/.test(file)) return next();
        const abs = resolve(__dirname, '../docs/assets', file);
        if (!existsSync(abs)) return next();
        res.setHeader('Content-Type', file.endsWith('.svg') ? 'image/svg+xml' : 'image/png');
        res.end(readFileSync(abs));
      });
    },
    generateBundle() {
      if (usedDocAssets.size === 0) compileDocs();
      for (const file of usedDocAssets) {
        const abs = resolve(__dirname, '../docs/assets', file);
        if (existsSync(abs)) {
          this.emitFile({
            type: 'asset',
            fileName: `docs-assets/${file}`,
            source: readFileSync(abs),
          });
        }
      }
    },
    writeBundle(options) {
      writeDocPages(options.dir ?? resolve(__dirname, 'dist'));
    },
  };
}

/** The clips present in public/media at build time, so missing ones are never requested. */
function logspyMediaPlugin(): Plugin {
  return {
    name: 'logspy-media',
    resolveId: (id) => (id === 'virtual:logspy-media' ? '\0virtual:logspy-media' : null),
    load(id) {
      if (id !== '\0virtual:logspy-media') return null;
      const dir = resolve(__dirname, 'public/media');
      return `export default ${JSON.stringify(existsSync(dir) ? readdirSync(dir) : [])};`;
    },
  };
}

interface AppFile {
  url: string;
  /** Size on disk, which is what the page counts while it reads. */
  size: number;
  variant?: 'chromium' | 'full';
}

/**
 * The large files of the built example app, read from `../example/build/web`,
 * so the phone page can preload them and show real progress. The CanvasKit
 * address comes from the engine revision in the app's own bootstrap script.
 */
function logspyApp(): { files: AppFile[] } {
  const dir = resolve(__dirname, '../example/build/web');
  if (!existsSync(resolve(dir, 'main.dart.js'))) return { files: [] };
  const bootstrap = readFileSync(resolve(dir, 'flutter_bootstrap.js'), 'utf8');
  const revision = bootstrap.match(/"engineRevision":"([0-9a-f]+)"/)?.[1];
  const local = bootstrap.includes('"useLocalCanvasKit":true');
  const size = (file: string) => statSync(resolve(dir, file)).size;
  const files: AppFile[] = [{ url: 'app/main.dart.js', size: size('main.dart.js') }];
  if (revision) {
    const base = local ? 'app/canvaskit/' : `https://www.gstatic.com/flutter-canvaskit/${revision}/`;
    for (const variant of ['chromium', 'full'] as const) {
      const path = variant === 'chromium' ? 'chromium/canvaskit' : 'canvaskit';
      for (const ext of ['js', 'wasm']) {
        files.push({ url: `${base}${path}.${ext}`, size: size(`canvaskit/${path}.${ext}`), variant });
      }
    }
  }
  return { files };
}

function logspyAppPlugin(): Plugin {
  return {
    name: 'logspy-app',
    resolveId: (id) => (id === 'virtual:logspy-app' ? '\0virtual:logspy-app' : null),
    load: (id) => (id === '\0virtual:logspy-app' ? `export default ${JSON.stringify(logspyApp())};` : null),
    // Start the phone's downloads before any script or style of the page.
    transformIndexHtml: {
      order: 'post',
      handler(_html, ctx) {
        if (!ctx.filename.endsWith('play.html')) return;
        const list = logspyApp().files.map(({ url, variant }) => [url, variant ?? '']);
        const safeList = JSON.stringify(list).replace(/</g, '\\u003c').replace(/>/g, '\\u003e');
        const code = `(()=>{const c=(navigator.vendor==='Google Inc.'||navigator.userAgent.includes('Edg/'))&&'ImageDecoder' in window&&'v8BreakIterator' in Intl?'chromium':'full';for(const [u,v] of ${safeList}){if(v&&v!==c)continue;const l=document.createElement('link');l.rel='preload';l.as='fetch';l.crossOrigin='anonymous';l.href=u;document.head.append(l)}})()`;
        return [{ tag: 'script', children: code, injectTo: 'head-prepend' as const }];
      },
    },
  };
}

const LOCAL_MIME_TYPES: Record<string, string> = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'application/javascript; charset=utf-8',
  '.mjs': 'application/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.wasm': 'application/wasm',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.webp': 'image/webp',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.json': 'application/json; charset=utf-8',
  '.ico': 'image/x-icon',
  '.mp4': 'video/mp4',
  '.ttf': 'font/ttf',
  '.otf': 'font/otf',
  '.woff': 'font/woff',
  '.woff2': 'font/woff2',
  '.map': 'application/json; charset=utf-8',
};

function serveStaticFile(res: ServerResponse, rootDir: string, relPath: string): boolean {
  const safeRel = decodeURIComponent(relPath).replace(/^\/+/, '');
  const resolvedRoot = resolve(rootDir);
  const candidate = resolve(resolvedRoot, safeRel);
  if (candidate !== resolvedRoot && !candidate.startsWith(resolvedRoot + sep)) {
    res.statusCode = 403;
    res.end('Forbidden');
    return true;
  }
  if (!existsSync(candidate) || statSync(candidate).isDirectory()) return false;
  const ext = extname(candidate).toLowerCase();
  res.setHeader('Content-Type', LOCAL_MIME_TYPES[ext] ?? 'application/octet-stream');
  res.end(readFileSync(candidate));
  return true;
}

function installLocalPreviewMiddleware(middlewares: {
  use: (fn: (req: IncomingMessage, res: ServerResponse, next: () => void) => void) => void;
}): void {
  const relayFile = resolve(__dirname, 'dist/relay.js');
  const appDir = resolve(__dirname, '../example/build/web');
  const panelDir = resolve(__dirname, '../server/dist-demo');

  middlewares.use((req, res, next) => {
    const rawUrl = req.url ?? '/';
    const pathname = rawUrl.split('?')[0];
    const query = rawUrl.includes('?') ? rawUrl.slice(rawUrl.indexOf('?')) : '';

    if (pathname === '/relay.js') {
      if (!existsSync(relayFile)) {
        res.statusCode = 404;
        res.setHeader('Content-Type', 'text/plain; charset=utf-8');
        res.end('dist/relay.js not found. Run `yarn build:relay` first.');
        return;
      }
      res.setHeader('Content-Type', 'application/javascript; charset=utf-8');
      res.end(readFileSync(relayFile));
      return;
    }

    if (pathname === '/app') {
      res.statusCode = 302;
      res.setHeader('Location', `/app/${query}`);
      res.end();
      return;
    }
    if (pathname.startsWith('/app/')) {
      const sub = pathname.slice('/app/'.length);
      if (sub === '' || sub === 'index.html') {
        const indexPath = resolve(appDir, 'index.html');
        if (!existsSync(indexPath)) {
          res.statusCode = 404;
          res.end('example/build/web/index.html not found');
          return;
        }
        let html = readFileSync(indexPath, 'utf8');
        html = html.replace(/<base href="[^"]*">/, '<base href="/app/">');
        if (!html.includes('../relay.js')) {
          html = html.replace(
            /(<script src="flutter_bootstrap\.js")/,
            '<script src="../relay.js"></script>\n  $1',
          );
        }
        res.setHeader('Content-Type', 'text/html; charset=utf-8');
        res.end(html);
        return;
      }
      if (serveStaticFile(res, appDir, sub)) return;
      res.statusCode = 404;
      res.end('Not found');
      return;
    }

    if (pathname === '/panel') {
      res.statusCode = 302;
      res.setHeader('Location', `/panel/${query}`);
      res.end();
      return;
    }
    if (pathname.startsWith('/panel/')) {
      const sub = pathname.slice('/panel/'.length);
      if (sub === '' || sub === 'index.html') {
        if (serveStaticFile(res, panelDir, 'index.html')) return;
        res.statusCode = 404;
        res.end('server/dist-demo/index.html not found');
        return;
      }
      if (serveStaticFile(res, panelDir, sub)) return;
      res.statusCode = 404;
      res.end('Not found');
      return;
    }

    next();
  });
}

function logspyLocalPreviewPlugin(): Plugin {
  return {
    name: 'logspy-local-preview',
    configureServer(server) {
      installLocalPreviewMiddleware(server.middlewares);
    },
    configurePreviewServer(server) {
      installLocalPreviewMiddleware(server.middlewares);
    },
  };
}

export default defineConfig({
  base: './',
  plugins: [
    tailwindcss(),
    logspyDocsPlugin(),
    logspyMediaPlugin(),
    logspyAppPlugin(),
    logspyLocalPreviewPlugin(),
  ],
  build: {
    rollupOptions: {
      input: {
        main: resolve(__dirname, 'index.html'),
        play: resolve(__dirname, 'play.html'),
        fleet: resolve(__dirname, 'fleet.html'),
        docs: resolve(__dirname, 'docs/index.html'),
      },
    },
  },
});
