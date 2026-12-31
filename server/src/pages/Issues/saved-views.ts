/** Saved issue filters, kept in this browser. Only filter text is stored. */
const KEY = 'logspy.savedIssueViews';

export interface SavedView {
  id: string;
  label: string;
  search: string;
}

/** The views kept earlier; entries that are not views are left out. */
export const loadSavedViews = (): SavedView[] => {
  try {
    const parsed: unknown = JSON.parse(window.localStorage.getItem(KEY) || '[]');
    if (!Array.isArray(parsed)) return [];
    return parsed
      .filter(
        (v) =>
          v &&
          typeof v.id === 'string' &&
          typeof v.label === 'string' &&
          typeof v.search === 'string',
      )
      .map((v) => ({ id: v.id, label: v.label, search: v.search }));
  } catch {
    return [];
  }
};

/** Keeps `views`; a full or blocked storage is ignored. */
export const storeSavedViews = (views: SavedView[]) => {
  try {
    const plain = views.map((v) => ({
      id: String(v.id),
      label: String(v.label),
      search: String(v.search),
    }));
    window.localStorage.setItem(KEY, JSON.stringify(plain));
  } catch {
    // Ignore storage errors.
  }
};
