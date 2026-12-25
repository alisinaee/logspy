/** What "app limit wins" means for one setting of the schema. */
const NOTES = {
  'reports.errors': 'An app with allowReports: false never sends reports.',
  'reports.requests': 'An app with allowReports: false never sends reports.',
  'tracking.mode': 'An app set to on-demand stays on-demand.',
  'capture.ioHttpClient':
    'On means allowed if the app allows it. Turned back on, it reaches new connections only.',
  'capture.ignoreUrls': "The app's own ignored URLs stay ignored.",
};

const BY_GROUP = {
  privacy: "The app's own rules always apply too, and the stricter one wins.",
};

/** The explanation for a row where an app limit wins, or `''`. */
export function appLimitNote(field) {
  if (field?.security !== 'app_limit_wins') return '';
  return (
    NOTES[field.key] ||
    BY_GROUP[field.key.split('.')[0]] ||
    'On means allowed if the app allows it.'
  );
}
