import ReactDOM from 'react-dom/client';
import { App } from './App';
import '@/styles/shadcn.css';
import '@/assets/locales/index';
import './init';

// After a server update the files of an open tab are gone. Load the new ones,
// at most once a minute, so that a real failure still shows its message.
window.addEventListener('vite:preloadError', (event) => {
  const key = 'logspy-reloaded-at';
  const last = Number(sessionStorage.getItem(key) || 0);
  if (Date.now() - last < 60_000) return;
  sessionStorage.setItem(key, String(Date.now()));
  event.preventDefault();
  window.location.reload();
});

const root = ReactDOM.createRoot(document.querySelector('#root')!);

root.render(<App />);
