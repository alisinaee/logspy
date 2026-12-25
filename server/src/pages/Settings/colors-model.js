/**
 * Contrast checks for `theme.colors`. The defaults mirror the device's
 * `LogSpyTheme.dark` and `LogSpyTheme.light`.
 */
export const MIN_CONTRAST = 4.5;

const DARK = {
  background: '#0B0D12',
  card: '#12151C',
  popover: '#181C25',
  muted: '#1F2430',
  foreground: '#E7E9EE',
  mutedForeground: '#9AA3B2',
  border: '#5C6B86',
  accent: '#8B5CF6',
  accentForeground: '#FFFFFF',
  accentText: '#A78BFA',
  success: '#22C55E',
  warning: '#F59E0B',
  destructive: '#F87171',
  info: '#38BDF8',
};

const LIGHT = {
  background: '#F7F8FA',
  card: '#FFFFFF',
  popover: '#FFFFFF',
  muted: '#EEF0F4',
  foreground: '#151821',
  mutedForeground: '#4A5366',
  border: '#8A93A6',
  accent: '#7C3AED',
  accentForeground: '#FFFFFF',
  accentText: '#7C3AED',
  success: '#15803D',
  warning: '#A15C00',
  destructive: '#C0261C',
  info: '#0369A1',
};

const SURFACES = ['background', 'card'];

/** [text colour, surface it is drawn on] */
const PAIRS = [
  ...['background', 'card', 'popover', 'muted'].map((on) => ['foreground', on]),
  ...['background', 'card', 'muted'].map((on) => ['mutedForeground', on]),
  ['accentForeground', 'accent'],
  ...['accentText', 'success', 'warning', 'destructive', 'info'].flatMap(
    (text) => SURFACES.map((on) => [text, on]),
  ),
];

export const isHexColor = (value) => /^#[0-9A-Fa-f]{6}$/.test(value || '');

const channel = (hex, at) => {
  const c = parseInt(hex.slice(at, at + 2), 16) / 255;
  return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
};

const luminance = (hex) =>
  0.2126 * channel(hex, 1) +
  0.7152 * channel(hex, 3) +
  0.0722 * channel(hex, 5);

export function contrastRatio(a, b) {
  const [low, high] = [luminance(a), luminance(b)].sort((x, y) => x - y);
  return (high + 0.05) / (low + 0.05);
}

/** The colour a device shows for `name` when `theme.colors` leaves it alone. */
export function defaultColor(theme, name) {
  const base = theme.preset === 'light' ? LIGHT : DARK;
  if (name === 'accent' && isHexColor(theme.accent)) return theme.accent;
  if (name === 'accentText' && isHexColor(theme.accent)) return theme.accent;
  return base[name];
}

const effective = (theme, name) =>
  isHexColor(theme.colors[name])
    ? theme.colors[name]
    : defaultColor(theme, name);

/**
 * Pairs below 4.5:1 that the panel's colours take part in.
 * Returns `Array<{ text: string, on: string, ratio: number }>`.
 */
export function contrastProblems(theme) {
  const set = (name) =>
    isHexColor(theme.colors[name]) ||
    (name === 'accent' && isHexColor(theme.accent));
  return PAIRS.filter(([text, on]) => set(text) || set(on))
    .map(([text, on]) => ({
      text,
      on,
      ratio: contrastRatio(effective(theme, text), effective(theme, on)),
    }))
    .filter((pair) => pair.ratio < MIN_CONTRAST);
}
