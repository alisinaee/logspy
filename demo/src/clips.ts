/** "Features at a glance": `media/<slug>.mp4` with poster `media/<slug>.webp`, when present. */
import files from 'virtual:logspy-media';

const CLIPS: [slug: string, title: string][] = [
  ['console', 'Console with data'],
  ['network', 'Network and cURL'],
  ['errors', 'Errors with stack traces'],
  ['routes', 'Screens timeline'],
  ['storage', 'Storage'],
  ['viewer', 'Viewer on the phone'],
  ['recording', 'Record and replay'],
  ['remote-control', 'Tracking on demand'],
  ['actions', 'Actions from the panel'],
  ['many-devices', 'Many devices'],
  ['cli', 'Command line'],
  ['ai-agents', 'AI agents'],
  ['customize', 'Customize'],
];

const root = document.getElementById('clips');
const still = window.matchMedia('(prefers-reduced-motion: reduce)');

/** Videos the visitor paused or started by hand keep that choice. */
const chosen = new WeakMap<HTMLVideoElement, boolean>();

const observer = new IntersectionObserver(
  (entries) => {
    for (const { target, isIntersecting } of entries) {
      const video = target as HTMLVideoElement;
      if (isIntersecting && !video.src) video.src = video.dataset.src!;
      const wanted = chosen.get(video) ?? !still.matches;
      if (isIntersecting && wanted) void video.play().catch(() => {});
      else video.pause();
    }
  },
  { threshold: 0.4 },
);

for (const [slug, title] of CLIPS) {
  const figure = document.createElement('figure');
  figure.className = 'card clip';
  const box = document.createElement('div');
  box.className = 'clip-media';
  const poster = files.includes(`${slug}.webp`) ? `media/${slug}.webp` : '';

  if (files.includes(`${slug}.mp4`)) {
    const video = document.createElement('video');
    Object.assign(video, { muted: true, loop: true, playsInline: true, preload: 'none' });
    video.dataset.src = `media/${slug}.mp4`;
    if (poster) video.poster = poster;
    video.setAttribute('aria-label', `${title}, demonstration without sound`);
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'clip-play';
    const label = () => {
      button.textContent = video.paused ? 'Play' : 'Pause';
      button.setAttribute('aria-label', `${button.textContent} ${title}`);
    };
    label();
    video.addEventListener('play', label);
    video.addEventListener('pause', label);
    button.addEventListener('click', () => {
      chosen.set(video, video.paused);
      if (!video.src) video.src = video.dataset.src!;
      if (video.paused) void video.play();
      else video.pause();
    });
    box.append(video, button);
    observer.observe(video);
  } else if (poster) {
    const image = Object.assign(document.createElement('img'), { src: poster, alt: title, loading: 'lazy' });
    box.append(image);
  } else {
    box.innerHTML = '<span class="clip-empty">Clip coming soon</span>';
  }

  const caption = document.createElement('figcaption');
  caption.className = 'px-4 py-3 text-sm font-semibold text-white';
  caption.textContent = title;
  figure.append(box, caption);
  root?.append(figure);
}
