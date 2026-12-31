/**
 * Interactive step-by-step "What Happened" demos embedded on EVERY docs page.
 * Shows the trigger (left), animated wire/signal packet (center), live result
 * or output (right), a gliding mini AI cursor with action pill, plain-English
 * explanation of what happened at each step, autoplay toggle, and deep-link to
 * the live interactive Studio (`../play.html?...&autoplay=1`).
 */

export interface DocDemoFrame {
  title: string;
  whatHappened: string;
  focus: 'left' | 'bridge' | 'right';
  cursorLabel: string;
  leftTitle: string;
  leftBadge: string;
  leftLines: string[];
  bridgePacket: string;
  bridgeDir: 'right' | 'left' | 'both';
  rightTitle: string;
  rightBadge: string;
  rightLines: string[];
  tone?: 'violet' | 'cyan' | 'emerald' | 'amber' | 'red';
}

export interface DocDemoSpec {
  slug: string;
  eyebrow: string;
  headline: string;
  summary: string;
  studioHref: string;
  studioLabel: string;
  frames: DocDemoFrame[];
}

const f = (
  title: string,
  whatHappened: string,
  focus: DocDemoFrame['focus'],
  cursorLabel: string,
  leftTitle: string,
  leftBadge: string,
  leftLines: string[],
  bridgePacket: string,
  bridgeDir: DocDemoFrame['bridgeDir'],
  rightTitle: string,
  rightBadge: string,
  rightLines: string[],
  tone: DocDemoFrame['tone'] = 'violet',
): DocDemoFrame => ({
  title,
  whatHappened,
  focus,
  cursorLabel,
  leftTitle,
  leftBadge,
  leftLines,
  bridgePacket,
  bridgeDir,
  rightTitle,
  rightBadge,
  rightLines,
  tone,
});

export const DOC_DEMOS: Record<string, DocDemoSpec> = {
  features: {
    slug: 'features',
    eyebrow: 'General Interactive Demo',
    headline: 'How LOGSPY works end-to-end',
    summary: 'Watch every core signal move from a Flutter app into the live browser panel and back.',
    studioHref: '../play.html?device=iphone&tour=1&mode=general&autoplay=1',
    studioLabel: 'Watch General Tour live',
    frames: [
      f(
        'Capture logs & errors',
        'A print, LogSpy.log, or uncaught crash fires in your Flutter app and streams immediately over WebSocket with structured JSON payloads and full stack traces.',
        'left',
        'App emits event',
        'Flutter App',
        'SDK active',
        ["LogSpy.log('Cart updated', data: {", "  'items': 2, 'total': 128", '});', 'StateError: Payment sheet failed'],
        'console + stack',
        'right',
        'LOGSPY Panel',
        'Console',
        ['INFO  Cart updated {items: 2, total: 128}', 'ERR   StateError: Payment sheet failed', '      ▸ shop_tab.dart:220:9'],
        'violet',
      ),
      f(
        'Redact & stream network',
        'LogSpyDioInterceptor captures headers, bodies, and timing — scrubbing Authorization tokens and passwords on the device BEFORE anything leaves the phone.',
        'bridge',
        'On-device redaction',
        'Dio / http',
        'Interceptor',
        ['POST /posts', 'Authorization: Bearer sk_live_…', 'body: {"items":2,"total":128}'],
        'auth: <redacted>',
        'right',
        'LOGSPY Panel',
        'Network',
        ['POST /posts  201  183ms', 'authorization: <redacted>', 'Action: Copy as cURL'],
        'emerald',
      ),
      f(
        'Trace routes & storage',
        'Every Navigator push/pop builds a chronological timeline, while SharedPreferences values are read on demand when you press Refresh in Storage.',
        'right',
        'Timeline updated',
        'Navigator + Prefs',
        'Observer',
        ['push /product (LOGSPY Hoodie)', 'pop  /product → /', 'demo_user = "Sara"'],
        'route + storage',
        'both',
        'LOGSPY Panel',
        'Routes & Storage',
        ['push /product', 'pop  /product → /', 'Storage: demo_user = "Sara"'],
        'cyan',
      ),
      f(
        'Control remotely',
        'Toggle Tracking on/off, start a bug recording with a note, or execute /run actions directly from the browser panel — updating the live phone in real time.',
        'bridge',
        'Remote command',
        'Flutter App',
        'Live reaction',
        ['Action "Add to cart" executed', 'Cart badge updated: $128', 'LS viewer bubble ready'],
        '/run Add to cart',
        'left',
        'LOGSPY Panel',
        'Toolbar',
        ['Tracking: ● ON', '● Record → Save note', 'Actions ▾ Add to cart'],
        'amber',
      ),
    ],
  },

  'getting-started': {
    slug: 'getting-started',
    eyebrow: 'Step-by-step walkthrough',
    headline: 'From zero to live logs in 3 commands',
    summary: 'See what each setup command modifies and when the first log frame hits your panel.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=console&autoplay=1',
    studioLabel: 'Try Console live',
    frames: [
      f(
        'Add package',
        'Adds the logspy SDK to pubspec.yaml. Without its build flags LOGSPY stays off: no hooks, no connection and no floating button.',
        'left',
        'Install SDK',
        'Terminal',
        'Step 1',
        ['$ flutter pub add logspy', '+ logspy 1.x.x', 'Off until LOGSPY_ENABLED=true'],
        'pubspec.yaml',
        'right',
        'Project State',
        'Safe default',
        ['SDK installed (dormant)', 'No hooks attached', 'No network traffic'],
        'violet',
      ),
      f(
        'Run setup helper',
        'logspy:setup configures platform permissions/hooks cleanly across Android, iOS, web, and desktop targets without breaking existing files.',
        'bridge',
        'Configure targets',
        'Terminal',
        'Step 2',
        ['$ dart run logspy:setup --server …', '✓ Android manifest checked', '✓ iOS / macOS / web ready'],
        'platform files',
        'right',
        '6 Platforms',
        'Ready',
        ['Android ✓   iOS ✓', 'Web ✓       macOS ✓', 'Windows ✓   Linux ✓'],
        'cyan',
      ),
      f(
        'Wire LogSpy.run',
        'Wrapping main() in LogSpy.run puts LOGSPY outermost so uncaught errors are captured while still forwarding to Sentry or Crashlytics.',
        'left',
        'Wrap main()',
        'lib/main.dart',
        'Step 3',
        ['void main() => LogSpy.run(() {', '  runApp(const MyApp());', '});'],
        'WS connect',
        'right',
        'LOGSPY Server',
        'Room created',
        ['Room: a8f2…local created', 'Device joined: iPhone demo', 'Status: ● Live'],
        'emerald',
      ),
    ],
  },

  platforms: {
    slug: 'platforms',
    eyebrow: 'Cross-platform flow',
    headline: 'How LOGSPY adapts across six platforms',
    summary: 'Conditional imports keep dart:io off the web while preserving one unified SDK API.',
    studioHref: '../play.html?device=iphone&tour=1&mode=general',
    studioLabel: 'Open Studio',
    frames: [
      f(
        'Platform selection',
        'At compile time, Dart selects the IO implementation on mobile/desktop or package:web + dart:js_interop on Flutter Web.',
        'bridge',
        'Conditional import',
        'lib/src/platform/',
        'Build time',
        ["import 'platform_io.dart'", "  if (dart.library.js_interop)", "  'platform_web.dart';"],
        'conditional import',
        'right',
        'Compiled Target',
        'Matched',
        ['Mobile/Desktop → dart:io', 'Web/PWA → package:web', 'Single public API'],
        'cyan',
      ),
      f(
        'Device metadata',
        'Each platform reports OS name, version, model, screen size, and supported capture capabilities into the System tab.',
        'left',
        'Read OS info',
        'Running Device',
        'Runtime',
        ['iOS 18.5 · iPhone', 'Android 15 · Pixel 9', 'Web · Chromium PWA'],
        'client-info',
        'right',
        'Panel System Tab',
        'Synced',
        ['OS / Version displayed', 'App build & SDK version', 'Screen details'],
        'violet',
      ),
      f(
        'Host connectivity',
        'logspy:setup configures cleartext local-network access for dev servers on Android/iOS so real devices reach your laptop immediately.',
        'right',
        'Connected',
        'Dev Machine',
        ':6752',
        ['LOGSPY server listening', 'LAN IP auto-detected'],
        'ws://host:6752',
        'both',
        'Real Devices',
        'Online',
        ['iPhone ● Live', 'Android ● Live', 'macOS ● Live'],
        'emerald',
      ),
    ],
  },

  configuration: {
    slug: 'configuration',
    eyebrow: 'Runtime & flags',
    headline: 'How build flags & LogSpyConfig merge',
    summary: 'See how dart-define flags, LogSpyConfig, and LogSpy.log() control capture safely.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=console&autoplay=1',
    studioLabel: 'Try Console live',
    frames: [
      f(
        'Enable with dart-define',
        'Without LOGSPY_ENABLED=true, LOGSPY skips hook installation, WebSocket connections, and the floating button completely.',
        'left',
        'Pass flag',
        'Build Command',
        'Compile-time',
        ['flutter run', '  --dart-define=LOGSPY_ENABLED=true', '  --dart-define=LOGSPY_SERVER=host:6752'],
        'LOGSPY_ENABLED=true',
        'right',
        'SDK Boot',
        'Enabled',
        ['Capture hooks installed', 'WebSocket client armed', 'Floating button mounted'],
        'emerald',
      ),
      f(
        'Configure privacy & tracking',
        'LogSpyConfig defines hard ceilings in code — tracking mode (always vs onDemand), timeZone, redaction rules, and body size limits.',
        'bridge',
        'Set ceilings',
        'LogSpyConfig',
        'In Dart',
        ['LogSpyConfig(', '  tracking: LogSpyTracking.onDemand,', '  timeZone: "UTC",', ')'],
        'policy ceiling',
        'right',
        'Effective Device',
        'Protected',
        ['Waits silently until toggled', 'Timestamps aligned to UTC', 'Server cannot loosen limits'],
        'violet',
      ),
      f(
        'Emit structured logs',
        'LogSpy.log attaches maps, lists, and levels; LogSpy.identify tags the user so support teams find their exact device instantly.',
        'left',
        'Tag user + log',
        'App Code',
        'Runtime',
        ["LogSpy.identify('u-42', traits: {'plan': 'pro'});", "LogSpy.log('Order paid', data: {'id': 91});"],
        'structured atom',
        'right',
        'Panel Console',
        'Searchable',
        ['Device row: Sara · Pro', 'INFO Order paid {id: 91}', 'Expandable JSON tree'],
        'cyan',
      ),
    ],
  },

  integrations: {
    slug: 'integrations',
    eyebrow: 'Zero-conflict hooks',
    headline: 'Coexisting with Dio, Talker, Sentry & Crashlytics',
    summary: 'LOGSPY chains handlers instead of replacing them — your existing tools never drop an event.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=network&autoplay=1',
    studioLabel: 'Try Network live',
    frames: [
      f(
        'Chained error handlers',
        'An uncaught error enters LogSpy.run first, records a full snapshot with stack trace, and forwards untouched to Sentry and Crashlytics.',
        'bridge',
        'Chain & forward',
        'App throws error',
        'Zone / Flutter',
        ['StateError: Payment sheet failed', '  at shop_tab.dart:220'],
        'clone → forward',
        'right',
        'All Listeners',
        'Intact',
        ['✓ LOGSPY Console (stack)', '✓ Sentry.captureException', '✓ Crashlytics.recordError'],
        'red',
      ),
      f(
        'Dio interceptor order',
        'Add LogSpyDioInterceptor() last so it records the final headers, query params, and transformed responses without mutating the request.',
        'left',
        'Read-only tap',
        'Dio Pipeline',
        'Middleware',
        ['1. AuthInterceptor (adds token)', '2. TalkerDioLogger', '3. LogSpyDioInterceptor()'],
        'request copy',
        'right',
        'Panel Network',
        'Redacted',
        ['POST /posts → 201', 'Authorization: <redacted>', 'Original request untouched'],
        'emerald',
      ),
      f(
        'Talker bridge',
        'Attaching LogSpyTalker.attach(talker) mirrors every Talker info, warning, and error line live into the LOGSPY Console.',
        'bridge',
        'Mirror logs',
        'Talker',
        'Logger',
        ['talker.warning(', "  'Promo TRY404 invalid'", ');'],
        'log mirror',
        'right',
        'Panel Console',
        'Tagged',
        ['WARN [talker] Promo TRY404', 'Searchable & exportable'],
        'amber',
      ),
    ],
  },

  viewer: {
    slug: 'viewer',
    eyebrow: 'On-device debugging',
    headline: 'Inside the floating LS bubble & viewer',
    summary: 'Inspect logs, network, routes, storage, and actions directly on the phone — no laptop needed.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=viewer&autoplay=1',
    studioLabel: 'Open real LS bubble',
    frames: [
      f(
        'Floating LS button',
        'LogSpy.overlay mounts a draggable purple LS bubble displaying live connection status (green dot) and unread error count badge.',
        'left',
        'Tap LS bubble',
        'Phone Screen',
        'Overlay',
        ['[LS]  ● Online  [2 errors]', 'Draggable · snaps to edge', 'Remembers position locally'],
        'LogSpy.openViewer()',
        'right',
        'In-App Sheet',
        'Opened',
        ['Slides up smoothly over app', '6 tabs built in', 'No server required'],
        'violet',
      ),
      f(
        '6 full debugging tabs',
        'Browse Console, Network, Routes, Errors, Storage, and System with search, level chips, and copy-as-cURL right on the device.',
        'right',
        'Filter & inspect',
        'Cached Ring Buffer',
        'Offline OK',
        ['Last console lines', 'Network headers & bodies', 'Routes + SharedPrefs'],
        'instant read',
        'both',
        'Viewer Tabs',
        'Interactive',
        ['Console · Network · Routes', 'Errors · Storage · System', 'Copy or share the logs'],
        'cyan',
      ),
      f(
        'Dismiss back to app',
        'Closing the viewer returns seamlessly to the exact app screen without losing navigation state or form inputs.',
        'left',
        'Back to app',
        'Phone App',
        'State intact',
        ['Cart & scroll preserved', 'LS bubble stays accessible'],
        'overlay closed',
        'left',
        'Panel',
        'Synced',
        ['Logs continue streaming', 'Open viewer logged in Console'],
        'emerald',
      ),
    ],
  },

  'remote-control': {
    slug: 'remote-control',
    eyebrow: 'Bi-directional control',
    headline: 'Tracking on demand & live remote actions',
    summary: 'Devices stay silent until a tester flips Tracking ON, then respond to panel commands instantly.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=remote-control&autoplay=1',
    studioLabel: 'Try Tracking live',
    frames: [
      f(
        'Flip Tracking OFF',
        'Switching Tracking off sends /tracking off to the device. Capture pauses cleanly and persists across app restarts.',
        'right',
        'Toggle OFF',
        'Phone Device',
        'Silent mode',
        ['Capture hooks paused', 'Zero log spam sent', 'Preference saved on device'],
        '/tracking off',
        'left',
        'Panel Header',
        'Tracking: OFF',
        ['Switch: ○ Not tracking', 'Status dot muted'],
        'amber',
      ),
      f(
        'Flip Tracking ON',
        'When a tester wants to debug a user session, toggling Tracking ON immediately re-enables live log, network, and route streaming.',
        'bridge',
        'Toggle ON',
        'Phone Device',
        'Streaming',
        ['Hooks resumed instantly', 'Live frames flowing'],
        '/tracking on',
        'both',
        'Panel Header',
        'Tracking: ON',
        ['Switch: ● Tracking', '● Live stream active'],
        'emerald',
      ),
      f(
        'Run registered action',
        'Picking an item in the Actions menu (or typing /run <name> in Console) executes your registered Dart callback on the live phone.',
        'left',
        'Execute callback',
        'Flutter App',
        'Callback runs',
        ['shopCart.update(hoodie, 1)', 'Returns: "2 in cart"'],
        '/run Add to cart',
        'both',
        'Panel Console',
        'Reply shown',
        ['> /run Add to cart', 'INFO Add to cart: 2 in cart'],
        'violet',
      ),
    ],
  },

  recordings: {
    slug: 'recordings',
    eyebrow: 'Session replay',
    headline: 'Record once, replay anywhere with a note',
    summary: 'Record a bug, or upload the latest logs from the phone, and replay console, network, routes and system in the panel.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=recording&autoplay=1',
    studioLabel: 'Try Recording live',
    frames: [
      f(
        'Start recording',
        'Pressing Record marks the start timestamp on the device and turns the floating LS button ring red so the tester sees it recording.',
        'right',
        'Press Record',
        'Phone',
        '● REC',
        ['LS bubble shows red ring', 'Buffering all events…'],
        '/record start',
        'left',
        'Panel Toolbar',
        '00:01',
        ['● Recording timer active', 'Save · Cancel buttons shown'],
        'red',
      ),
      f(
        'Reproduce the bug',
        'Every tap, API call, route transition, and crash during reproduction is tagged cleanly into the active recording session.',
        'left',
        'Reproduce issue',
        'Phone Actions',
        'Captured',
        ['+ Add Hoodie to cart', 'POST /posts → 201', 'StateError: Payment sheet'],
        'event stream',
        'right',
        'Recording Buffer',
        'Growing',
        ['Console + Network + Routes', 'System snapshot included'],
        'violet',
      ),
      f(
        'Save with note & replay',
        'Write a short bug note and save. Anyone on the team can open it later under Recordings even when the phone is offline.',
        'bridge',
        'Save & upload',
        'Save Dialog',
        'Note added',
        ['"Checkout fails on Safari"', 'Uploaded to server storage'],
        'fileId: local.a4f…',
        'right',
        'Recordings Viewer',
        'Replayable',
        ['Full offline timeline', 'Inspect network & stacks'],
        'emerald',
      ),
      f(
        'Or upload from the phone',
        'Nothing has to be started before the bug. Tap the LS button, then Upload logs, edit the title, write a note and tap Upload. No cable and no open panel.',
        'left',
        'Upload logs',
        'Phone',
        'LS button',
        ['Upload logs → Title, Note', 'Upload'],
        'title + note',
        'right',
        'Recordings',
        'Listed',
        ['Title and note shown', 'Open it any time later'],
        'cyan',
      ),
      f(
        'Replay step by step',
        'Open the upload under Recordings and press Play to follow it on the flow map. Sync to step shows only the logs and requests up to that step. The phone can be off.',
        'right',
        'Press Play',
        'Playback bar',
        '0.5× to 4×',
        ['Play · Previous step · Next step', 'Sync to step'],
        'one step at a time',
        'right',
        'Flow Map (Routes)',
        'Replaying',
        ['Current screen highlighted', 'Needs server 1.4.0 or newer'],
        'violet',
      ),
    ],
  },

  customization: {
    slug: 'customization',
    eyebrow: 'UI & theming',
    headline: 'Make the on-device viewer match your brand',
    summary: 'Customize theme presets, colors, floating button label, RTL/i18n strings, and extra tabs.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=viewer&autoplay=1',
    studioLabel: 'Preview viewer live',
    frames: [
      f(
        'Theme & accent tokens',
        'Choose dark, light, or follow your app ThemeData automatically — plus custom accent color, corner radius, and font family.',
        'left',
        'Apply theme',
        'LogSpyTheme',
        'Code / Server',
        ['followAppTheme: true', 'or LogSpyTheme.dark(', '  accent: brand)'],
        'theme tokens',
        'right',
        'On-Device Viewer',
        'Restyled',
        ['Matches host app palette', 'Accessible contrast kept'],
        'violet',
      ),
      f(
        'Button & menu options',
        'Swap the "LS" label for an icon, change initial corner alignment, hide menu items, or open with a two-finger long-press.',
        'bridge',
        'Tune trigger',
        'LogSpyUi',
        'Config',
        ['button: LogSpyButton(', "  label: 'DBG', idleOpacity: 0.65),", 'openWithTwoFingerHold: true'],
        'UI update',
        'right',
        'Phone Overlay',
        'Updated',
        ['Subtle idle opacity', 'Custom label rendered'],
        'cyan',
      ),
      f(
        'Strings & RTL support',
        'Override any label or term and switch text direction between auto, ltr, and rtl for localized teams.',
        'right',
        'Localized',
        'LogSpyStrings',
        'i18n',
        ['textDirection: TextDirection.rtl', "terms: {'Console': '…'}"],
        'locale map',
        'both',
        'Localized Viewer',
        'RTL ready',
        ['Mirrored layout & spacing', 'Custom terminology applied'],
        'emerald',
      ),
    ],
  },

  'admin-panel': {
    slug: 'admin-panel',
    eyebrow: 'Central policy control',
    headline: 'Update capture & redaction rules with no rebuild',
    summary: 'Edit global or per-project settings in the panel, track history, and roll back in one click.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=admin-lab&autoplay=1',
    studioLabel: 'Open Settings & Lab',
    frames: [
      f(
        'Edit remote policy',
        'Open Settings → Privacy or Capture to add secret header and field names, built-in patterns, or ignored URLs for all devices or one project.',
        'left',
        'Edit draft rule',
        'Panel Settings',
        'Draft',
        ['privacy.headers += "x-api-key"', 'capture.ignoreUrls += "/health"', 'project: "shop-ios"'],
        'validate schema',
        'right',
        'Policy Engine',
        'v2 ready',
        ['Checked against code limits', 'Diff computed automatically'],
        'violet',
      ),
      f(
        'Publish & live push',
        'Saving publishes a versioned snapshot to the server and pushes the merged rules straight to connected devices over WebSocket.',
        'bridge',
        'Push v2 live',
        'Server History',
        'Version 2',
        ['Saved v2 · "Hide x-api-key"', 'Timestamp + changed keys'],
        'settings push',
        'right',
        'Connected Fleet',
        'Applied',
        ['iPhone demo → v2 active', 'Android demo → v2 active'],
        'emerald',
      ),
      f(
        'Instant rollback',
        'Need to revert a rule? Pick any earlier version in History to restore it immediately across the fleet without shipping an app update.',
        'right',
        'Roll back',
        'History Drawer',
        'Newest 25',
        ['v2  Hide x-api-key  [Restore]', 'v1  Initial defaults'],
        'restore v1',
        'left',
        'Devices',
        'Reverted',
        ['All devices updated to v1', 'Audit trail preserved'],
        'amber',
      ),
    ],
  },

  reports: {
    slug: 'reports',
    eyebrow: 'Issue tracking & releases',
    headline: 'Errors, releases, tags & Sentry DSN compatibility',
    summary: 'Structured search, saved views, issue merging, version-aware resolution, spike alerts, auto-screenshots, and Light/Dark themes — self-hosted on SQLite.',
    studioHref: '../panel/#/issues',
    studioLabel: 'Open Issues panel',
    frames: [
      f(
        'Device or Sentry SDK sends report',
        'LOGSPY apps send scrubbed errors, failed requests, tags, and optional screenshots. Existing apps can also point any official Sentry SDK DSN directly at /api/:project/envelope/.',
        'left',
        'Emit scrubbed report',
        'Flutter / Sentry SDK',
        '1.3.0+ or Sentry DSN',
        ['StateError: Payment sheet failed', 'Tags: env=production, feature=checkout', 'Secrets redacted on device'],
        'POST /reports | /envelope/',
        'right',
        'Server Ingest',
        'Stored',
        ['Event saved in SQLite', 'Source-map symbolication applied'],
        'red',
      ),
      f(
        'Grouped into issues & releases',
        'Repeats collapse into Issues with In-App/Full stack inspection, vertical breadcrumbs, tags, and Release health sparklines.',
        'bridge',
        'Fingerprint & aggregate',
        'Grouping Engine',
        'Automatic',
        ['stack fingerprint match', '14 events · 6 devices · tag:env:prod', 'Release 2.4.1 spike alert'],
        'issue & release updated',
        'right',
        'Overview, Issues & Releases',
        'Triaged',
        ['Search: is:regressed os:iOS', 'Merge duplicate issues', 'Threshold webhook fired'],
        'violet',
      ),
      f(
        'Inspect, watch live & resolve in version',
        'Jump straight from an issue to a connected live device, capture a screenshot, add notes, or Resolve in the current version so old builds never reopen it.',
        'right',
        'Resolve or inspect',
        'Connected Device',
        'Live link',
        ['Open DevTools from issue', 'Resolve in 2.4.1'],
        'resolvedVersion: 2.4.1',
        'left',
        'Issues Panel (⌘K)',
        'Actioned',
        ['✓ Resolved in 2.4.1', 'Light, System & Dark themes'],
        'emerald',
      ),
    ],
  },

  lab: {
    slug: 'lab',
    eyebrow: 'Risk-free simulator',
    headline: 'Test draft redaction & limits before publishing',
    summary: 'LOGSPY Lab runs the exact same policy engine against sample payloads without needing a phone.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=admin-lab&autoplay=1',
    studioLabel: 'Open LOGSPY Lab',
    frames: [
      f(
        'Tweak draft rules',
        'Adjust headers, patterns (JWT, cards, phones), or maxBodyBytes inside Lab while keeping live devices untouched.',
        'left',
        'Draft tweak',
        'Lab Quick Tweaks',
        'Sandbox',
        ['☑ pattern: jwt', '☑ pattern: card', 'maxBodyBytes: 2048'],
        'run simulator',
        'right',
        'KPI Preview',
        'Live diff',
        ['Redactions: 7', 'Cut payloads: 2', 'Bytes saved: 18.4 KB'],
        'cyan',
      ),
      f(
        'Compare before / after',
        'Inspect each scenario side-by-side to see exactly what gets redacted, truncated, or dropped before saving.',
        'bridge',
        'Inspect diff',
        'Raw Input',
        'Unfiltered',
        ['Authorization: Bearer eyJ…', 'card: "4111-1111-1111-1111"'],
        'scrubbed output',
        'right',
        'Simulated Frame',
        'Safe',
        ['Authorization: <redacted>', 'card: "<redacted>"'],
        'emerald',
      ),
      f(
        'Try on one device',
        'When the draft looks right, push it to a single device first or carry the draft directly into Settings to publish.',
        'right',
        'Promote draft',
        'Lab Actions',
        'Safe rollout',
        ['[Try on 1 device]', '[Open in Settings]'],
        'carry draft',
        'both',
        'Production Fleet',
        'Protected',
        ['Nothing saved until you say so', 'CI-checkable rules'],
        'violet',
      ),
    ],
  },

  cli: {
    slug: 'cli',
    eyebrow: 'Terminal automation',
    headline: 'Read, follow & record devices from your shell',
    summary: 'Perfect for CI pipelines, QA scripts, and developers who live in the terminal.',
    studioHref: '../play.html?device=iphone&tour=1&mode=general',
    studioLabel: 'Open live Studio',
    frames: [
      f(
        'List connected devices',
        'logspy devices queries your server and prints every active device with ID, OS, user name, and tracking state.',
        'left',
        'Run command',
        'Terminal',
        'logspy_cli',
        ['$ logspy devices', 'a8f2  iPhone demo   iOS 18.5  ●', 'c91d  Android demo  And 15    ○'],
        'GET /room/list',
        'right',
        'Server',
        'JSON / table',
        ['2 devices online', '1 tracking ON, 1 OFF'],
        'cyan',
      ),
      f(
        'Follow live logs',
        'Follow the console lines of a device in your terminal, by level or text. Add --json to pipe them to other tools.',
        'bridge',
        'Stream logs',
        'Terminal',
        'Live',
        ['$ logspy logs a8f2 --follow \\', '    --level error', 'ERR StateError: Payment sheet'],
        'WS stream',
        'both',
        'Phone Device',
        'Connected',
        ['Real-time events pushed', 'No browser required'],
        'violet',
      ),
      f(
        'Record & save report',
        'Script a whole recording: start it, wait for an error, upload it with a note, and write a Markdown bug report.',
        'right',
        'Export report',
        'CLI Script',
        'Automated',
        ['$ logspy record save a8f2 \\', '    --note "Nightly smoke"', '$ logspy report a8f2 -o bug.md'],
        'upload',
        'right',
        'Artifact',
        'Saved',
        ['bug.md written', 'Recording opens in the panel'],
        'emerald',
      ),
    ],
  },

  agents: {
    slug: 'agents',
    eyebrow: 'AI debugging loop',
    headline: 'Let Claude Code, Codex or Cursor diagnose bugs',
    summary: 'Agents read the live console, network, and routes through MCP to find the cause of a bug.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=errors&autoplay=1',
    studioLabel: 'Try Errors live',
    frames: [
      f(
        'Agent finds the device',
        'Given a user report, the agent calls list_devices and picks the matching device by name, app, or OS.',
        'left',
        'Query devices',
        'AI Agent',
        'MCP Client',
        ['Tool: list_devices()', 'Found: "Sara · iPhone demo"'],
        'JSON-RPC',
        'right',
        'logspy_mcp',
        'Read-only',
        ['Checks server room list', 'Returns live device metadata'],
        'cyan',
      ),
      f(
        'Correlate errors & APIs',
        'The agent pulls recent Console stacks, failing HTTP requests, and the Routes timeline leading up to the crash.',
        'bridge',
        'Correlate signals',
        'AI Agent',
        'Reasoning',
        ['read_errors()', 'read_network(failed_only: true)', 'read_routes()'],
        'safe redacted data',
        'both',
        'Device Session',
        'Redacted',
        ['Stack: shop_tab.dart:220', 'Route: / → /product', 'Secrets stay hidden'],
        'violet',
      ),
      f(
        'Write root-cause report',
        'With exact file/line context and sanitized request details, the agent summarizes the fix or saves a recording.',
        'right',
        'Report ready',
        'Agent Output',
        'Grounded',
        ['Cause: Payment sheet init failed', 'File: shop_tab.dart:220', 'Suggested fix ready'],
        'markdown summary',
        'right',
        'Team / PR',
        'Verified',
        ['Based on real logs', 'Check it before you merge'],
        'emerald',
      ),
    ],
  },

  mcp: {
    slug: 'mcp',
    eyebrow: 'Model Context Protocol',
    headline: 'How logspy_mcp exposes safe agent tools',
    summary: 'Read-only by default — control tools (tracking, recording, actions) are explicitly opt-in.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=actions&autoplay=1',
    studioLabel: 'Try Actions live',
    frames: [
      f(
        'Read tools (default)',
        'Out of the box, MCP exposes read-only tools for inspecting devices, console logs, network traffic, routes, storage, and recordings.',
        'left',
        'Default safe',
        'MCP Tool Call',
        'Read-only',
        ['list_devices', 'read_console · read_errors', 'read_network · read_routes', 'read_system'],
        'allow ✓',
        'right',
        'Permission Gate',
        'Safe mode',
        ['Allowed without extra flags', 'Redaction enforced on device'],
        'emerald',
      ),
      f(
        'Control tools (opt-in)',
        'Mutating tools like set_tracking, start/save recording, or run_action are not offered unless you start the server with --allow-control.',
        'bridge',
        'Guard check',
        'MCP Tool Call',
        'Opt-in',
        ['run_action("Clear cart")', 'save_recording(note: "…")'],
        '--allow-control',
        'right',
        'Permission Gate',
        'Protected',
        ['Not offered by default', 'Allowed when explicitly opted in'],
        'amber',
      ),
      f(
        'Structured JSON reply',
        'Every tool returns compact, token-friendly structured data ready for LLMs to reason about accurately.',
        'right',
        'Compact payload',
        'logspy_mcp',
        'Server',
        ['Trimmed bodies & stacks', 'Consistent timestamps'],
        'MCP response',
        'left',
        'AI Agent',
        'Next action',
        ['Pinpoints failing endpoint', 'Writes minimal patch'],
        'cyan',
      ),
    ],
  },

  server: {
    slug: 'server',
    eyebrow: 'Self-hosted architecture',
    headline: 'Go backend + React panel you own completely',
    summary: 'No cloud, no analytics, no third-party data retention — deploy one container anywhere.',
    studioHref: '../fleet.html?tour=1',
    studioLabel: 'Open Fleet Wall',
    frames: [
      f(
        'Room relay engine',
        'The Go backend manages WebSocket rooms, heartbeat expiration, authentication, and REST endpoints for devices and browsers.',
        'bridge',
        'Relay frames',
        'Flutter Apps',
        'SDK Clients',
        ['Device 1 (iPhone)', 'Device 2 (Android)', 'Device N (Web/Desktop)'],
        'WebSocket',
        'right',
        'Go Backend',
        ':6752',
        ['Room registry & heartbeats', 'Broadcast & unicast routing', 'Zero external telemetry'],
        'violet',
      ),
      f(
        'React web panel',
        'The web panel joins the same room to display live Console, Network, Routes, Storage, System, Settings, and Lab views.',
        'right',
        'Live UI',
        'Go Backend',
        'API + WS',
        ['/api/v1/ws/room/join', '/api/v1/log/list', '/api/v1/settings'],
        'stream + REST',
        'right',
        'React Panel',
        'Browser',
        ['Devices Wall · DevTools', 'Recordings · Settings · Lab'],
        'cyan',
      ),
      f(
        'Persistent storage',
        'Uploaded recordings and versioned remote settings stay on your own disk or object store inside your infrastructure.',
        'left',
        'Your data only',
        'Server Storage',
        'Self-hosted',
        ['Recordings archive', 'Settings history (newest 25)'],
        'private network',
        'both',
        'Security',
        'Owned',
        ['No vendor lock-in', 'Full auditability'],
        'emerald',
      ),
    ],
  },

  'settings-reference': {
    slug: 'settings-reference',
    eyebrow: 'Merge precedence',
    headline: 'How app limits, global policy & project overrides merge',
    summary: 'The panel can tighten what your app code allows, never loosen it.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=admin-lab&autoplay=1',
    studioLabel: 'Explore Settings live',
    frames: [
      f(
        'Layer 1: App code ceiling',
        'What your Flutter app sets in LogSpyConfig defines the hard outer boundary compiled into the binary.',
        'left',
        'Hard ceiling',
        'App Binary',
        'LogSpyConfig',
        ['maxBodyBytes: 1048576', 'capture.storage: true', 'headers: ["authorization"]'],
        'ceiling',
        'right',
        'Merger',
        'Base',
        ['Cannot be loosened remotely', 'Safe even offline'],
        'amber',
      ),
      f(
        'Layer 2 & 3: Global + Project',
        'Global settings go to every app. The settings of a project replace them for that app. Limits set in the app code always stay.',
        'bridge',
        'App limit wins',
        'Server Policies',
        'Global + Project',
        ['Global:  maxBodyBytes: 65536', 'Project: + "x-tenant-token"'],
        'app limit wins',
        'right',
        'Effective Config',
        'Merged',
        ['maxBodyBytes: 65536 (tighter)', 'headers: auth + x-tenant-token', 'storage: true'],
        'violet',
      ),
      f(
        'Schema validation',
        'Every key is validated against settings-schema.json so invalid ranges or types are rejected with exact field errors.',
        'right',
        'Validated',
        'Schema Engine',
        'Strict',
        ['Type & range checked', 'CLI + API + UI identical'],
        '200 OK',
        'left',
        'Devices',
        'Synced',
        ['Bad values never saved', 'Same rules everywhere'],
        'emerald',
      ),
    ],
  },

  security: {
    slug: 'security',
    eyebrow: 'Privacy first',
    headline: 'How secrets are scrubbed BEFORE leaving the device',
    summary: 'Secret headers, field names, JWTs, cards, and URL passwords are replaced on the device. No rule finds every secret, so test yours in LOGSPY Lab.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=network&autoplay=1',
    studioLabel: 'See redaction live',
    frames: [
      f(
        'Raw sensitive payload',
        'Your app attaches a real Authorization bearer token, password field, or card number during a request or log.',
        'left',
        'Raw data on phone',
        'In-Memory Request',
        'Sensitive',
        ['Authorization: Bearer eyJhbG…', '{"password":"hunter2",', ' "card":"4111-1111-1111-1111"}'],
        'enters scrubber',
        'right',
        'Network Wire',
        'Protected',
        ['Waiting for sanitization…', 'Rules run before sending'],
        'red',
      ),
      f(
        'On-device redaction pass',
        'Header names, field names, and built-in patterns replace the secrets they find, on the phone.',
        'bridge',
        'Scrub locally',
        'Redaction Engine',
        'On device',
        ['✓ header: authorization', '✓ key: password', '✓ pattern: jwt, card'],
        '<redacted>',
        'right',
        'Sanitized Frame',
        'Safe',
        ['Authorization: <redacted>', '{"password":"<redacted>",', ' "card":"<redacted>"}'],
        'amber',
      ),
      f(
        'Safe storage & sharing',
        'What arrives in the panel, recordings, CLI, and AI agents has already passed these rules. Look over a log once before you share it outside the team.',
        'right',
        'Already redacted',
        'On-Device',
        'Verified',
        ['Original request unaffected', 'App auth still works 201 OK'],
        'clean frame',
        'right',
        'Panel / MCP / Files',
        'Clean',
        ['cURL has <redacted> token', 'Same data for every tool'],
        'emerald',
      ),
    ],
  },

  troubleshooting: {
    slug: 'troubleshooting',
    eyebrow: 'Fast diagnostics',
    headline: 'How logspy:doctor pinpoints setup issues',
    summary: 'One command checks the server, your platform files, and your package versions.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=system&autoplay=1',
    studioLabel: 'Check System tab',
    frames: [
      f(
        'Check the build flags first',
        'doctor cannot see the flags of a running app, so check them yourself: LogSpy.isEnabled is true, and the floating button shows.',
        'left',
        'Inspect flags',
        'flutter run',
        'You check',
        ['--dart-define=LOGSPY_ENABLED=true', '--dart-define=LOGSPY_SERVER=host:6752'],
        'full restart',
        'right',
        'Diagnosis',
        'Pass',
        ['SDK will activate at boot', 'No silent disabled state'],
        'cyan',
      ),
      f(
        'Probe server & WS',
        'Checks from your machine that the LOGSPY server answers.',
        'bridge',
        'Ping server',
        'logspy:doctor',
        'Server',
        ['$ dart run logspy:doctor', '    --server 192.168.1.20:6752'],
        '/api/v1/room/list',
        'right',
        'Server Health',
        'Reachable',
        ['✓ Server answers', 'A failure prints the fix'],
        'violet',
      ),
      f(
        'Verify platform hooks',
        'Checks AndroidManifest, iOS Info.plist, and the macOS entitlements for what LOGSPY needs.',
        'right',
        'All green',
        'Platform Audit',
        'Platform files',
        ['Android ✓', 'iOS ✓', 'macOS ✓'],
        'doctor summary',
        'right',
        'Result',
        'Ready',
        ['0 errors · ready to debug', 'Tips printed for any warning'],
        'emerald',
      ),
    ],
  },

  protocol: {
    slug: 'protocol',
    eyebrow: 'Wire protocol',
    headline: 'WebSocket room handshake & message shapes',
    summary: 'The SDK and the panel exchange the same JSON messages in a room.',
    studioHref: '../play.html?device=iphone&tour=1&mode=all&step=console&autoplay=1',
    studioLabel: 'Watch live stream',
    frames: [
      f(
        'Join room & handshake',
        'The device opens /api/v1/ws/room/join?userId=Client&forceCreate=true and receives a connect frame with its assigned address.',
        'bridge',
        'WS upgrade',
        'SDK Client',
        'userId=Client',
        ['WS /api/v1/ws/room/join', '  ?address=uuid.local', '  &forceCreate=true'],
        'connect + join',
        'right',
        'Room Engine',
        'Active',
        ['{ type: "connect",', '  content: { selfConnection } }', '{ type: "join", ... }'],
        'cyan',
      ),
      f(
        'Broadcast telemetry',
        'Console, network, route, and system events are broadcast to all Debugger connections joined to the room.',
        'left',
        'Emit frame',
        'SDK Client',
        'broadcast',
        ['{ type: "broadcast",', '  content: { data: {', '    role: "client",', '    type: "console" } } }'],
        'JSON envelope',
        'right',
        'Panel Debugger',
        'Rendered',
        ['Receives structured atoms', 'Appends live in Console'],
        'violet',
      ),
      f(
        'Unicast remote command',
        'Commands like /tracking off, /record start, or /run <action> are unicast directly to one device connection.',
        'right',
        'Unicast cmd',
        'SDK Client',
        'Executes',
        ['Runs command handler', 'Replies console info line'],
        'type: "message"',
        'left',
        'Panel Debugger',
        'userId=Debugger',
        ['{ type: "message", to: dev,', '  content: { data: {', '    type: "debug",', '    data: "/run Add to cart" }}}'],
        'emerald',
      ),
    ],
  },

  versioning: {
    slug: 'versioning',
    eyebrow: 'Monorepo hygiene',
    headline: 'Keep every workspace package in lockstep',
    summary: 'Never edit pubspec versions by hand — tool/version.dart updates and verifies them atomically.',
    studioHref: '../play.html?device=iphone&tour=1&mode=general',
    studioLabel: 'Open Studio',
    frames: [
      f(
        'Set single version',
        'One command updates version: across all Flutter/Dart packages and regenerates the SDK version constant together.',
        'left',
        'Run version tool',
        'Terminal',
        'tool/version.dart',
        ['$ dart run tool/version.dart set 1.5.2', 'Set every Dart package to 1.5.2.', 'Review the changelogs.'],
        'atomic bump',
        'right',
        'Workspace',
        '1.5.2',
        ['All 15 packages match', 'version.dart constant synced'],
        'violet',
      ),
      f(
        'Verify with Melos',
        'melos run version:check fails CI immediately if any pubspec or generated constant drifts apart.',
        'bridge',
        'Check parity',
        'CI Pipeline',
        'Guard',
        ['$ dart run melos run version:check', 'All Dart packages are on 1.5.2.'],
        '0 drift',
        'right',
        'Status',
        'PASS',
        ['✓ Versions aligned (1.5.2)', 'Safe to tag & publish'],
        'emerald',
      ),
    ],
  },

  migration: {
    slug: 'migration',
    eyebrow: 'Upgrade path',
    headline: 'Moving cleanly to the latest LOGSPY API',
    summary: 'Compare old setup patterns with the streamlined LogSpy.run & LogSpyConfig API.',
    studioHref: '../play.html?device=iphone&tour=1&mode=general',
    studioLabel: 'Open Studio',
    frames: [
      f(
        'Replace legacy init',
        'Switch manual zone wrapping to LogSpy.run(...) so Flutter errors, async exceptions, and third-party handlers chain automatically.',
        'left',
        'Upgrade main()',
        'Before',
        'Legacy',
        ['// Manual zone + init', 'runZonedGuarded(() async {', '  await oldInit();', '}, onError);'],
        'simplify',
        'right',
        'After',
        'Current',
        ['void main() => LogSpy.run(', '  () => runApp(const MyApp()),', '  config: const LogSpyConfig(),', ');'],
        'cyan',
      ),
      f(
        'Verify with analyzer & tests',
        'Run melos analyze and flutter test at the workspace root to see what still needs a change.',
        'right',
        'Verify clean',
        'Terminal',
        'Checks',
        ['$ dart run melos run analyze', '$ dart run melos run test:flutter'],
        'verify',
        'right',
        'Result',
        'Green',
        ['✓ 0 analyzer issues', '✓ All tests passing'],
        'emerald',
      ),
    ],
  },
};

const FEATURE_HEADING_LINKS: Record<string, { href: string; label: string }> = {
  console: { href: '../play.html?device=iphone&tour=1&mode=all&step=console&autoplay=1', label: 'Try Console live' },
  network: { href: '../play.html?device=iphone&tour=1&mode=all&step=network&autoplay=1', label: 'Try Network live' },
  errors: { href: '../play.html?device=iphone&tour=1&mode=all&step=errors&autoplay=1', label: 'Try Errors live' },
  screens: { href: '../play.html?device=iphone&tour=1&mode=all&step=routes&autoplay=1', label: 'Try Routes live' },
  'storage-and-system': { href: '../play.html?device=iphone&tour=1&mode=all&step=storage&autoplay=1', label: 'Try Storage live' },
  'all-devices-in-one-list': { href: '../fleet.html?tour=1', label: 'Open Fleet Wall' },
  'tracking-on-demand': { href: '../play.html?device=iphone&tour=1&mode=all&step=remote-control&autoplay=1', label: 'Try Tracking live' },
  recordings: { href: '../play.html?device=iphone&tour=1&mode=all&step=recording&autoplay=1', label: 'Try Recording live' },
  actions: { href: '../play.html?device=iphone&tour=1&mode=all&step=actions&autoplay=1', label: 'Try Actions live' },
  viewer: { href: '../play.html?device=iphone&tour=1&mode=all&step=viewer&autoplay=1', label: 'Open real LS viewer' },
  'your-own-look': { href: '../play.html?device=iphone&tour=1&mode=all&step=viewer&autoplay=1', label: 'Preview viewer' },
  'settings-page': { href: '../play.html?device=iphone&tour=1&mode=all&step=admin-lab&autoplay=1', label: 'Open Settings live' },
  'logspy-lab': { href: '../play.html?device=iphone&tour=1&mode=all&step=admin-lab&autoplay=1', label: 'Open Lab live' },
};

function escapeHtml(text: string): string {
  return text
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

function cursorCoords(focus: DocDemoFrame['focus']): { left: string; top: string } {
  if (focus === 'left') return { left: '18%', top: '82%' };
  if (focus === 'bridge') return { left: '50%', top: '76%' };
  return { left: '78%', top: '82%' };
}

/**
 * Mounts an interactive animated step-by-step demo widget inside `container`.
 * Returns a cleanup callback that stops any active autoplay timer.
 */
export function mountDocsDemo(container: HTMLElement, slug: string): () => void {
  const spec = DOC_DEMOS[slug];
  if (!spec || spec.frames.length === 0) {
    container.innerHTML = '';
    return () => {};
  }

  let index = 0;
  let playing = false;
  let timer = 0;

  const stop = () => {
    playing = false;
    if (timer) {
      window.clearInterval(timer);
      timer = 0;
    }
    const playBtn = container.querySelector<HTMLButtonElement>('[data-demo-play]');
    if (playBtn) {
      playBtn.setAttribute('aria-pressed', 'false');
      playBtn.textContent = 'Play walkthrough';
    }
    container.querySelector('.docs-demo-card')?.removeAttribute('data-playing');
  };

  const renderFrame = () => {
    const frame = spec.frames[index];
    const tone = frame.tone ?? 'violet';
    const card = container.querySelector<HTMLElement>('.docs-demo-card');
    if (!card) return;
    card.dataset.tone = tone;
    card.dataset.focus = frame.focus;

    const leftPane = card.querySelector<HTMLElement>('[data-slot="left"]')!;
    leftPane.innerHTML = `
      <div class="docs-demo-pane-head"><span>${escapeHtml(frame.leftTitle)}</span><span class="docs-demo-badge">${escapeHtml(frame.leftBadge)}</span></div>
      <pre class="docs-demo-code">${frame.leftLines.map((l) => `<div>${escapeHtml(l)}</div>`).join('')}</pre>
    `;
    leftPane.classList.toggle('is-focused', frame.focus === 'left');

    const arrow = frame.bridgeDir === 'right' ? '→' : frame.bridgeDir === 'left' ? '←' : '⇄';
    const bridge = card.querySelector<HTMLElement>('[data-slot="bridge"]')!;
    bridge.innerHTML = `
      <span class="docs-demo-wire"></span>
      <span class="docs-demo-packet" data-dir="${frame.bridgeDir}">${escapeHtml(frame.bridgePacket)} <strong>${arrow}</strong></span>
    `;
    bridge.classList.toggle('is-focused', frame.focus === 'bridge');

    const rightPane = card.querySelector<HTMLElement>('[data-slot="right"]')!;
    rightPane.innerHTML = `
      <div class="docs-demo-pane-head"><span>${escapeHtml(frame.rightTitle)}</span><span class="docs-demo-badge">${escapeHtml(frame.rightBadge)}</span></div>
      <pre class="docs-demo-code">${frame.rightLines.map((l) => `<div>${escapeHtml(l)}</div>`).join('')}</pre>
    `;
    rightPane.classList.toggle('is-focused', frame.focus === 'right');

    const cursor = card.querySelector<HTMLElement>('.docs-demo-cursor')!;
    const pos = cursorCoords(frame.focus);
    cursor.style.left = pos.left;
    cursor.style.top = pos.top;
    cursor.querySelector('span')!.textContent = frame.cursorLabel;

    card.querySelector('[data-slot="explain"]')!.innerHTML = `
      <span class="docs-demo-step-tag">Step ${index + 1}/${spec.frames.length} · What happened</span>
      <span>${escapeHtml(frame.whatHappened)}</span>
    `;

    card.querySelectorAll<HTMLButtonElement>('[data-demo-step]').forEach((btn, i) => {
      btn.setAttribute('aria-selected', String(i === index));
      btn.classList.toggle('is-active', i === index);
    });

    const fill = card.querySelector<HTMLElement>('.docs-demo-progress-fill')!;
    fill.style.transform = `scaleX(${((index + 1) / spec.frames.length).toFixed(3)})`;
  };

  container.innerHTML = `
    <section class="docs-demo-card" data-tone="violet" aria-label="${escapeHtml(spec.headline)} interactive demo">
      <div class="docs-demo-head">
        <div class="min-w-0">
          <p class="eyebrow m-0">${escapeHtml(spec.eyebrow)}</p>
          <h2 class="docs-demo-title">${escapeHtml(spec.headline)}</h2>
          <p class="docs-demo-summary">${escapeHtml(spec.summary)}</p>
        </div>
        <div class="docs-demo-controls">
          <button type="button" class="docs-demo-btn is-play" data-demo-play aria-pressed="false">Play walkthrough</button>
          <button type="button" class="docs-demo-btn" data-demo-prev aria-label="Previous step">←</button>
          <button type="button" class="docs-demo-btn" data-demo-next aria-label="Next step">→</button>
          <a class="docs-demo-btn is-studio" href="${spec.studioHref}">${escapeHtml(spec.studioLabel)} ↗</a>
        </div>
      </div>

      <div class="docs-demo-progress" aria-hidden="true"><span class="docs-demo-progress-fill"></span></div>

      <div class="docs-demo-stage">
        <div class="docs-demo-pane" data-slot="left"></div>
        <div class="docs-demo-bridge" data-slot="bridge"></div>
        <div class="docs-demo-pane" data-slot="right"></div>
        <div class="docs-demo-cursor" aria-hidden="true">
          <svg width="20" height="20" viewBox="0 0 28 28" fill="none">
            <path d="M5.5 3.5L22.5 12.2L14.3 14.5L11.2 22.8L5.5 3.5Z" fill="#8b5cf6" stroke="#fff" stroke-width="2.2" stroke-linejoin="round"/>
          </svg>
          <span></span>
        </div>
      </div>

      <div class="docs-demo-explain" data-slot="explain" role="status" aria-live="polite"></div>

      <div class="docs-demo-steps" role="tablist" aria-label="Demo steps">
        ${spec.frames
          .map(
            (frame, i) =>
              `<button type="button" role="tab" class="docs-demo-step-pill" data-demo-step="${i}" aria-selected="${i === 0}">${i + 1}. ${escapeHtml(frame.title)}</button>`,
          )
          .join('')}
      </div>
    </section>
  `;

  const start = () => {
    playing = true;
    const playBtn = container.querySelector<HTMLButtonElement>('[data-demo-play]');
    if (playBtn) {
      playBtn.setAttribute('aria-pressed', 'true');
      playBtn.textContent = 'Pause';
    }
    container.querySelector('.docs-demo-card')?.setAttribute('data-playing', 'true');
    timer = window.setInterval(() => {
      index = (index + 1) % spec.frames.length;
      renderFrame();
    }, 2600);
  };

  container.querySelector<HTMLButtonElement>('[data-demo-play]')?.addEventListener('click', () => {
    if (playing) stop();
    else start();
  });
  container.querySelector<HTMLButtonElement>('[data-demo-prev]')?.addEventListener('click', () => {
    stop();
    index = (index - 1 + spec.frames.length) % spec.frames.length;
    renderFrame();
  });
  container.querySelector<HTMLButtonElement>('[data-demo-next]')?.addEventListener('click', () => {
    stop();
    index = (index + 1) % spec.frames.length;
    renderFrame();
  });
  container.querySelector('.docs-demo-steps')?.addEventListener('click', (e) => {
    const btn = (e.target as HTMLElement).closest<HTMLButtonElement>('[data-demo-step]');
    if (!btn) return;
    stop();
    index = Number(btn.dataset.demoStep);
    renderFrame();
  });

  renderFrame();
  return stop;
}

/**
 * Adds inline "Try live ↗" pills beside matching feature headings so users can
 * jump directly from documentation into the real interactive Studio demo.
 */
export function enhanceFeatureSections(articleEl: HTMLElement, slug: string): void {
  if (slug !== 'features') return;
  articleEl.querySelectorAll<HTMLHeadingElement>('h3[id]').forEach((h3) => {
    const match = FEATURE_HEADING_LINKS[h3.id];
    if (!match || h3.querySelector('.docs-try-live-pill')) return;
    const link = document.createElement('a');
    link.className = 'docs-try-live-pill';
    link.href = match.href;
    link.textContent = `▶ ${match.label} ↗`;
    h3.append(' ', link);
  });
}
