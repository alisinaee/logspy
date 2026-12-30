/**
 * Pure JavaScript model for LOGSPY remote admin settings.
 * Zero React or Vite-alias imports so Node selftests can import it directly.
 */

import { isClient, readSettingsTag } from './devices-model.js';

export const SCHEMA_VERSION = 1;
export const MAX_NAMES = 100;
export const MAX_NAME_LENGTH = 64;
export const MAX_BODY_BYTES = 2 * 1024 * 1024;
export const MAX_URL_LIMITS = 50;
export const MAX_IGNORE_URLS = 100;
export const MAX_IGNORE_URL_LENGTH = 200;
export const MAX_STRING_OVERRIDES = 250;
export const MAX_STRING_OVERRIDE_LENGTH = 500;
export const MAX_STRING_TERMS = 40;
export const MAX_STRING_TERM_LENGTH = 80;
export const MAX_TITLE_LENGTH = 48;
export const MAX_DEVICE_TITLE_LENGTH = 60;
export const THEME_COLOR_NAMES = [
  'background',
  'card',
  'popover',
  'muted',
  'foreground',
  'mutedForeground',
  'border',
  'accent',
  'accentForeground',
  'accentText',
  'success',
  'warning',
  'destructive',
  'info',
];
export const MAX_BUTTON_LABEL_LENGTH = 6;
export const MAX_BREADCRUMBS = 50;
export const MAX_FONT_FAMILY_LENGTH = 64;
export const MAX_TIMEZONE_LENGTH = 24;

export const DEFAULT_PATTERNS = [
  'jwt',
  'auth_scheme',
  'named_value',
  'url_userinfo',
  'card',
];
export const OPTIONAL_PATTERNS = ['phone', 'iran_national_id'];
export const ALL_PATTERNS = [...DEFAULT_PATTERNS, ...OPTIONAL_PATTERNS];

export const TRACKING_MODES = ['always', 'on-demand'];
export const BUTTON_ALIGNMENTS = [
  'right-top',
  'right-center',
  'right-bottom',
  'left-top',
  'left-center',
  'left-bottom',
];
export const VIEWER_TABS = [
  'console',
  'network',
  'routes',
  'errors',
  'storage',
  'system',
];
export const HIDDEN_MENU_ITEMS = [
  'tracking',
  'recording',
  'status',
  'details',
  'debugLink',
  'keepLogs',
  'viewLogs',
  'settings',
  'upload',
  'actions',
];
export const THEME_PRESETS = ['dark', 'light', 'app'];
export const TEXT_DIRECTIONS = ['auto', 'ltr', 'rtl'];

export const TIMEZONE_PRESETS = [
  { value: 'local', label: 'Device local' },
  { value: 'utc', label: 'UTC' },
  { value: 'UTC+03:30', label: 'UTC+03:30 (Tehran)' },
  { value: 'UTC+01:00', label: 'UTC+01:00 (Central Europe)' },
  { value: 'UTC-05:00', label: 'UTC-05:00 (US Eastern)' },
];

export const SUPPORTED_TERM_KEYS = [
  { key: 'push', defaultValue: 'push' },
  { key: 'pop', defaultValue: 'pop' },
  { key: 'page', defaultValue: 'page' },
  { key: 'dialog', defaultValue: 'dialog' },
  { key: 'sheet', defaultValue: 'sheet' },
  { key: 'api', defaultValue: 'api' },
  { key: 'image', defaultValue: 'image' },
  { key: 'Device', defaultValue: 'Device' },
  { key: 'Screen', defaultValue: 'Screen' },
  { key: 'Locale', defaultValue: 'Locale' },
];

export const PERSIAN_STRING_PRESET = {
  textDirection: 'rtl',
  overrides: {
    viewLogs: 'مشاهده لاگ‌ها',
    uploadLogs: 'ارسال لاگ‌ها',
    settings: 'تنظیمات',
    trackDevice: 'ردیابی این دستگاه',
    startRecording: 'شروع ضبط',
    saveRecording: 'ذخیره ضبط',
    copyDebugLink: 'کپی لینک دیباگ',
    keepLogs: 'نگهداری لاگ روی دستگاه',
    search: 'جستجو',
    clear: 'پاک کردن',
    close: 'بستن',
    tabConsole: 'کنسول',
    tabNetwork: 'شبکه',
    tabRoutes: 'مسیرها',
    tabErrors: 'خطاها',
    tabStorage: 'حافظه',
    tabSystem: 'سیستم',
  },
  terms: {
    page: 'صفحه',
    dialog: 'پنجره',
    sheet: 'برگه',
    push: 'ورود',
    pop: 'بازگشت',
    Device: 'دستگاه',
    Screen: 'نمایشگر',
  },
};

export const QA_STRING_PRESET = {
  overrides: {
    viewLogs: 'Open Inspector',
    uploadLogs: 'Send Bug Report',
    trackDevice: 'Enable Live Capture',
    startRecording: 'Record Repro',
    saveRecording: 'Submit Repro',
    noteHint: 'Include Jira ticket ID and steps',
  },
};

export const ALL_SETTING_KEYS = [
  'reports.errors',
  'reports.requests',
  'reports.autoScreenshot',
  'reports.breadcrumbs',
  'privacy.headers',
  'privacy.keys',
  'privacy.patterns',
  'privacy.maxBodyBytes',
  'privacy.bodyPreviewBytes',
  'privacy.urlLimits',
  'capture.print',
  'capture.debugPrint',
  'capture.errors',
  'capture.network',
  'capture.ioHttpClient',
  'capture.routes',
  'capture.storage',
  'capture.ignoreUrls',
  'tracking.mode',
  'tracking.keepLastRun',
  'tracking.remoteControl',
  'tracking.timeZone',
  'tracking.title',
  'ui.showButton',
  'ui.title',
  'ui.followAppTheme',
  'ui.openWithTwoFingerHold',
  'ui.button.label',
  'ui.button.size',
  'ui.button.idleOpacity',
  'ui.button.alignment',
  'ui.tabs',
  'ui.hiddenMenuItems',
  'theme.preset',
  'theme.accent',
  'theme.colors',
  'theme.radius',
  'theme.fontFamily',
  'theme.monoFontFamily',
  'strings.textDirection',
  'strings.overrides',
  'strings.terms',
];

const NAME_RE = /^[A-Za-z0-9_.-]+$/;
const PROJECT_RE = /^[A-Za-z0-9_.-]{1,64}$/;
const HEX_COLOR_RE = /^#[0-9A-Fa-f]{6}$/;
const TIMEZONE_OFFSET_RE = /^UTC([+-])(\d{1,2})(?::(\d{2}))?$/i;

const isPlainObject = (v) =>
  v !== null && typeof v === 'object' && !Array.isArray(v);

/** Creates a fresh empty settings document. */
export function createEmptySettings() {
  return {
    reports: {
      errors: null,
      requests: null,
      breadcrumbs: null,
    },
    privacy: {
      headers: [],
      keys: [],
      patterns: [],
      maxBodyBytes: null,
      bodyPreviewBytes: null,
      urlLimits: {},
    },
    capture: {
      print: null,
      debugPrint: null,
      errors: null,
      network: null,
      ioHttpClient: null,
      routes: null,
      storage: null,
      ignoreUrls: [],
    },
    tracking: {
      mode: null,
      keepLastRun: null,
      remoteControl: null,
      timeZone: null,
      title: null,
    },
    ui: {
      showButton: null,
      title: null,
      followAppTheme: null,
      openWithTwoFingerHold: null,
      button: {
        label: null,
        size: null,
        idleOpacity: null,
        alignment: null,
      },
      tabs: null,
      hiddenMenuItems: [],
    },
    theme: {
      preset: null,
      accent: null,
      colors: {},
      radius: null,
      fontFamily: null,
      monoFontFamily: null,
    },
    strings: {
      textDirection: null,
      overrides: {},
      terms: {},
    },
  };
}

export const EMPTY_SETTINGS = createEmptySettings();

const stringList = (value) =>
  Array.isArray(value) ? value.filter((item) => typeof item === 'string') : [];

const nullableBool = (value) => (typeof value === 'boolean' ? value : null);

const nullableNum = (value) =>
  typeof value === 'number' && !Number.isNaN(value) ? value : null;

const nullableStr = (value) => {
  if (typeof value !== 'string') return null;
  return value === '' ? null : value;
};

/** @returns {Record<string, number>} */
const numberMap = (value) => {
  const out = {};
  if (!isPlainObject(value)) return out;
  Object.entries(value).forEach(([k, v]) => {
    if (typeof v === 'number' && !Number.isNaN(v)) {
      out[k] = v;
    }
  });
  return out;
};

/** @returns {Record<string, string>} */
const stringMap = (value) => {
  const out = {};
  if (!isPlainObject(value)) return out;
  Object.entries(value).forEach(([k, v]) => {
    if (typeof v === 'string') {
      out[k] = v;
    }
  });
  return out;
};

/**
 * Normalizes any partial or raw settings object into the canonical shape.
 * Preserves numeric/string values so `validateSettings` can flag out-of-range
 * entries instead of silently erasing them.
 */
export function normalizeSettings(raw) {
  const src = isPlainObject(raw) ? raw : {};
  const reports = isPlainObject(src.reports) ? src.reports : {};
  const privacy = isPlainObject(src.privacy) ? src.privacy : {};
  const capture = isPlainObject(src.capture) ? src.capture : {};
  const tracking = isPlainObject(src.tracking) ? src.tracking : {};
  const ui = isPlainObject(src.ui) ? src.ui : {};
  const button = isPlainObject(ui.button) ? ui.button : {};
  const theme = isPlainObject(src.theme) ? src.theme : {};
  const strings = isPlainObject(src.strings) ? src.strings : {};

  return {
    reports: {
      errors: nullableBool(reports.errors),
      requests: nullableBool(reports.requests),
      autoScreenshot: nullableBool(reports.autoScreenshot),
      breadcrumbs: nullableNum(reports.breadcrumbs),
    },
    privacy: {
      headers: stringList(privacy.headers),
      keys: stringList(privacy.keys),
      patterns: stringList(privacy.patterns),
      maxBodyBytes: nullableNum(privacy.maxBodyBytes),
      bodyPreviewBytes: nullableNum(privacy.bodyPreviewBytes),
      urlLimits: numberMap(privacy.urlLimits),
    },
    capture: {
      print: nullableBool(capture.print),
      debugPrint: nullableBool(capture.debugPrint),
      errors: nullableBool(capture.errors),
      network: nullableBool(capture.network),
      ioHttpClient: nullableBool(capture.ioHttpClient),
      routes: nullableBool(capture.routes),
      storage: nullableBool(capture.storage),
      ignoreUrls: stringList(capture.ignoreUrls),
    },
    tracking: {
      mode: nullableStr(tracking.mode),
      keepLastRun: nullableBool(tracking.keepLastRun),
      remoteControl: nullableBool(tracking.remoteControl),
      timeZone: nullableStr(tracking.timeZone),
      title: nullableStr(tracking.title),
    },
    ui: {
      showButton: nullableBool(ui.showButton),
      title: nullableStr(ui.title),
      followAppTheme: nullableBool(ui.followAppTheme),
      openWithTwoFingerHold: nullableBool(ui.openWithTwoFingerHold),
      button: {
        label: nullableStr(button.label),
        size: nullableNum(button.size),
        idleOpacity: nullableNum(button.idleOpacity),
        alignment: nullableStr(button.alignment),
      },
      tabs: Array.isArray(ui.tabs) ? stringList(ui.tabs) : null,
      hiddenMenuItems: stringList(ui.hiddenMenuItems),
    },
    theme: {
      preset: nullableStr(theme.preset),
      accent: nullableStr(theme.accent),
      colors: stringMap(theme.colors),
      radius: nullableNum(theme.radius),
      fontFamily: nullableStr(theme.fontFamily),
      monoFontFamily: nullableStr(theme.monoFontFamily),
    },
    strings: {
      textDirection: nullableStr(strings.textDirection),
      overrides: stringMap(strings.overrides),
      terms: stringMap(strings.terms),
    },
  };
}

export function cloneSettings(settings) {
  return normalizeSettings(settings);
}

/** @returns {Record<string, ReturnType<typeof normalizeSettings>>} */
export function normalizeProjectsMap(rawProjects) {
  const out = {};
  if (!isPlainObject(rawProjects)) return out;
  Object.entries(rawProjects).forEach(([name, value]) => {
    out[name] = normalizeSettings(value);
  });
  return out;
}

/**
 * Validates and unwraps a server response from `GET/PUT /api/v1/settings` or
 * `POST /api/v1/settings/rollback`. Throws on foreign or malformed answers.
 */
export function readSettingsResponse(response) {
  const data = response?.data;
  const valid =
    response?.success === true &&
    isPlainObject(data) &&
    Number.isInteger(data.version) &&
    data.version >= 0 &&
    typeof data.editable === 'boolean' &&
    isPlainObject(data.settings);
  if (!valid) {
    throw new Error('The server did not send valid remote settings.');
  }
  return {
    schemaVersion: Number.isInteger(data.schemaVersion)
      ? data.schemaVersion
      : SCHEMA_VERSION,
    version: data.version,
    updatedAt: typeof data.updatedAt === 'string' ? data.updatedAt : '',
    note: typeof data.note === 'string' ? data.note : '',
    editable: data.editable,
    settings: normalizeSettings(data.settings),
    projects: normalizeProjectsMap(data.projects),
    ...(typeof data.project === 'string' ? { project: data.project } : {}),
  };
}

/**
 * Validates and unwraps `GET /api/v1/settings/history`.
 */
export function readHistoryResponse(response) {
  const data = response?.data;
  let rawList = null;
  if (Array.isArray(data)) rawList = data;
  else if (isPlainObject(data) && Array.isArray(data.entries)) {
    rawList = data.entries;
  } else if (isPlainObject(data) && Array.isArray(data.history)) {
    rawList = data.history;
  }
  if (response?.success !== true || !rawList) {
    throw new Error('The server did not send settings history.');
  }
  return rawList
    .filter((item) => isPlainObject(item) && Number.isInteger(item.version))
    .map((item) => ({
      version: item.version,
      savedAt:
        typeof item.savedAt === 'string'
          ? item.savedAt
          : typeof item.updatedAt === 'string'
          ? item.updatedAt
          : '',
      note: typeof item.note === 'string' ? item.note : '',
      settings: normalizeSettings(item.settings),
      projects: normalizeProjectsMap(item.projects),
      changedKeys: Array.isArray(item.changedKeys)
        ? item.changedKeys.filter((k) => typeof k === 'string')
        : [],
      summary: typeof item.summary === 'string' ? item.summary : '',
    }));
}

const unionCaseInsensitive = (a, b) => {
  const out = [];
  const seen = new Set();
  [...a, ...b].forEach((item) => {
    const key = item.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      out.push(item);
    }
  });
  return out;
};

const unionExact = (a, b) => Array.from(new Set([...a, ...b]));

const minNonNull = (a, b) => {
  if (a === null) return b;
  if (b === null) return a;
  return Math.min(a, b);
};

const strictestBool = (a, b) => {
  if (a === false || b === false) return false;
  return b !== null ? b : a;
};

const overrideValue = (globalVal, overrideVal) =>
  overrideVal !== null ? overrideVal : globalVal;

/**
 * Merges global settings with a per-project override:
 * - Strictest wins for privacy.*, capture.ignoreUrls, capture.storage
 * - Respect-app-off (false wins) for tracking.remoteControl
 * - Override wins for capture.* (except storage/ignoreUrls), tracking.* (except remoteControl), ui.*, theme.*, strings.*
 */
export function mergeProjectSettings(globalRaw, overrideRaw) {
  const g = normalizeSettings(globalRaw);
  const o = normalizeSettings(overrideRaw);

  const mergedUrlLimits = { ...g.privacy.urlLimits };
  Object.entries(o.privacy.urlLimits).forEach(([k, v]) => {
    mergedUrlLimits[k] =
      k in mergedUrlLimits ? Math.min(mergedUrlLimits[k], v) : v;
  });

  const mergedPatterns = ALL_PATTERNS.filter(
    (id) => g.privacy.patterns.includes(id) || o.privacy.patterns.includes(id),
  );

  return {
    reports: {
      errors: overrideValue(g.reports.errors, o.reports.errors),
      requests: overrideValue(g.reports.requests, o.reports.requests),
      autoScreenshot: overrideValue(
        g.reports.autoScreenshot,
        o.reports.autoScreenshot,
      ),
      breadcrumbs: overrideValue(g.reports.breadcrumbs, o.reports.breadcrumbs),
    },
    privacy: {
      headers: unionCaseInsensitive(g.privacy.headers, o.privacy.headers),
      keys: unionCaseInsensitive(g.privacy.keys, o.privacy.keys),
      patterns: mergedPatterns,
      maxBodyBytes: minNonNull(g.privacy.maxBodyBytes, o.privacy.maxBodyBytes),
      bodyPreviewBytes: minNonNull(
        g.privacy.bodyPreviewBytes,
        o.privacy.bodyPreviewBytes,
      ),
      urlLimits: mergedUrlLimits,
    },
    capture: {
      print: overrideValue(g.capture.print, o.capture.print),
      debugPrint: overrideValue(g.capture.debugPrint, o.capture.debugPrint),
      errors: overrideValue(g.capture.errors, o.capture.errors),
      network: overrideValue(g.capture.network, o.capture.network),
      ioHttpClient: overrideValue(
        g.capture.ioHttpClient,
        o.capture.ioHttpClient,
      ),
      routes: overrideValue(g.capture.routes, o.capture.routes),
      storage: strictestBool(g.capture.storage, o.capture.storage),
      ignoreUrls: unionExact(g.capture.ignoreUrls, o.capture.ignoreUrls),
    },
    tracking: {
      mode: overrideValue(g.tracking.mode, o.tracking.mode),
      keepLastRun: overrideValue(
        g.tracking.keepLastRun,
        o.tracking.keepLastRun,
      ),
      remoteControl: strictestBool(
        g.tracking.remoteControl,
        o.tracking.remoteControl,
      ),
      timeZone: overrideValue(g.tracking.timeZone, o.tracking.timeZone),
      title: overrideValue(g.tracking.title, o.tracking.title),
    },
    ui: {
      showButton: overrideValue(g.ui.showButton, o.ui.showButton),
      title: overrideValue(g.ui.title, o.ui.title),
      followAppTheme: overrideValue(g.ui.followAppTheme, o.ui.followAppTheme),
      openWithTwoFingerHold: overrideValue(
        g.ui.openWithTwoFingerHold,
        o.ui.openWithTwoFingerHold,
      ),
      button: {
        label: overrideValue(g.ui.button.label, o.ui.button.label),
        size: overrideValue(g.ui.button.size, o.ui.button.size),
        idleOpacity: overrideValue(
          g.ui.button.idleOpacity,
          o.ui.button.idleOpacity,
        ),
        alignment: overrideValue(g.ui.button.alignment, o.ui.button.alignment),
      },
      tabs:
        o.ui.tabs !== null
          ? [...o.ui.tabs]
          : g.ui.tabs !== null
          ? [...g.ui.tabs]
          : null,
      // Like the tabs: a project that has its own list uses only that one.
      hiddenMenuItems: [
        ...(o.ui.hiddenMenuItems.length
          ? o.ui.hiddenMenuItems
          : g.ui.hiddenMenuItems),
      ],
    },
    theme: {
      preset: overrideValue(g.theme.preset, o.theme.preset),
      accent: overrideValue(g.theme.accent, o.theme.accent),
      colors: { ...g.theme.colors, ...o.theme.colors },
      radius: overrideValue(g.theme.radius, o.theme.radius),
      fontFamily: overrideValue(g.theme.fontFamily, o.theme.fontFamily),
      monoFontFamily: overrideValue(
        g.theme.monoFontFamily,
        o.theme.monoFontFamily,
      ),
    },
    strings: {
      textDirection: overrideValue(
        g.strings.textDirection,
        o.strings.textDirection,
      ),
      overrides: { ...g.strings.overrides, ...o.strings.overrides },
      terms: { ...g.strings.terms, ...o.strings.terms },
    },
  };
}

/** Validates a header/key name before adding to a list. */
export function nameProblem(name, list = []) {
  const trimmed = String(name ?? '').trim();
  if (!trimmed) return 'empty';
  if (trimmed.length > MAX_NAME_LENGTH) return 'long';
  if (!NAME_RE.test(trimmed) || !trimmed.replace(/[_-]/g, '')) return 'chars';
  const lower = trimmed.toLowerCase();
  if (list.some((item) => item.toLowerCase() === lower)) return 'duplicate';
  if (list.length >= MAX_NAMES) return 'full';
  return null;
}

/** Validates a project override name. */
export function projectNameProblem(name, existing = []) {
  const trimmed = String(name ?? '').trim();
  if (!trimmed) return 'empty';
  if (!PROJECT_RE.test(trimmed)) return 'chars';
  if (existing.includes(trimmed)) return 'duplicate';
  return null;
}

export function isValidTimeZone(value) {
  if (value === null) return true;
  if (typeof value !== 'string') return false;
  if (value.length === 0 || value.length > MAX_TIMEZONE_LENGTH) return false;
  const lower = value.toLowerCase();
  if (lower === 'local' || lower === 'utc') return true;
  const match = value.match(TIMEZONE_OFFSET_RE);
  if (!match) return false;
  const hours = Number(match[2]);
  const minutes = match[3] ? Number(match[3]) : 0;
  if (hours > 14 || minutes >= 60) return false;
  if (hours === 14 && minutes > 0) return false;
  return true;
}

function validateNameList(list, key, errors) {
  if (!Array.isArray(list)) {
    errors[key] = 'Must be a list of names.';
    return;
  }
  if (list.length > MAX_NAMES) {
    errors[key] = `At most ${MAX_NAMES} names allowed.`;
    return;
  }
  const seen = new Set();
  for (const item of list) {
    if (
      typeof item !== 'string' ||
      !item ||
      item.length > MAX_NAME_LENGTH ||
      !NAME_RE.test(item) ||
      !item.replace(/[_-]/g, '')
    ) {
      errors[key] =
        'Names must be 1 to 64 letters, digits, _ . or - characters.';
      return;
    }
    const lower = item.toLowerCase();
    if (seen.has(lower)) {
      errors[key] = `Duplicate entry "${item}".`;
      return;
    }
    seen.add(lower);
  }
}

function validateBytesLimit(value, key, errors) {
  if (value === null) return;
  if (!Number.isInteger(value) || value < 0 || value > MAX_BODY_BYTES) {
    errors[key] = `Must be an integer between 0 and ${MAX_BODY_BYTES} bytes.`;
  }
}

function validatePrivacy(privacy, prefix, errors) {
  validateNameList(privacy.headers, `${prefix}privacy.headers`, errors);
  validateNameList(privacy.keys, `${prefix}privacy.keys`, errors);

  if (
    !Array.isArray(privacy.patterns) ||
    privacy.patterns.some((id) => !ALL_PATTERNS.includes(id))
  ) {
    errors[`${prefix}privacy.patterns`] = 'Contains an unknown pattern id.';
  }

  validateBytesLimit(
    privacy.maxBodyBytes,
    `${prefix}privacy.maxBodyBytes`,
    errors,
  );
  validateBytesLimit(
    privacy.bodyPreviewBytes,
    `${prefix}privacy.bodyPreviewBytes`,
    errors,
  );

  const entries = Object.entries(privacy.urlLimits || {});
  if (entries.length > MAX_URL_LIMITS) {
    errors[
      `${prefix}privacy.urlLimits`
    ] = `At most ${MAX_URL_LIMITS} URL limits allowed.`;
  } else {
    for (const [pattern, limit] of entries) {
      if (!pattern.trim() || pattern.length > MAX_IGNORE_URL_LENGTH) {
        errors[`${prefix}privacy.urlLimits`] =
          'URL substring must be 1 to 200 characters.';
        break;
      }
      if (!Number.isInteger(limit) || limit < 0 || limit > MAX_BODY_BYTES) {
        errors[
          `${prefix}privacy.urlLimits`
        ] = `Limit for "${pattern}" must be 0 to ${MAX_BODY_BYTES} bytes.`;
        break;
      }
    }
  }
}

function validateCaptureAndTracking(s, prefix, errors) {
  if (s.capture.ignoreUrls.length > MAX_IGNORE_URLS) {
    errors[
      `${prefix}capture.ignoreUrls`
    ] = `At most ${MAX_IGNORE_URLS} ignored URLs allowed.`;
  } else if (
    s.capture.ignoreUrls.some(
      (u) => !u.trim() || u.length > MAX_IGNORE_URL_LENGTH,
    )
  ) {
    errors[`${prefix}capture.ignoreUrls`] =
      'Ignored URL substrings must be 1 to 200 characters.';
  }

  if (s.tracking.mode !== null && !TRACKING_MODES.includes(s.tracking.mode)) {
    errors[`${prefix}tracking.mode`] = 'Mode must be "always" or "on-demand".';
  }
  if (!isValidTimeZone(s.tracking.timeZone)) {
    errors[`${prefix}tracking.timeZone`] =
      'Use "local", "utc", or a fixed offset like UTC+03:30.';
  }
  if (
    s.tracking.title !== null &&
    s.tracking.title.length > MAX_DEVICE_TITLE_LENGTH
  ) {
    errors[
      `${prefix}tracking.title`
    ] = `Device title must be ${MAX_DEVICE_TITLE_LENGTH} characters or fewer.`;
  }
}

function validateUi(ui, prefix, errors) {
  if (ui.title !== null && ui.title.length > MAX_TITLE_LENGTH) {
    errors[
      `${prefix}ui.title`
    ] = `Title must be ${MAX_TITLE_LENGTH} characters or fewer.`;
  }
  if (
    ui.button.label !== null &&
    (ui.button.label.length < 1 ||
      ui.button.label.length > MAX_BUTTON_LABEL_LENGTH)
  ) {
    errors[
      `${prefix}ui.button.label`
    ] = `Button label must be 1 to ${MAX_BUTTON_LABEL_LENGTH} characters.`;
  }
  if (
    ui.button.size !== null &&
    (!Number.isFinite(ui.button.size) ||
      ui.button.size < 36 ||
      ui.button.size > 80)
  ) {
    errors[`${prefix}ui.button.size`] = 'Button size must be 36 to 80 px.';
  }
  if (
    ui.button.idleOpacity !== null &&
    (!Number.isFinite(ui.button.idleOpacity) ||
      ui.button.idleOpacity < 0.1 ||
      ui.button.idleOpacity > 1.0)
  ) {
    errors[`${prefix}ui.button.idleOpacity`] =
      'Idle opacity must be between 0.1 and 1.0.';
  }
  if (
    ui.button.alignment !== null &&
    !BUTTON_ALIGNMENTS.includes(ui.button.alignment)
  ) {
    errors[`${prefix}ui.button.alignment`] = 'Invalid button alignment.';
  }
  validateViewer(ui, prefix, errors);
}

function validateViewer(ui, prefix, errors) {
  if (ui.tabs !== null) {
    const validTabs =
      ui.tabs.length > 0 &&
      ui.tabs.every((t) => VIEWER_TABS.includes(t)) &&
      new Set(ui.tabs).size === ui.tabs.length;
    if (!validTabs) {
      errors[`${prefix}ui.tabs`] =
        'Select at least one unique built-in viewer tab.';
    }
  }
  if (ui.hiddenMenuItems.some((item) => !HIDDEN_MENU_ITEMS.includes(item))) {
    errors[`${prefix}ui.hiddenMenuItems`] = 'Contains an unknown menu item.';
  }
}

function validateTheme(theme, prefix, errors) {
  if (theme.preset !== null && !THEME_PRESETS.includes(theme.preset)) {
    errors[`${prefix}theme.preset`] = 'Preset must be dark, light, or app.';
  }
  if (theme.accent !== null && !HEX_COLOR_RE.test(theme.accent)) {
    errors[`${prefix}theme.accent`] = 'Accent must be a #RRGGBB hex color.';
  }
  const badColor = Object.entries(theme.colors).find(
    ([name, value]) =>
      !THEME_COLOR_NAMES.includes(name) || !HEX_COLOR_RE.test(value),
  );
  if (badColor) {
    errors[
      `${prefix}theme.colors`
    ] = `${badColor[0]}: use a known colour name and a #RRGGBB value.`;
  }
  if (
    theme.radius !== null &&
    (!Number.isFinite(theme.radius) || theme.radius < 0 || theme.radius > 24)
  ) {
    errors[`${prefix}theme.radius`] = 'Corner radius must be 0 to 24 px.';
  }
  if (
    theme.fontFamily !== null &&
    theme.fontFamily.length > MAX_FONT_FAMILY_LENGTH
  ) {
    errors[
      `${prefix}theme.fontFamily`
    ] = `Font family must be ${MAX_FONT_FAMILY_LENGTH} characters or fewer.`;
  }
  if (
    theme.monoFontFamily !== null &&
    theme.monoFontFamily.length > MAX_FONT_FAMILY_LENGTH
  ) {
    errors[
      `${prefix}theme.monoFontFamily`
    ] = `Monospace font must be ${MAX_FONT_FAMILY_LENGTH} characters or fewer.`;
  }
}

function validateStrings(strings, prefix, errors) {
  if (
    strings.textDirection !== null &&
    !TEXT_DIRECTIONS.includes(strings.textDirection)
  ) {
    errors[`${prefix}strings.textDirection`] =
      'Text direction must be auto, ltr, or rtl.';
  }

  const overrideEntries = Object.entries(strings.overrides || {});
  if (overrideEntries.length > MAX_STRING_OVERRIDES) {
    errors[
      `${prefix}strings.overrides`
    ] = `At most ${MAX_STRING_OVERRIDES} string overrides allowed.`;
  } else if (
    overrideEntries.some(
      ([k, v]) =>
        !k.trim() ||
        k.length > MAX_NAME_LENGTH ||
        v.length > MAX_STRING_OVERRIDE_LENGTH,
    )
  ) {
    errors[
      `${prefix}strings.overrides`
    ] = `Keys must be non-empty and values ${MAX_STRING_OVERRIDE_LENGTH} chars or fewer.`;
  }

  const termEntries = Object.entries(strings.terms || {});
  if (termEntries.length > MAX_STRING_TERMS) {
    errors[
      `${prefix}strings.terms`
    ] = `At most ${MAX_STRING_TERMS} term overrides allowed.`;
  } else if (
    termEntries.some(
      ([k, v]) =>
        !k.trim() ||
        k.length > MAX_NAME_LENGTH ||
        v.length > MAX_STRING_TERM_LENGTH,
    )
  ) {
    errors[
      `${prefix}strings.terms`
    ] = `Keys must be non-empty and values ${MAX_STRING_TERM_LENGTH} chars or fewer.`;
  }
}

function validateReports({ breadcrumbs }, prefix, errors) {
  if (
    breadcrumbs !== null &&
    (!Number.isInteger(breadcrumbs) ||
      breadcrumbs < 0 ||
      breadcrumbs > MAX_BREADCRUMBS)
  ) {
    errors[
      `${prefix}reports.breadcrumbs`
    ] = `Steps must be a whole number from 0 to ${MAX_BREADCRUMBS}.`;
  }
}

function validateUiThemeStrings(s, prefix, errors) {
  validateUi(s.ui, prefix, errors);
  validateTheme(s.theme, prefix, errors);
  validateStrings(s.strings, prefix, errors);
}

function validateOneSettings(raw, prefix, errors) {
  const s = normalizeSettings(raw);
  validateReports(s.reports, prefix, errors);
  validatePrivacy(s.privacy, prefix, errors);
  validateCaptureAndTracking(s, prefix, errors);
  validateUiThemeStrings(s, prefix, errors);
}

/**
 * Validates settings and optional project overrides against settings-schema.json.
 * Returns `{ valid: boolean, errors: Record<string, string> }`.
 */
export function validateSettings(settings, projects = {}) {
  const errors = {};
  validateOneSettings(settings, '', errors);
  if (isPlainObject(projects)) {
    Object.entries(projects).forEach(([projectName, projSettings]) => {
      if (!PROJECT_RE.test(projectName)) {
        errors[`projects.${projectName}`] =
          'Project name must be 1 to 64 letters, digits, _ . or - characters.';
        return;
      }
      validateOneSettings(projSettings, `projects.${projectName}.`, errors);
    });
  }
  return { valid: Object.keys(errors).length === 0, errors };
}

/** Reads a dotted setting key (e.g. `ui.button.size`). */
export function getFieldValue(settings, key) {
  const parts = key.split('.');
  let cursor = settings;
  for (const part of parts) {
    if (cursor == null || typeof cursor !== 'object') return undefined;
    cursor = cursor[part];
  }
  return cursor;
}

const UNSAFE_KEYS = new Set(['__proto__', 'constructor', 'prototype']);

/** Returns a new cloned settings object with one dotted key updated. */
export function setFieldValue(settings, key, value) {
  const next = cloneSettings(settings);
  const parts = String(key).split('.');
  if (parts.some((p) => !p || UNSAFE_KEYS.has(p))) return next;
  let cursor = next;
  for (let i = 0; i < parts.length - 1; i++) {
    if (
      cursor == null ||
      typeof cursor !== 'object' ||
      !Object.hasOwn(cursor, parts[i])
    ) {
      return next;
    }
    cursor = cursor[parts[i]];
  }
  const last = parts[parts.length - 1];
  if (cursor != null && typeof cursor === 'object') {
    cursor[last] = value;
  }
  return next;
}

const canonicalValue = (key, value) => {
  if (key === 'privacy.patterns' && Array.isArray(value)) {
    return ALL_PATTERNS.filter((id) => value.includes(id));
  }
  if (key === 'ui.hiddenMenuItems' && Array.isArray(value)) {
    return HIDDEN_MENU_ITEMS.filter((id) => value.includes(id));
  }
  if (isPlainObject(value)) {
    return Object.keys(value)
      .sort()
      .reduce((acc, k) => {
        acc[k] = value[k];
        return acc;
      }, {});
  }
  return value;
};

/**
 * Computes changed dotted keys between two settings objects.
 * Returns `Array<{ key: string, before: unknown, after: unknown }>`.
 */
export function diffSettings(aRaw, bRaw, prefix = '') {
  const a = normalizeSettings(aRaw);
  const b = normalizeSettings(bRaw);
  const changes = [];
  for (const key of ALL_SETTING_KEYS) {
    const before = getFieldValue(a, key);
    const after = getFieldValue(b, key);
    const left = JSON.stringify(canonicalValue(key, before));
    const right = JSON.stringify(canonicalValue(key, after));
    if (left !== right) {
      changes.push({ key: `${prefix}${key}`, before, after });
    }
  }
  return changes;
}

/**
 * Computes all changed keys across global settings and every project override.
 */
export function diffAllSettings(
  aGlobal,
  aProjects = {},
  bGlobal,
  bProjects = {},
) {
  const changes = diffSettings(aGlobal, bGlobal);
  const names = Array.from(
    new Set([...Object.keys(aProjects || {}), ...Object.keys(bProjects || {})]),
  ).sort();
  for (const name of names) {
    const inA = Object.hasOwn(aProjects || {}, name);
    const inB = Object.hasOwn(bProjects || {}, name);
    if (!inA && inB) {
      const sub = diffSettings(EMPTY_SETTINGS, bProjects[name], `[${name}] `);
      if (sub.length > 0) changes.push(...sub);
      else {
        changes.push({
          key: `[${name}] (project override)`,
          before: null,
          after: 'added',
        });
      }
    } else if (inA && !inB) {
      changes.push({
        key: `[${name}] (project override)`,
        before: 'configured',
        after: 'removed',
      });
    } else {
      changes.push(
        ...diffSettings(aProjects[name], bProjects[name], `[${name}] `),
      );
    }
  }
  return changes;
}

const shellArg = (text) => {
  if (/^[A-Za-z0-9_./:@+=,#-]+$/.test(text)) return text;
  return `'${text.replace(/'/g, `'\\''`)}'`;
};

/**
 * Generates a copyable `logspy settings set ...` CLI command for all non-empty
 * fields in `settings`.
 */
export function settingsToCliCommand(settingsRaw, project = '') {
  const s = normalizeSettings(settingsRaw);
  const diffs = diffSettings(EMPTY_SETTINGS, s);
  const projectFlag = project?.trim()
    ? ` --project ${shellArg(project.trim())}`
    : '';
  if (diffs.length === 0) {
    return `logspy settings get${projectFlag}`;
  }
  const assignments = diffs.map(({ key, after }) => {
    let serialized;
    if (Array.isArray(after)) {
      serialized = after.join(',');
    } else if (isPlainObject(after)) {
      serialized = JSON.stringify(after);
    } else {
      serialized = String(after);
    }
    return shellArg(`${key}=${serialized}`);
  });
  return `logspy settings set${projectFlag} ${assignments.join(' ')}`;
}

/**
 * Groups online client devices by their reported `room.tags.settings`.
 * Returns `{ current, older, trying, unsupported }`, each a list of rooms.
 */
export function groupDevicesBySettings(rooms, version) {
  const groups = { current: [], older: [], trying: [], unsupported: [] };
  const expected = String(version);
  (rooms || []).filter(isClient).forEach((room) => {
    const tag = readSettingsTag(room.tags?.settings);
    if (!tag.version) groups.unsupported.push(room);
    else if (tag.trying) groups.trying.push(room);
    else groups[tag.version === expected ? 'current' : 'older'].push(room);
  });
  return groups;
}

export function formatBytesShort(bytes) {
  if (bytes === null || bytes === undefined || !Number.isFinite(bytes)) {
    return 'App default';
  }
  if (bytes === 0) return '0 B';
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${Number((bytes / 1024).toFixed(1))} KB`;
  return `${Number((bytes / (1024 * 1024)).toFixed(2))} MB`;
}
