import './style.css';
import './clips';

const status = document.getElementById('copy-status');

async function copyText(text: string): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    const area = document.createElement('textarea');
    area.value = text;
    area.setAttribute('readonly', '');
    area.style.position = 'fixed';
    area.style.opacity = '0';
    document.body.appendChild(area);
    area.select();
    let ok = false;
    try {
      ok = document.execCommand('copy');
    } catch {
      ok = false;
    }
    area.remove();
    return ok;
  }
}

document.querySelectorAll<HTMLButtonElement>('[data-copy-target]').forEach((btn) => {
  const label = btn.querySelector<HTMLElement>('[data-label]');
  btn.addEventListener('click', async () => {
    const target = document.getElementById(btn.dataset.copyTarget ?? '');
    if (!target) return;
    const ok = await copyText(target.textContent ?? '');
    if (label) label.textContent = ok ? 'Copied' : 'Press Ctrl+C';
    btn.dataset.copied = String(ok);
    if (status) status.textContent = ok ? 'Copied to clipboard' : 'Copy failed';
    window.setTimeout(() => {
      if (label) label.textContent = 'Copy';
      delete btn.dataset.copied;
    }, 1800);
  });
});
