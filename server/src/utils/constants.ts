export const isClient = import.meta.env.MODE === 'client';

/** The static live demo: the in-browser relay stands in for the server. */
export const isDemo = import.meta.env.MODE === 'demo';

export const deployPath = window.DEPLOY_BASE_PATH;
export const deployUrl = `${location.protocol}//${window.DEPLOY_BASE_PATH}`;

export const PLACEHOLDER_RESPONSE =
  '__LOGSPY_PLACEHOLDER_RESPONSE__';
