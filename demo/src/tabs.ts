/** The two-tab switch between devices and panel on narrow screens. */
const buttons = () => Array.from(document.querySelectorAll<HTMLButtonElement>('[role="tab"][data-tab]'));

export function setTab(tab: 'device' | 'panel', focus = false): void {
  document.body.dataset.tab = tab;
  for (const b of buttons()) {
    const on = b.dataset.tab === tab;
    b.setAttribute('aria-selected', String(on));
    b.tabIndex = on ? 0 : -1;
    if (on && focus) b.focus();
  }
  window.dispatchEvent(new Event('resize'));
}

export function initTabs(): void {
  const all = buttons();
  all.forEach((b, i) => {
    b.addEventListener('click', () => setTab(b.dataset.tab as 'device' | 'panel'));
    b.addEventListener('keydown', (e) => {
      if (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight') return;
      e.preventDefault();
      const next = all[(i + (e.key === 'ArrowLeft' ? -1 : 1) + all.length) % all.length];
      setTab(next.dataset.tab as 'device' | 'panel', true);
    });
  });
}
