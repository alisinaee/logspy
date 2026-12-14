import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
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
    slug: 'recordings',
    group: 'Features',
    file: '../docs/recordings.md',
    summary: 'Upload sessions with a note and replay them later in the panel.',
  },
  {
    slug: 'agents',
    group: 'Features',
    file: '../docs/agents.md',
    summary: 'Agent Skills, logspy_mcp and llms.txt for AI coding assistants.',
  },
  {
    slug: 'mcp',
    group: 'Packages & Server',
    file: '../packages/logspy_mcp/README.md',
    summary: 'MCP server over stdio so AI agents can inspect live devices and recordings.',
  },
  {
    slug: 'server',
    group: 'Packages & Server',
    file: '../server/README.md',
    summary: 'Self-hosted LOGSPY Go backend and React web panel.',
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
  'getting-started.md': 'getting-started',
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

function slugifyHeading(text: string): string {
  return text
    .toLowerCase()
    .replace(/<[^>]+>/g, '')
    .replace(/[^a-z0-9\s-]/g, '')
    .trim()
    .replace(/\s+/g, '-');
}

function rewriteHref(href: string): string {
  if (/^https?:\/\//i.test(href)) return href;
  if (href.startsWith('#')) return href;
  const [rawPath] = href.split('#');
  const clean = rawPath.replace(/^\.\//, '').replace(/^(\.\.\/)+/, '');
  if (clean === 'README.md') return '../';
  if (clean.endsWith('logspy_mcp/README.md')) return '#mcp';
  if (clean.endsWith('server/README.md')) return '#server';
  const file = clean.split('/').pop()?.toLowerCase() ?? '';
  if (FILE_TO_SLUG[file]) return `#${FILE_TO_SLUG[file]}`;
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

function compileDocs() {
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
          const plain = text.replace(/<[^>]+>/g, '').trim();
          let id = slugifyHeading(plain) || 'section';
          const count = seen.get(id) ?? 0;
          seen.set(id, count + 1);
          if (count > 0) id = `${id}-${count + 1}`;
          if (token.depth === 2 || token.depth === 3) {
            headings.push({ id, text: plain, depth: token.depth });
          }
          return `<h${token.depth} id="${id}">${text}</h${token.depth}>\n`;
        },
        link(token) {
          const inner = this.parser.parseInline(token.tokens);
          const nextHref = rewriteHref(token.href);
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
  };
}

export default defineConfig({
  base: './',
  plugins: [tailwindcss(), logspyDocsPlugin()],
  build: {
    rollupOptions: {
      input: {
        main: resolve(__dirname, 'index.html'),
        play: resolve(__dirname, 'play.html'),
        docs: resolve(__dirname, 'docs/index.html'),
      },
    },
  },
});
