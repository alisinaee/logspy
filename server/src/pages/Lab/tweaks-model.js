/** The values the quick tweaks show (merged) and where a change is written. */
import { defaultColor, isHexColor } from '../Settings/colors-model.js';

/** The accent a device really draws: `theme.colors.accent` beats `theme.accent`. */
export const effectiveAccent = (theme) =>
  isHexColor(theme.colors?.accent)
    ? theme.colors.accent
    : defaultColor(theme, 'accent');

/**
 * `scope` (global or one project) with the accent set to `value`, in the field
 * that counts for `effective`, the merged settings. `null` clears both.
 */
export function withAccent(scope, effective, value) {
  const colors = { ...scope.theme.colors };
  let { accent } = scope.theme;
  if (value === null) {
    delete colors.accent;
    accent = null;
  } else if (isHexColor(effective.theme.colors?.accent)) {
    colors.accent = value;
  } else {
    accent = value;
  }
  return { ...scope, theme: { ...scope.theme, accent, colors } };
}

export const toListItem = (list, item, on) =>
  on
    ? Array.from(new Set([...list, item]))
    : list.filter((entry) => entry !== item);
