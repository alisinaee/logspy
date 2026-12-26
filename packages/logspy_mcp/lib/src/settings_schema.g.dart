// GENERATED CODE — DO NOT EDIT BY HAND.
// Written by tool/gen_settings.dart from tool/settings_schema.json.
// ignore_for_file: lines_longer_than_80_chars

/// Version of the remote settings schema.
const int logspySettingsSchemaVersion = 1;

/// Base URL of the settings reference on the docs website.
const String logspySettingsDocsBaseUrl =
    'https://alisinaee.github.io/logspy/docs/#settings-reference';

/// Metadata for one group of remote settings.
class LogSpySettingGroupMeta {
  /// Creates group metadata.
  const LogSpySettingGroupMeta({
    required this.id,
    required this.title,
    required this.summary,
  });

  /// Stable group identifier.
  final String id;

  /// Human-readable group title.
  final String title;

  /// Short explanation of the group.
  final String summary;
}

/// Metadata for one remote setting.
class LogSpySettingMeta {
  /// Creates setting metadata.
  const LogSpySettingMeta({
    required this.key,
    required this.group,
    required this.label,
    required this.type,
    required this.applies,
    required this.security,
    required this.description,
    required this.docsAnchor,
    required this.cliExample,
    this.options = const [],
    this.min,
    this.max,
    this.maxItems,
    this.maxLength,
  });

  /// Dotted setting path (for example `privacy.maxBodyBytes`).
  final String key;

  /// Owning group id.
  final String group;

  /// Short display label.
  final String label;

  /// Schema value type.
  final String type;

  /// When changes take effect: `'live'` or `'next_start'`.
  final String applies;

  /// Who wins between app and panel: `'app_limit_wins'` or `'panel_decides'`.
  final String security;

  /// Plain-language description shown in GUI, CLI and docs.
  final String description;

  /// Heading anchor on `docs/settings-reference.md`.
  final String docsAnchor;

  /// Example CLI invocation.
  final String cliExample;

  /// Allowed enum values, when applicable.
  final List<String> options;

  /// Minimum numeric value, when applicable.
  final num? min;

  /// Maximum numeric value, when applicable.
  final num? max;

  /// Maximum list or map entries, when applicable.
  final int? maxItems;

  /// Maximum string length, when applicable.
  final int? maxLength;

  /// Full URL to this setting on the docs website.
  String get docsUrl => '$logspySettingsDocsBaseUrl/$docsAnchor';
}

/// Ordered remote setting groups.
const List<LogSpySettingGroupMeta> logspySettingGroups = [
  LogSpySettingGroupMeta(
    id: 'privacy',
    title: 'Privacy & Limits',
    summary:
        'Hide more secrets and keep less of large bodies. You can only hide and limit more than the app does, never less.',
  ),
  LogSpySettingGroupMeta(
    id: 'capture',
    title: 'Capture & Network',
    summary:
        'Choose what devices send, and skip noisy addresses. Anything the app\'s code switched off stays off.',
  ),
  LogSpySettingGroupMeta(
    id: 'tracking',
    title: 'Tracking & Control',
    summary:
        'When devices record, whether the last session is kept, remote control and the device clock.',
  ),
  LogSpySettingGroupMeta(
    id: 'ui',
    title: 'Floating Button & UI',
    summary:
        'The floating button, the title, the two-finger gesture, the viewer\'s tabs and the rows of the sheet.',
  ),
  LogSpySettingGroupMeta(
    id: 'theme',
    title: 'Theme & Branding',
    summary:
        'Light or dark, colours, corners and fonts of the on-device screens.',
  ),
  LogSpySettingGroupMeta(
    id: 'strings',
    title: 'Strings & Language',
    summary: 'Reading direction and the words of the on-device screens.',
  ),
  LogSpySettingGroupMeta(
    id: 'reports',
    title: 'Reports',
    summary:
        'Let devices report errors and failed requests to the server, where they are stored and listed as issues. Off until you switch it on.',
  ),
];

/// Every text of the on-device UI by its `LogSpyStrings` name, in English.
const Map<String, String> logspyStringDefaults = {
  'tryingDraft': 'Trying draft settings',
  'close': 'Close',
  'back': 'Back',
  'cancel': 'Cancel',
  'done': 'Done',
  'copy': 'Copy',
  'copyFailed': 'Could not copy. Try again.',
  'buttonLabel': '{title}, {status}, {count} errors',
  'buttonOnline': 'online',
  'buttonConnecting': 'connecting',
  'buttonOffline': 'offline',
  'buttonOff': 'off',
  'buttonOnDevice': 'on this device only',
  'buttonRecording': 'recording',
  'buttonTrackingOff': 'tracking off',
  'trackDevice': 'Track this device',
  'trackingPaused': 'The app has paused capture on this screen.',
  'trackingHint':
      'Console, network, errors and screens are captured while this is on.',
  'startRecording': 'Start recording',
  'recording': 'Recording ',
  'saveRecording': 'Save recording',
  'connectedTo': 'Connected to {server}',
  'connecting': 'Connecting…',
  'offlineRetrying': 'Offline, retrying',
  'notConnected': 'LOGSPY is not connected',
  'onDeviceOnly': 'On this device only',
  'onDeviceOnlyHint':
      'To watch it in a browser, start a LOGSPY server and set LOGSPY_SERVER.',
  'project': 'Project',
  'room': 'Room',
  'version': 'LOGSPY',
  'roomNotCreated': 'Not created yet',
  'copyDebugLink': 'Copy debug link',
  'debugLinkCopied': 'Debug link copied',
  'keepLogs': 'Keep logs on this device',
  'keepLogsHint': 'Needed for the viewer and for uploads.',
  'viewLogs': 'View logs',
  'viewErrorsOne': 'View 1 error',
  'viewErrorsMany': 'View {count} errors',
  'viewNewErrorsOne': 'View 1 new error',
  'viewNewErrorsMany': 'View {count} new errors',
  'settings': 'Settings',
  'uploadLogs': 'Upload logs',
  'uploadLogsNothing': 'Upload logs (nothing yet)',
  'actions': 'Actions',
  'actionDone': '{name}: done.',
  'actionResult': '{name}: {result}',
  'actionFailed': '{name} failed: {error}',
  'actionRunning': '{name} is still running.',
  'levelsHeading': 'Console levels to keep',
  'levelDebug': 'Debug',
  'levelLog': 'Log',
  'levelInfo': 'Info',
  'levelWarn': 'Warning',
  'levelError': 'Error',
  'kindsHeading': 'Request kinds to keep',
  'kindApi': 'API calls (JSON, text, forms)',
  'kindImage': 'Images',
  'kindMedia': 'Audio, video and fonts',
  'kindOther': 'Everything else',
  'panelStillGets': 'The web panel still gets everything while connected.',
  'recordingTitle': 'Recording',
  'titleLabel': 'Title',
  'noteLabel': 'Note',
  'noteHint': 'What should others look for?',
  'noteRequired': 'Add a note so others know what to look for.',
  'stillOnDevice': 'Your logs are still on the device. Try again.',
  'upload': 'Upload',
  'uploading': 'Uploading…',
  'uploaded': 'Uploaded {count} items',
  'uploadFailed': '{error}',
  'tabConsole': 'Console',
  'tabNetwork': 'Network',
  'tabRoutes': 'Routes',
  'tabErrors': 'Errors',
  'tabStorage': 'Storage',
  'tabSystem': 'System',
  'search': 'Search',
  'clearSearch': 'Clear search',
  'trackingOffBanner': 'Tracking is off',
  'startTracking': 'Start',
  'filterAll': 'All',
  'filterFailed': 'Failed',
  'filterPending': 'Pending',
  'newEntries': '{count} new',
  'socketOpen': 'Open',
  'socketClosed': 'Closed {code}',
  'chipDebug': 'Debug',
  'chipLog': 'Log',
  'chipInfo': 'Info',
  'chipWarn': 'Warning',
  'chipError': 'Error',
  'selectedCount': '{count} selected',
  'cancelSelection': 'Cancel selection',
  'copyAll': 'Copy all',
  'downloadTab': 'Download this tab',
  'downloadAll': 'Download all',
  'clear': 'Clear all logs',
  'logsCleared': 'All logs cleared',
  'undo': 'Undo',
  'nothingToCopy': 'Nothing to copy yet.',
  'nothingToDownload': 'Nothing to download yet.',
  'copiedTab': 'Copied {name}',
  'copiedLines': 'Copied selected lines',
  'tabFailed': 'This tab could not be shown. {error}',
  'viewerOff': 'LOGSPY is off.',
  'consoleEmpty':
      'No console lines yet. print, debugPrint and LogSpy.log output appears here.',
  'consoleNoMatch': 'Nothing matches. Clear the search or the level filter.',
  'networkEmpty':
      'No requests yet. Requests appear here as the app makes them.',
  'networkEmptyWrapped':
      'No requests yet. Here LOGSPY can only see requests made with logspy_dio, LogSpyHttpClient or LogSpyWebSocketChannel.',
  'networkNoMatch': 'No requests match. Clear the search or the filter.',
  'errorsEmpty': 'No errors yet. Crashes and error logs appear here.',
  'errorsNoMatch': 'No errors match your search.',
  'routesEmpty':
      'No page changes yet. Moves between screens appear here once the app uses the LOGSPY navigator observer.',
  'routesNoMatch': 'No page changes match your search.',
  'emptyValue': '(empty)',
  'unnamed': '(unnamed)',
  'stack': 'Stack',
  'storageOff': 'Storage reading is turned off in this app\'s LOGSPY setup.',
  'storageFailed': 'Could not read storage. {error}',
  'storageReading': 'Reading saved values…',
  'storageEmpty':
      'Nothing saved yet. Values the app keeps with SharedPreferences appear here.',
  'storageNoMatch': 'Nothing matches your search.',
  'storageHeader': 'SharedPreferences',
  'storageHeaderOne': 'SharedPreferences, {count} value',
  'storageHeaderMany': 'SharedPreferences, {count} values',
  'refresh': 'Refresh',
  'factsNotReady': 'Device facts are not ready yet.',
  'logspyMessages': 'LOGSPY messages',
  'copyMessages': 'Copy LOGSPY messages',
  'messagesCopied': 'LOGSPY messages copied',
  'noMessages': 'No messages from LOGSPY.',
  'systemNoMatch': 'Nothing on System matches your search.',
  'warning': 'Warning',
  'durationMs': '{count} ms',
  'durationSeconds': '{count} s',
  'backToRequests': 'Back to requests',
  'copyCurl': 'Copy cURL',
  'curlCopied': 'cURL copied',
  'copyRequest': 'Copy request and response',
  'requestCopied': 'Request and response copied',
  'copyBugReport': 'Copy bug report',
  'bugReportCopied': 'Bug report copied',
  'jsonTree': 'Tree',
  'jsonRaw': 'Raw',
  'searchBody': 'Search in body',
  'bodyMatches': '{count} matches',
  'general': 'General',
  'url': 'URL',
  'method': 'Method',
  'status': 'Status',
  'timeTaken': 'Time taken',
  'started': 'Started',
  'kind': 'Kind',
  'madeBy': 'Client',
  'failedAfter': 'Failed after {status}',
  'copyRequestBody': 'Copy request body',
  'copyResponseBody': 'Copy response body',
  'bodyCopied': 'Body copied',
  'showAll': 'Show all',
  'error': 'Error',
  'requestHeaders': 'Request headers',
  'requestBody': 'Request body',
  'responseHeaders': 'Response headers',
  'responseBody': 'Response body',
  'noHeaders': 'No headers captured.',
  'noRequestBody': 'No request body.',
  'noResponseBody': 'No response body.',
  'waitingForResponse': 'Waiting for the response.',
  'truncated':
      'Showing the first {count} characters. Copy the body to get all of it.',
  'bodyCut': 'First {kept} of {total}',
  'bodyCutUnknown': 'First {kept}',
  'badImage': 'This image could not be shown.',
  'downloading': 'Downloading {name}',
  'downloadFailed': 'Could not start the download.',
  'saveFailed': 'Could not save the file.',
  'savedTo': 'Saved to {path}',
  'exportFailed': 'Could not export: {error}',
  'lastRunTitle': 'Logs from the last run',
  'lastRunDetail': '{time}, {count} items',
  'lastRunUpload': 'Upload',
  'lastRunDiscard': 'Discard',
  'lastRunUploaded': 'Last run uploaded',
  'lastRunFailed': 'Could not upload: {error}',
  'downloadHar': 'Download HAR',
  'harEmpty': 'Nothing to download yet.',
  'messagesTitle': 'Messages',
  'messageSent': 'Sent',
  'messageReceived': 'Received',
  'noWebSocketMessages': 'No messages yet.',
  'messageCopied': 'Message copied',
  'reportIssue': 'Report issue',
  'reportIssueTitle': 'Title',
  'reportIssueTitleHint': 'Short summary of the problem',
  'reportIssueNote': 'Details',
  'reportIssueNoteHint': 'Steps to reproduce or extra context (optional)',
  'reportIssueSeverity': 'Severity',
  'severityLow': 'Low',
  'severityMedium': 'Medium',
  'severityHigh': 'High',
  'severityCritical': 'Critical',
  'reportIssueIncludeScreenshot': 'Attach screenshot',
  'reportIssueSend': 'Upload issue',
  'reportIssueSending': 'Uploading…',
  'reportIssueSent': 'Issue uploaded',
  'reportIssueSentWithId': 'Issue uploaded (#{id})',
  'reportIssueFailed': 'Could not upload issue: {error}',
  'reportIssueNoServer': 'Connect a LOGSPY server to upload issues.',
  'reportIssueScreenshotOff': 'Screenshots are disabled in LogSpyConfig.',
  'reportIssueTitleRequired': 'Enter a short title first.',
  'annotatePen': 'Draw',
  'annotateBox': 'Highlight',
  'annotateMask': 'Mask',
  'annotateClear': 'Clear',
  'annotateRetake': 'Retake',
};

/// All remote settings defined by the canonical schema.
const List<LogSpySettingMeta> logspySettingsCatalog = [
  LogSpySettingMeta(
    key: 'privacy.headers',
    group: 'privacy',
    label: 'Extra redacted headers',
    type: 'string_list',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Names of more request and response headers to hide. Their values are replaced on the device before anything is sent. The app\'s own list still applies. In code: LogSpyCapture.redactHeaders.',
    docsAnchor: 'setting-privacy-headers',
    cliExample:
        'logspy settings set privacy.headers=x-internal-token,x-tenant-key',
    maxItems: 100,
    maxLength: 64,
  ),
  LogSpySettingMeta(
    key: 'privacy.keys',
    group: 'privacy',
    label: 'Extra redacted field names',
    type: 'string_list',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Names of more fields to hide, in bodies, forms, stored values and URLs, at any depth. Capitals, _ and - do not matter. The app\'s own lists still apply. In code: LogSpyCapture.redactBodyKeys and redactQueryParams.',
    docsAnchor: 'setting-privacy-keys',
    cliExample: 'logspy settings set privacy.keys=iban,national_code',
    maxItems: 100,
    maxLength: 64,
  ),
  LogSpySettingMeta(
    key: 'privacy.patterns',
    group: 'privacy',
    label: 'Enforced built-in patterns',
    type: 'enum_list',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Kinds of secret text to hide wherever they appear. jwt, auth_scheme, named_value, url_userinfo and card are already hidden unless the app switched them off; choosing them here keeps them on. phone and iran_national_id are hidden only when chosen. In code: LogSpyCapture.redactPatterns.',
    docsAnchor: 'setting-privacy-patterns',
    cliExample: 'logspy settings set privacy.patterns=jwt,card,phone',
    options: [
      'jwt',
      'auth_scheme',
      'named_value',
      'url_userinfo',
      'card',
      'phone',
      'iran_national_id',
    ],
  ),
  LogSpySettingMeta(
    key: 'privacy.maxBodyBytes',
    group: 'privacy',
    label: 'Maximum body size (bytes)',
    type: 'nullable_int',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'The largest request, response or WebSocket body to keep, in bytes (0 to 2,097,152). 0 records no bodies. The lower of this and the app\'s own limit is used. Leave it empty to keep the app\'s limit. In code: LogSpyCapture.maxBodyBytes.',
    docsAnchor: 'setting-privacy-maxbodybytes',
    cliExample: 'logspy settings set privacy.maxBodyBytes=524288',
    min: 0,
    max: 2097152,
  ),
  LogSpySettingMeta(
    key: 'privacy.bodyPreviewBytes',
    group: 'privacy',
    label: 'Over-limit body preview (bytes)',
    type: 'nullable_int',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'How much of a text body over the limit is still shown, in bytes (0 to 2,097,152), after secrets are hidden. 0 shows only its size. The lower of this and the app\'s own value is used; an app that sets none shows 200 KB. In code: LogSpyCapture.bodyPreviewBytes.',
    docsAnchor: 'setting-privacy-bodypreviewbytes',
    cliExample: 'logspy settings set privacy.bodyPreviewBytes=65536',
    min: 0,
    max: 2097152,
  ),
  LogSpySettingMeta(
    key: 'privacy.urlLimits',
    group: 'privacy',
    label: 'Per-URL body limits',
    type: 'int_map',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'A smaller body limit for some addresses: a part of the URL and a number of bytes, 0 for no body. When several entries match, the lowest wins. In code: LogSpyCapture.urlLimits.',
    docsAnchor: 'setting-privacy-urllimits',
    cliExample:
        'logspy settings set \'privacy.urlLimits={"/export":65536,"/upload":0}\'',
    min: 0,
    max: 2097152,
    maxItems: 50,
  ),
  LogSpySettingMeta(
    key: 'capture.print',
    group: 'capture',
    label: 'Capture print()',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Send the lines the app writes with print. Switch it off to stop them. If the app\'s code switched it off, it stays off. In code: LogSpyCapture.print.',
    docsAnchor: 'setting-capture-print',
    cliExample: 'logspy settings set capture.print=false',
  ),
  LogSpySettingMeta(
    key: 'capture.debugPrint',
    group: 'capture',
    label: 'Capture debugPrint()',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Send the lines the app writes with debugPrint. Switch it off and that text is not sent at all, not even as a print line; it still shows in the normal console. If the app\'s code switched it off, it stays off. In code: LogSpyCapture.debugPrint.',
    docsAnchor: 'setting-capture-debugprint',
    cliExample: 'logspy settings set capture.debugPrint=false',
  ),
  LogSpySettingMeta(
    key: 'capture.errors',
    group: 'capture',
    label: 'Capture uncaught errors',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Send an error entry for each crash and error the app did not handle. Switch it off to stop those entries; what the app or Flutter prints about an error is console output and follows the print and debugPrint switches. If the app\'s code switched it off, it stays off. In code: LogSpyCapture.errors.',
    docsAnchor: 'setting-capture-errors',
    cliExample: 'logspy settings set capture.errors=false',
  ),
  LogSpySettingMeta(
    key: 'capture.network',
    group: 'capture',
    label: 'Capture network calls',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Send the app\'s network requests, answers and WebSocket messages. Switch it off to stop them. If the app\'s code switched it off, it stays off. In code: LogSpyCapture.network.',
    docsAnchor: 'setting-capture-network',
    cliExample: 'logspy settings set capture.network=false',
  ),
  LogSpySettingMeta(
    key: 'capture.ioHttpClient',
    group: 'capture',
    label: 'Capture dart:io HttpClient',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Also see requests made through Dart\'s own HTTP client, on phones and computers but not on the web. If the app\'s code switched it off, it stays off. When switched on again, only connections the app opens afterwards are seen. In code: LogSpyCapture.ioHttpClient.',
    docsAnchor: 'setting-capture-iohttpclient',
    cliExample: 'logspy settings set capture.ioHttpClient=false',
  ),
  LogSpySettingMeta(
    key: 'capture.routes',
    group: 'capture',
    label: 'Capture navigation routes',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Send which screens, dialogs and sheets the user opens and closes. Switch it off to stop this. If the app\'s code switched it off, it stays off. In code: LogSpyCapture.routes.',
    docsAnchor: 'setting-capture-routes',
    cliExample: 'logspy settings set capture.routes=false',
  ),
  LogSpySettingMeta(
    key: 'capture.storage',
    group: 'capture',
    label: 'Share app storage',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Let the panel and the on-device viewer show the values the app has saved on the device. Switch it off to block this. If the app\'s code switched it off, it stays off. In code: LogSpyCapture.storage.',
    docsAnchor: 'setting-capture-storage',
    cliExample: 'logspy settings set capture.storage=false',
  ),
  LogSpySettingMeta(
    key: 'capture.ignoreUrls',
    group: 'capture',
    label: 'Ignored URL substrings',
    type: 'string_list',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Requests whose address contains any of these texts are not recorded at all. The app\'s own list still applies. In code: LogSpyCapture.ignoreUrls.',
    docsAnchor: 'setting-capture-ignoreurls',
    cliExample: 'logspy settings set capture.ignoreUrls=/health,/analytics',
    maxItems: 100,
    maxLength: 200,
  ),
  LogSpySettingMeta(
    key: 'tracking.mode',
    group: 'tracking',
    label: 'Tracking mode',
    type: 'nullable_enum',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Whether a device records from the start (always) or waits until a tester turns tracking on (on-demand). An app whose code says on-demand stays on-demand, and a choice the tester saved on the device wins. Leave it empty to keep the app\'s choice. In code: LogSpyConfig.tracking.',
    docsAnchor: 'setting-tracking-mode',
    cliExample: 'logspy settings set tracking.mode=on-demand',
    options: ['always', 'on-demand'],
  ),
  LogSpySettingMeta(
    key: 'tracking.keepLastRun',
    group: 'tracking',
    label: 'Keep last run for crash upload',
    type: 'nullable_bool',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Keep the last part of each session on the device, with secrets hidden, so a tester can upload it after a crash or restart. Nothing is sent until somebody uploads it. Leave it empty to keep the app\'s choice, which is off unless the app turns it on. In code: LogSpyConfig.keepLastRun.',
    docsAnchor: 'setting-tracking-keeplastrun',
    cliExample: 'logspy settings set tracking.keepLastRun=true',
  ),
  LogSpySettingMeta(
    key: 'tracking.remoteControl',
    group: 'tracking',
    label: 'Allow remote control',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Whether the panel, the command line and AI agents may turn tracking on and off, record and run the app\'s actions. You can switch it off here. If the app\'s code switched it off, it stays off. In code: LogSpyConfig.remoteControl.',
    docsAnchor: 'setting-tracking-remotecontrol',
    cliExample: 'logspy settings set tracking.remoteControl=false',
  ),
  LogSpySettingMeta(
    key: 'tracking.timeZone',
    group: 'tracking',
    label: 'On-device time zone',
    type: 'nullable_string',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The clock used for times in the on-device viewer, export file names and recording titles: local, utc, or a fixed difference written as UTC+03:30 or UTC-05:00 (two digits for hours and minutes, hours up to 14). In code: LogSpyConfig.timeZone.',
    docsAnchor: 'setting-tracking-timezone',
    cliExample: 'logspy settings set tracking.timeZone=UTC+03:30',
    maxLength: 24,
  ),
  LogSpySettingMeta(
    key: 'tracking.title',
    group: 'tracking',
    label: 'Device list label',
    type: 'nullable_string',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The name of these devices in the panel\'s device list, in place of the app\'s own name. In code: LogSpyConfig.title.',
    docsAnchor: 'setting-tracking-title',
    cliExample: 'logspy settings set \'tracking.title=Checkout build\'',
    maxLength: 60,
  ),
  LogSpySettingMeta(
    key: 'ui.showButton',
    group: 'ui',
    label: 'Show floating button',
    type: 'nullable_bool',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Show or hide the small floating LOGSPY button in the app. Leave it empty to keep the app\'s choice, which is to show it. In code: LogSpyUi.showButton.',
    docsAnchor: 'setting-ui-showbutton',
    cliExample: 'logspy settings set ui.showButton=true',
  ),
  LogSpySettingMeta(
    key: 'ui.title',
    group: 'ui',
    label: 'On-device title',
    type: 'nullable_string',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The title at the top of the on-device sheet and viewer. Leave it empty to keep the app\'s title, or LOGSPY. In code: LogSpyUi.title.',
    docsAnchor: 'setting-ui-title',
    cliExample: 'logspy settings set \'ui.title=QA Inspector\'',
    maxLength: 48,
  ),
  LogSpySettingMeta(
    key: 'ui.followAppTheme',
    group: 'ui',
    label: 'Follow host app theme',
    type: 'nullable_bool',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Give the on-device viewer the colours of the app around it, adjusted so text stays readable. In code: LogSpyUi.followAppTheme.',
    docsAnchor: 'setting-ui-followapptheme',
    cliExample: 'logspy settings set ui.followAppTheme=true',
  ),
  LogSpySettingMeta(
    key: 'ui.openWithTwoFingerHold',
    group: 'ui',
    label: 'Open viewer with two-finger hold',
    type: 'nullable_bool',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Let testers open the viewer by holding two fingers on the screen. Useful when the floating button is hidden. In code: LogSpyUi.openWithTwoFingerHold.',
    docsAnchor: 'setting-ui-openwithtwofingerhold',
    cliExample: 'logspy settings set ui.openWithTwoFingerHold=true',
  ),
  LogSpySettingMeta(
    key: 'ui.button.label',
    group: 'ui',
    label: 'Floating button label',
    type: 'nullable_string',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The letters inside the floating button, 1 to 6 characters. LS when nothing sets it. In code: LogSpyButton.label.',
    docsAnchor: 'setting-ui-button-label',
    cliExample: 'logspy settings set ui.button.label=QA',
    maxLength: 6,
  ),
  LogSpySettingMeta(
    key: 'ui.button.size',
    group: 'ui',
    label: 'Floating button size (px)',
    type: 'nullable_number',
    applies: 'live',
    security: 'panel_decides',
    description:
        'How wide the floating button is, 36 to 80 (52 when nothing sets it). The area that reacts to a touch is at least 44. In code: LogSpyButton.size.',
    docsAnchor: 'setting-ui-button-size',
    cliExample: 'logspy settings set ui.button.size=48',
    min: 36,
    max: 80,
  ),
  LogSpySettingMeta(
    key: 'ui.button.idleOpacity',
    group: 'ui',
    label: 'Button idle opacity',
    type: 'nullable_number',
    applies: 'live',
    security: 'panel_decides',
    description:
        'How solid the floating button looks while nobody touches it, from 0.1 (faint) to 1 (solid). In code: LogSpyButton.idleOpacity.',
    docsAnchor: 'setting-ui-button-idleopacity',
    cliExample: 'logspy settings set ui.button.idleOpacity=0.65',
    min: 0.1,
    max: 1.0,
  ),
  LogSpySettingMeta(
    key: 'ui.button.alignment',
    group: 'ui',
    label: 'Default button position',
    type: 'nullable_enum',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Where the floating button first appears. A tester can drag it elsewhere. In code: LogSpyButton.alignment.',
    docsAnchor: 'setting-ui-button-alignment',
    cliExample: 'logspy settings set ui.button.alignment=left-bottom',
    options: [
      'right-top',
      'right-center',
      'right-bottom',
      'left-top',
      'left-center',
      'left-bottom',
    ],
  ),
  LogSpySettingMeta(
    key: 'ui.tabs',
    group: 'ui',
    label: 'Viewer tabs and order',
    type: 'nullable_enum_list',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Which of the built-in tabs the viewer shows, in which order. Leave it empty to keep the app\'s tabs, all six when the app chose none. Tabs the app added itself always stay. In code: LogSpyUi.tabs.',
    docsAnchor: 'setting-ui-tabs',
    cliExample: 'logspy settings set ui.tabs=errors,network,console,routes',
    options: ['console', 'network', 'routes', 'errors', 'storage', 'system'],
  ),
  LogSpySettingMeta(
    key: 'ui.hiddenMenuItems',
    group: 'ui',
    label: 'Hidden sheet items',
    type: 'enum_list',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Rows to remove from the on-device sheet, in addition to those the app already hides. In code: LogSpyUi.hiddenMenuItems.',
    docsAnchor: 'setting-ui-hiddenmenuitems',
    cliExample: 'logspy settings set ui.hiddenMenuItems=debugLink,keepLogs',
    options: [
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
    ],
  ),
  LogSpySettingMeta(
    key: 'theme.preset',
    group: 'theme',
    label: 'Theme preset',
    type: 'nullable_enum',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The base look of the viewer: dark, light, or app to follow the app\'s own colours. dark and light replace colours the app chose. Leave it empty to keep the app\'s look. In code: LogSpyTheme.',
    docsAnchor: 'setting-theme-preset',
    cliExample: 'logspy settings set theme.preset=light',
    options: ['dark', 'light', 'app'],
  ),
  LogSpySettingMeta(
    key: 'theme.accent',
    group: 'theme',
    label: 'Brand accent color',
    type: 'nullable_color',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The main colour of buttons, chips and the floating button, written as #RRGGBB. It is adjusted so text stays readable. A colour named accent under Theme colors wins over this. In code: the accent of LogSpyTheme.',
    docsAnchor: 'setting-theme-accent',
    cliExample: 'logspy settings set theme.accent=#2563EB',
  ),
  LogSpySettingMeta(
    key: 'theme.colors',
    group: 'theme',
    label: 'Theme colors',
    type: 'string_map',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Set any colour of the on-device screens by its name, as #RRGGBB. They are used exactly as written, so check that text stays readable. In code: the fields of LogSpyTheme.',
    docsAnchor: 'setting-theme-colors',
    cliExample: 'logspy settings set \'theme.colors={"background":"#101014"}\'',
    options: [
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
    ],
    maxItems: 14,
    maxLength: 7,
  ),
  LogSpySettingMeta(
    key: 'theme.radius',
    group: 'theme',
    label: 'Corner radius (px)',
    type: 'nullable_number',
    applies: 'live',
    security: 'panel_decides',
    description:
        'How round the corners of cards, sheets and buttons are, from 0 (square) to 24. In code: LogSpyTheme.radius.',
    docsAnchor: 'setting-theme-radius',
    cliExample: 'logspy settings set theme.radius=8',
    min: 0,
    max: 24,
  ),
  LogSpySettingMeta(
    key: 'theme.fontFamily',
    group: 'theme',
    label: 'UI font family',
    type: 'nullable_string',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The name of a font that the app already includes. Leave it empty for the device\'s usual font. In code: LogSpyTheme.fontFamily.',
    docsAnchor: 'setting-theme-fontfamily',
    cliExample: 'logspy settings set theme.fontFamily=Inter',
    maxLength: 64,
  ),
  LogSpySettingMeta(
    key: 'theme.monoFontFamily',
    group: 'theme',
    label: 'Monospace font family',
    type: 'nullable_string',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The name of an equal-width font that the app already includes, used for logs, addresses and data. Leave it empty for the device\'s own. In code: LogSpyTheme.monoFontFamily.',
    docsAnchor: 'setting-theme-monofontfamily',
    cliExample: 'logspy settings set theme.monoFontFamily=JetBrainsMono',
    maxLength: 64,
  ),
  LogSpySettingMeta(
    key: 'strings.textDirection',
    group: 'strings',
    label: 'UI text direction',
    type: 'nullable_enum',
    applies: 'live',
    security: 'panel_decides',
    description:
        'The reading direction of the on-device screens: auto follows the app, ltr is left to right, rtl is right to left. Log lines and addresses always read left to right. In code: LogSpyStrings.textDirection.',
    docsAnchor: 'setting-strings-textdirection',
    cliExample: 'logspy settings set strings.textDirection=rtl',
    options: ['auto', 'ltr', 'rtl'],
  ),
  LogSpySettingMeta(
    key: 'strings.overrides',
    group: 'strings',
    label: 'UI text overrides',
    type: 'string_map',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Replace any text of the on-device screens with your own. Unknown names are reported and left out. In code: the fields of LogSpyStrings.',
    docsAnchor: 'setting-strings-overrides',
    cliExample:
        'logspy settings set \'strings.overrides={"viewLogs":"Open Inspector"}\'',
    maxItems: 250,
    maxLength: 500,
  ),
  LogSpySettingMeta(
    key: 'strings.terms',
    group: 'strings',
    label: 'Vocabulary term translations',
    type: 'string_map',
    applies: 'live',
    security: 'panel_decides',
    description:
        'Translate the short words the viewer shows for kinds of things, such as page, dialog, image or Screen. In code: LogSpyStrings.terms.',
    docsAnchor: 'setting-strings-terms',
    cliExample: 'logspy settings set \'strings.terms={"page":"Screen"}\'',
    maxItems: 40,
    maxLength: 80,
  ),
  LogSpySettingMeta(
    key: 'reports.errors',
    group: 'reports',
    label: 'Store errors',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Store every error on this server and list it under Issues. A report has the message, stack trace, screen, app version, device, the id from identify and the steps before it, with secrets hidden. Leave it empty to keep it off. If the app\'s code switched reports off, it stays off. Needs an app with a LOGSPY newer than 1.2.0. In code: LogSpyConfig.allowReports.',
    docsAnchor: 'setting-reports-errors',
    cliExample: 'logspy settings set reports.errors=true',
  ),
  LogSpySettingMeta(
    key: 'reports.requests',
    group: 'reports',
    label: 'Store failed requests',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Store every request that got no answer or a status of 500 and above, and list it under Issues. A report has the method, address, status, time taken, screen, app version, device, the id from identify and the steps before it, with secrets hidden. Bodies and headers are never sent. Leave it empty to keep it off. If the app\'s code switched reports off, it stays off. Needs an app with a LOGSPY newer than 1.2.0. In code: LogSpyConfig.allowReports.',
    docsAnchor: 'setting-reports-requests',
    cliExample: 'logspy settings set reports.requests=true',
  ),
  LogSpySettingMeta(
    key: 'reports.autoScreenshot',
    group: 'reports',
    label: 'Auto-screenshot on issue',
    type: 'nullable_bool',
    applies: 'live',
    security: 'app_limit_wins',
    description:
        'Automatically attach a masked screenshot (with LogSpyMask applied) when an error or failed request is reported to Issues. Leave it empty to keep it off. Requires LogSpyConfig.allowReports and LogSpyConfig.allowScreenshot to be enabled in the app. In code: LogSpyConfig.allowScreenshot.',
    docsAnchor: 'setting-reports-autoscreenshot',
    cliExample: 'logspy settings set reports.autoScreenshot=true',
  ),
  LogSpySettingMeta(
    key: 'reports.breadcrumbs',
    group: 'reports',
    label: 'Steps before an error',
    type: 'nullable_int',
    applies: 'live',
    security: 'panel_decides',
    description:
        'How many steps before the error go along with a report, 0 to 50. A step is a log line, a screen, a request or an earlier error, with secrets hidden. 0 sends none. Leave it empty for 20. It does nothing while both kinds of report are off.',
    docsAnchor: 'setting-reports-breadcrumbs',
    cliExample: 'logspy settings set reports.breadcrumbs=30',
    min: 0,
    max: 50,
  ),
];
