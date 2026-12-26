import '../src/style.css';
import docs, { type DocPage } from 'virtual:logspy-docs';
import { enhanceFeatureSections, mountDocsDemo } from './docsDemo';

const navEl = document.getElementById('docs-nav') as HTMLElement;
const articleEl = document.getElementById('docs-article') as HTMLElement;
const tocEl = document.getElementById('docs-toc-list') as HTMLUListElement;
const pagerEl = document.getElementById('docs-pager') as HTMLElement;
const searchInput = document.getElementById('docs-search') as HTMLInputElement;
const resultsEl = document.getElementById('docs-search-results') as HTMLElement;
const sidebarEl = document.getElementById('docs-sidebar') as HTMLElement;
const menuBtn = document.getElementById('docs-menu-btn') as HTMLButtonElement;

const groups = Array.from(new Set(docs.map((d) => d.group)));

function pageBySlug(slug: string): DocPage {
  return docs.find((d) => d.slug === slug) ?? docs[0];
}

function currentSlug(): string {
  const [hash] = location.hash.replace(/^#/, '').trim().split('/');
  if (docs.some((d) => d.slug === hash)) return hash;
  // docs/<slug>/ is one guide with an address of its own.
  return document.body.dataset.page ?? docs[0].slug;
}

function renderSidebar(activeSlug: string): void {
  navEl.innerHTML = groups
    .map((group) => {
      const items = docs
        .filter((d) => d.group === group)
        .map((d) => {
          const active = d.slug === activeSlug;
          return `<a class="docs-nav-item${active ? ' is-active' : ''}" href="#${d.slug}">${d.title}</a>`;
        })
        .join('');
      return `<div class="docs-nav-group"><p class="docs-nav-title">${group}</p>${items}</div>`;
    })
    .join('');
}

function addCodeCopyButtons(): void {
  articleEl.querySelectorAll('pre').forEach((pre) => {
    if (pre.closest('.docs-demo-card')) return;
    if (pre.parentElement?.classList.contains('docs-code-wrap')) return;
    const wrap = document.createElement('div');
    wrap.className = 'docs-code-wrap';
    pre.parentNode?.insertBefore(wrap, pre);
    wrap.appendChild(pre);

    const btn = document.createElement('button');
    btn.type = 'button';
    btn.className = 'copy-btn docs-copy-btn';
    btn.textContent = 'Copy';
    btn.addEventListener('click', async () => {
      const code = pre.querySelector('code')?.textContent ?? pre.textContent ?? '';
      try {
        await navigator.clipboard.writeText(code);
        btn.textContent = 'Copied';
        btn.dataset.copied = 'true';
      } catch {
        btn.textContent = 'Copy';
      }
      window.setTimeout(() => {
        btn.textContent = 'Copy';
        delete btn.dataset.copied;
      }, 1600);
    });
    wrap.appendChild(btn);
  });
}

let clips: IntersectionObserver | undefined;
let cleanupDemo: (() => void) | null = null;

/** Clips play while they are on screen, unless the visitor asked for less motion. */
function playClips(): void {
  clips?.disconnect();
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  clips = new IntersectionObserver(
    (entries) => {
      for (const { target, isIntersecting } of entries) {
        const video = target as HTMLVideoElement;
        if (isIntersecting) void video.play().catch(() => {});
        else video.pause();
      }
    },
    { threshold: 0.5 },
  );
  for (const video of articleEl.querySelectorAll('video')) clips.observe(video);
}

function renderPage(slug: string): void {
  const page = pageBySlug(slug);
  document.title = `${page.title} — LOGSPY Docs`;
  renderSidebar(page.slug);

  articleEl.innerHTML = `
    <div class="docs-meta">
      <span class="eyebrow">${page.group}</span>
      <p class="docs-summary">${page.summary}</p>
    </div>
    <div id="docs-demo-host"></div>
    ${page.html}
  `;
  cleanupDemo?.();
  const demoHost = document.getElementById('docs-demo-host');
  cleanupDemo = demoHost ? mountDocsDemo(demoHost, page.slug) : null;
  enhanceFeatureSections(articleEl, page.slug);
  addCodeCopyButtons();
  playClips();

  const hasDemo = Boolean(demoHost && demoHost.querySelector('.docs-demo-card'));
  const demoTocItem = hasDemo
    ? '<li><button type="button" data-scroll-id="docs-demo-host">Interactive demo</button></li>'
    : '';

  tocEl.innerHTML =
    page.headings.length === 0 && !hasDemo
      ? '<li class="text-xs text-muted">Overview</li>'
      : demoTocItem +
        page.headings
          .map(
            (h) =>
              `<li class="${h.depth === 3 ? 'is-sub' : ''}"><button type="button" data-scroll-id="${h.id}">${h.text}</button></li>`,
          )
          .join('');

  tocEl.querySelectorAll<HTMLButtonElement>('[data-scroll-id]').forEach((btn) => {
    btn.addEventListener('click', () => {
      const target = document.getElementById(btn.dataset.scrollId ?? '');
      target?.scrollIntoView({ behavior: 'smooth', block: 'start' });
    });
  });

  const idx = docs.findIndex((d) => d.slug === page.slug);
  const prev = idx > 0 ? docs[idx - 1] : null;
  const next = idx < docs.length - 1 ? docs[idx + 1] : null;
  pagerEl.innerHTML = `
    ${
      prev
        ? `<a class="card docs-pager-card" href="#${prev.slug}"><span class="text-xs text-muted">Previous</span><strong>${prev.title}</strong></a>`
        : '<span></span>'
    }
    ${
      next
        ? `<a class="card docs-pager-card is-next" href="#${next.slug}"><span class="text-xs text-muted">Next</span><strong>${next.title}</strong></a>`
        : '<span></span>'
    }
  `;

  const heading = document.getElementById(location.hash.split('/')[1] ?? '');
  if (heading) heading.scrollIntoView({ block: 'start' });
  else window.scrollTo({ top: 0 });
  sidebarEl.classList.remove('is-open');
  menuBtn.setAttribute('aria-expanded', 'false');
}

function renderSearch(query: string): void {
  const q = query.trim().toLowerCase();
  if (!q) {
    resultsEl.hidden = true;
    resultsEl.innerHTML = '';
    return;
  }
  const matches = docs.filter(
    (d) =>
      d.title.toLowerCase().includes(q) ||
      d.summary.toLowerCase().includes(q) ||
      d.plainText.toLowerCase().includes(q),
  );
  resultsEl.hidden = false;
  if (matches.length === 0) {
    resultsEl.innerHTML = '<p class="text-sm text-muted">No documentation pages match that query.</p>';
    return;
  }
  resultsEl.innerHTML = `
    <p class="eyebrow mb-2">${matches.length} result${matches.length === 1 ? '' : 's'}</p>
    <div class="grid gap-2">
      ${matches
        .map(
          (m) => `<a class="docs-search-hit" href="#${m.slug}">
            <strong>${m.title}</strong>
            <span>${m.summary}</span>
          </a>`,
        )
        .join('')}
    </div>
  `;
  resultsEl.querySelectorAll('a').forEach((link) => {
    link.addEventListener('click', () => {
      searchInput.value = '';
      resultsEl.hidden = true;
    });
  });
}

searchInput.addEventListener('input', () => renderSearch(searchInput.value));
window.addEventListener('keydown', (e) => {
  if (e.key === '/' && document.activeElement !== searchInput) {
    e.preventDefault();
    searchInput.focus();
  }
});

menuBtn.addEventListener('click', () => {
  const open = sidebarEl.classList.toggle('is-open');
  menuBtn.setAttribute('aria-expanded', String(open));
});

window.addEventListener('hashchange', () => renderPage(currentSlug()));
renderPage(currentSlug());
