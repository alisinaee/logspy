import 'package:flutter/widgets.dart';

/// Every text in LOGSPY's on-device UI, in English unless you say otherwise.
///
/// Pass the ones you want to change:
///
/// ```dart
/// LogSpyUi(strings: LogSpyStrings(viewLogs: 'See the logs'))
/// ```
///
/// Words in braces such as `{count}` or `{name}` are replaced when shown; keep
/// them in your text. Text that comes from your app or the device (log lines,
/// URLs, headers, errors) is shown as it is, left to right.
@immutable
class LogSpyStrings {
  /// Creates the texts. Every one has an English default.
  const LogSpyStrings({
    this.textDirection,
    this.terms = const {},
    this.tryingDraft = 'Trying draft settings',
    this.close = 'Close',
    this.back = 'Back',
    this.cancel = 'Cancel',
    this.done = 'Done',
    this.copy = 'Copy',
    this.copyFailed = 'Could not copy. Try again.',
    this.buttonLabel = '{title}, {status}, {count} errors',
    this.buttonOnline = 'online',
    this.buttonConnecting = 'connecting',
    this.buttonOffline = 'offline',
    this.buttonOff = 'off',
    this.buttonOnDevice = 'on this device only',
    this.buttonRecording = 'recording',
    this.buttonTrackingOff = 'tracking off',
    this.trackDevice = 'Track this device',
    this.trackingPaused = 'The app has paused capture on this screen.',
    this.trackingHint = 'Console, network, errors and screens are captured while this is on.',
    this.startRecording = 'Start recording',
    this.recording = 'Recording ',
    this.saveRecording = 'Save recording',
    this.connectedTo = 'Connected to {server}',
    this.connecting = 'Connecting…',
    this.offlineRetrying = 'Offline, retrying',
    this.notConnected = 'LOGSPY is not connected',
    this.onDeviceOnly = 'On this device only',
    this.onDeviceOnlyHint =
        'To watch it in a browser, start a LOGSPY server and set LOGSPY_SERVER.',
    this.project = 'Project',
    this.room = 'Room',
    this.version = 'LOGSPY',
    this.roomNotCreated = 'Not created yet',
    this.copyDebugLink = 'Copy debug link',
    this.debugLinkCopied = 'Debug link copied',
    this.keepLogs = 'Keep logs on this device',
    this.keepLogsHint = 'Needed for the viewer and for uploads.',
    this.viewLogs = 'View logs',
    this.viewErrorsOne = 'View 1 error',
    this.viewErrorsMany = 'View {count} errors',
    this.viewNewErrorsOne = 'View 1 new error',
    this.viewNewErrorsMany = 'View {count} new errors',
    this.settings = 'Settings',
    this.uploadLogs = 'Upload logs',
    this.uploadLogsNothing = 'Upload logs (nothing yet)',
    this.actions = 'Actions',
    this.actionDone = '{name}: done.',
    this.actionResult = '{name}: {result}',
    this.actionFailed = '{name} failed: {error}',
    this.actionRunning = '{name} is still running.',
    this.levelsHeading = 'Console levels to keep',
    this.levelDebug = 'Debug',
    this.levelLog = 'Log',
    this.levelInfo = 'Info',
    this.levelWarn = 'Warning',
    this.levelError = 'Error',
    this.kindsHeading = 'Request kinds to keep',
    this.kindApi = 'API calls (JSON, text, forms)',
    this.kindImage = 'Images',
    this.kindMedia = 'Audio, video and fonts',
    this.kindOther = 'Everything else',
    this.panelStillGets = 'The web panel still gets everything while connected.',
    this.recordingTitle = 'Recording',
    this.titleLabel = 'Title',
    this.noteLabel = 'Note',
    this.noteHint = 'What should others look for?',
    this.noteRequired = 'Add a note so others know what to look for.',
    this.stillOnDevice = 'Your logs are still on the device. Try again.',
    this.upload = 'Upload',
    this.uploading = 'Uploading…',
    this.uploaded = 'Uploaded {count} items',
    this.uploadFailed = '{error}',
    this.tabConsole = 'Console',
    this.tabNetwork = 'Network',
    this.tabRoutes = 'Routes',
    this.tabErrors = 'Errors',
    this.tabStorage = 'Storage',
    this.tabSystem = 'System',
    this.search = 'Search',
    this.clearSearch = 'Clear search',
    this.trackingOffBanner = 'Tracking is off',
    this.startTracking = 'Start',
    this.filterAll = 'All',
    this.filterFailed = 'Failed',
    this.filterPending = 'Pending',
    this.newEntries = '{count} new',
    this.socketOpen = 'Open',
    this.socketClosed = 'Closed {code}',
    this.chipDebug = 'Debug',
    this.chipLog = 'Log',
    this.chipInfo = 'Info',
    this.chipWarn = 'Warning',
    this.chipError = 'Error',
    this.selectedCount = '{count} selected',
    this.cancelSelection = 'Cancel selection',
    this.copyAll = 'Copy all',
    this.downloadTab = 'Download this tab',
    this.downloadAll = 'Download all',
    this.clear = 'Clear all logs',
    this.logsCleared = 'All logs cleared',
    this.undo = 'Undo',
    this.nothingToCopy = 'Nothing to copy yet.',
    this.nothingToDownload = 'Nothing to download yet.',
    this.copiedTab = 'Copied {name}',
    this.copiedLines = 'Copied selected lines',
    this.tabFailed = 'This tab could not be shown. {error}',
    this.viewerOff = 'LOGSPY is off.',
    this.consoleEmpty =
        'No console lines yet. print, debugPrint and LogSpy.log output appears here.',
    this.consoleNoMatch = 'Nothing matches. Clear the search or the level filter.',
    this.networkEmpty = 'No requests yet. Requests appear here as the app makes them.',
    this.networkEmptyWrapped =
        'No requests yet. Here LOGSPY can only see requests made with logspy_dio, LogSpyHttpClient or LogSpyWebSocketChannel.',
    this.networkNoMatch = 'No requests match. Clear the search or the filter.',
    this.errorsEmpty = 'No errors yet. Crashes and error logs appear here.',
    this.errorsNoMatch = 'No errors match your search.',
    this.routesEmpty =
        'No page changes yet. Moves between screens appear here once the app uses the LOGSPY navigator observer.',
    this.routesNoMatch = 'No page changes match your search.',
    this.emptyValue = '(empty)',
    this.unnamed = '(unnamed)',
    this.stack = 'Stack',
    this.storageOff = "Storage reading is turned off in this app's LOGSPY setup.",
    this.storageFailed = 'Could not read storage. {error}',
    this.storageReading = 'Reading saved values…',
    this.storageEmpty =
        'Nothing saved yet. Values the app keeps with SharedPreferences appear here.',
    this.storageNoMatch = 'Nothing matches your search.',
    this.storageHeader = 'SharedPreferences',
    this.storageHeaderOne = 'SharedPreferences, {count} value',
    this.storageHeaderMany = 'SharedPreferences, {count} values',
    this.refresh = 'Refresh',
    this.factsNotReady = 'Device facts are not ready yet.',
    this.logspyMessages = 'LOGSPY messages',
    this.copyMessages = 'Copy LOGSPY messages',
    this.messagesCopied = 'LOGSPY messages copied',
    this.noMessages = 'No messages from LOGSPY.',
    this.systemNoMatch = 'Nothing on System matches your search.',
    this.warning = 'Warning',
    this.durationMs = '{count} ms',
    this.durationSeconds = '{count} s',
    this.backToRequests = 'Back to requests',
    this.copyCurl = 'Copy cURL',
    this.curlCopied = 'cURL copied',
    this.copyRequest = 'Copy request and response',
    this.requestCopied = 'Request and response copied',
    this.copyBugReport = 'Copy bug report',
    this.bugReportCopied = 'Bug report copied',
    this.jsonTree = 'Tree',
    this.jsonRaw = 'Raw',
    this.searchBody = 'Search in body',
    this.bodyMatches = '{count} matches',
    this.general = 'General',
    this.url = 'URL',
    this.method = 'Method',
    this.status = 'Status',
    this.timeTaken = 'Time taken',
    this.started = 'Started',
    this.kind = 'Kind',
    this.madeBy = 'Client',
    this.failedAfter = 'Failed after {status}',
    this.copyRequestBody = 'Copy request body',
    this.copyResponseBody = 'Copy response body',
    this.bodyCopied = 'Body copied',
    this.showAll = 'Show all',
    this.error = 'Error',
    this.requestHeaders = 'Request headers',
    this.requestBody = 'Request body',
    this.responseHeaders = 'Response headers',
    this.responseBody = 'Response body',
    this.noHeaders = 'No headers captured.',
    this.noRequestBody = 'No request body.',
    this.noResponseBody = 'No response body.',
    this.waitingForResponse = 'Waiting for the response.',
    this.truncated = 'Showing the first {count} characters. Copy the body to get all of it.',
    this.bodyCut = 'First {kept} of {total}',
    this.bodyCutUnknown = 'First {kept}',
    this.badImage = 'This image could not be shown.',
    this.downloading = 'Downloading {name}',
    this.downloadFailed = 'Could not start the download.',
    this.saveFailed = 'Could not save the file.',
    this.savedTo = 'Saved to {path}',
    this.exportFailed = 'Could not export: {error}',
    this.lastRunTitle = 'Logs from the last run',
    this.lastRunDetail = '{time}, {count} items',
    this.lastRunUpload = 'Upload',
    this.lastRunDiscard = 'Discard',
    this.lastRunUploaded = 'Last run uploaded',
    this.lastRunFailed = 'Could not upload: {error}',
    this.downloadHar = 'Download HAR',
    this.harEmpty = 'Nothing to download yet.',
    this.messagesTitle = 'Messages',
    this.messageSent = 'Sent',
    this.messageReceived = 'Received',
    this.noWebSocketMessages = 'No messages yet.',
    this.messageCopied = 'Message copied',
    this.reportIssue = 'Report issue',
    this.reportIssueTitle = 'Title',
    this.reportIssueTitleHint = 'Short summary of the problem',
    this.reportIssueNote = 'Details',
    this.reportIssueNoteHint = 'Steps to reproduce or extra context (optional)',
    this.reportIssueSeverity = 'Severity',
    this.severityLow = 'Low',
    this.severityMedium = 'Medium',
    this.severityHigh = 'High',
    this.severityCritical = 'Critical',
    this.reportIssueIncludeScreenshot = 'Attach screenshot',
    this.reportIssueSend = 'Upload issue',
    this.reportIssueSending = 'Uploading…',
    this.reportIssueSent = 'Issue uploaded',
    this.reportIssueSentWithId = 'Issue uploaded (#{id})',
    this.reportIssueFailed = 'Could not upload issue: {error}',
    this.reportIssueNoServer = 'Connect a LOGSPY server to upload issues.',
    this.reportIssueScreenshotOff = 'Screenshots are disabled in LogSpyConfig.',
    this.reportIssueTitleRequired = 'Enter a short title first.',
    this.annotatePen = 'Draw',
    this.annotateBox = 'Highlight',
    this.annotateMask = 'Mask',
    this.annotateClear = 'Clear',
    this.annotateRetake = 'Retake',
  });

  /// The direction of LOGSPY's UI. Null follows the app. Logs, URLs and code
  /// stay left to right.
  final TextDirection? textDirection;

  /// Translations for short words that come with the data: route steps (`push`,
  /// `pop`, `page`, `dialog`, `sheet`), request kinds (`api`, `image`), the
  /// names on the System tab (`Device`, `Screen`, `Locale`) and why a response
  /// body is missing or cut (`Exceed maximum limit`). A word that is not here
  /// is shown as it is.
  final Map<String, String> terms;

  /// Shared: `Close`
  final String close;

  /// Shared: `Back`
  final String back;

  /// Shared: `Cancel`
  final String cancel;

  /// Shared: `Done`
  final String done;

  /// Shared: `Copy`
  final String copy;

  /// Shared: `Could not copy. Try again.`
  final String copyFailed;

  /// Floating button, read by screen readers: `{title}, {status}, {count} errors`
  final String buttonLabel;

  /// Floating button, read by screen readers: `online`
  final String buttonOnline;

  /// Floating button, read by screen readers: `connecting`
  final String buttonConnecting;

  /// Floating button, read by screen readers: `offline`
  final String buttonOffline;

  /// Floating button, read by screen readers: `off`
  final String buttonOff;

  /// Read aloud for the button when no server is set.
  final String buttonOnDevice;

  /// Floating button, read by screen readers: `recording`
  final String buttonRecording;

  /// Floating button, read by screen readers: `tracking off`
  final String buttonTrackingOff;

  /// The sheet: `Track this device`
  final String trackDevice;

  /// The sheet: `The app has paused capture on this screen.`
  final String trackingPaused;

  /// The sheet: `Console, network, errors and screens are captured while this is on.`
  final String trackingHint;

  /// The sheet: `Start recording`
  final String startRecording;

  /// Shown before the running time.
  final String recording;

  /// The sheet: `Save recording`
  final String saveRecording;

  /// The sheet: `Connected to {server}`
  final String connectedTo;

  /// The sheet: `Connecting…`
  final String connecting;

  /// The sheet: `Offline, retrying`
  final String offlineRetrying;

  /// The sheet: `LOGSPY is not connected`
  final String notConnected;

  /// The sheet, when no server is set: `On this device only`
  final String onDeviceOnly;

  /// The sheet, when no server is set: how to add one.
  final String onDeviceOnlyHint;

  /// The sheet: `Project`
  final String project;

  /// The sheet: `Room`
  final String room;

  /// Name of the version row.
  final String version;

  /// The sheet: `Not created yet`
  final String roomNotCreated;

  /// The sheet: `Copy debug link`
  final String copyDebugLink;

  /// The sheet: `Debug link copied`
  final String debugLinkCopied;

  /// The sheet: `Keep logs on this device`
  final String keepLogs;

  /// The sheet: `Needed for the viewer and for uploads.`
  final String keepLogsHint;

  /// The sheet: `View logs`
  final String viewLogs;

  /// The sheet: `View 1 error`
  final String viewErrorsOne;

  /// The sheet: `View {count} errors`
  final String viewErrorsMany;

  /// The sheet: `View 1 new error`
  final String viewNewErrorsOne;

  /// The sheet: `View {count} new errors`
  final String viewNewErrorsMany;

  /// The sheet: `Settings`
  final String settings;

  /// The sheet: `Upload logs`
  final String uploadLogs;

  /// The sheet: `Upload logs (nothing yet)`
  final String uploadLogsNothing;

  /// Heading above the app's actions.
  final String actions;

  /// The sheet: `{name}: done.`
  final String actionDone;

  /// The sheet: `{name}: {result}`
  final String actionResult;

  /// Also used when a menu item of yours fails.
  final String actionFailed;

  /// The sheet: `{name} is still running.`
  final String actionRunning;

  /// Settings: `Console levels to keep`
  final String levelsHeading;

  /// Settings: `Debug`
  final String levelDebug;

  /// Settings: `Log`
  final String levelLog;

  /// Settings: `Info`
  final String levelInfo;

  /// Settings: `Warning`
  final String levelWarn;

  /// Settings: `Error`
  final String levelError;

  /// Settings: `Request kinds to keep`
  final String kindsHeading;

  /// Settings: `API calls (JSON, text, forms)`
  final String kindApi;

  /// Settings: `Images`
  final String kindImage;

  /// Settings: `Audio, video and fonts`
  final String kindMedia;

  /// Settings: `Everything else`
  final String kindOther;

  /// Settings: `The web panel still gets everything while connected.`
  final String panelStillGets;

  /// Start of the suggested title of an upload.
  final String recordingTitle;

  /// Upload: `Title`
  final String titleLabel;

  /// Upload: `Note`
  final String noteLabel;

  /// Upload: `What should others look for?`
  final String noteHint;

  /// Upload: `Add a note so others know what to look for.`
  final String noteRequired;

  /// Upload: `Your logs are still on the device. Try again.`
  final String stillOnDevice;

  /// Upload: `Upload`
  final String upload;

  /// Upload: `Uploading…`
  final String uploading;

  /// Upload: `Uploaded {count} items`
  final String uploaded;

  /// A failed upload. The error itself is in English.
  final String uploadFailed;

  /// Viewer: `Console`
  final String tabConsole;

  /// Viewer: `Network`
  final String tabNetwork;

  /// Viewer: `Routes`
  final String tabRoutes;

  /// Viewer: `Errors`
  final String tabErrors;

  /// Viewer: `Storage`
  final String tabStorage;

  /// Viewer: `System`
  final String tabSystem;

  /// Viewer: `Search`
  final String search;

  /// Viewer: `Clear search`
  final String clearSearch;

  /// Viewer: `Tracking is off`
  final String trackingOffBanner;

  /// Viewer: `Start`
  final String startTracking;

  /// Viewer: `All`
  final String filterAll;

  /// Viewer: `Failed`
  final String filterFailed;

  /// Viewer: `Pending`
  final String filterPending;

  /// Viewer, above a list that is being read: `{count} new`
  final String newEntries;

  /// Network, a WebSocket: `Open`
  final String socketOpen;

  /// Network, a WebSocket and the code it was closed with: `Closed {code}`
  final String socketClosed;

  /// Viewer: `Debug`
  final String chipDebug;

  /// Viewer: `Log`
  final String chipLog;

  /// Viewer: `Info`
  final String chipInfo;

  /// Viewer: `Warning`
  final String chipWarn;

  /// Viewer: `Error`
  final String chipError;

  /// Viewer: `{count} selected`
  final String selectedCount;

  /// Viewer: `Cancel selection`
  final String cancelSelection;

  /// Viewer: `Copy all`
  final String copyAll;

  /// Viewer: `Download this tab`
  final String downloadTab;

  /// Viewer: `Download all`
  final String downloadAll;

  /// Viewer: `Clear all logs`
  final String clear;

  /// Viewer: `All logs cleared`
  final String logsCleared;

  /// Toast action: `Undo`
  final String undo;

  /// Viewer: `Nothing to copy yet.`
  final String nothingToCopy;

  /// Viewer: `Nothing to download yet.`
  final String nothingToDownload;

  /// {name} is the tab's name in lower case.
  final String copiedTab;

  /// Viewer: `Copied selected lines`
  final String copiedLines;

  /// A tab of yours that threw.
  final String tabFailed;

  /// Shown by [LogSpyViewer] while LOGSPY is off.
  final String viewerOff;

  /// Empty lists: `No console lines yet. print, debugPrint and LogSpy.log output appears here.`
  final String consoleEmpty;

  /// Empty lists: `Nothing matches. Clear the search or the level filter.`
  final String consoleNoMatch;

  /// Empty lists: `No requests yet. Requests appear here as the app makes them.`
  final String networkEmpty;

  /// Viewer, on the web and where `ioHttpClient` is off: `No requests yet. Here
  /// LOGSPY can only see requests made with logspy_dio, …`
  final String networkEmptyWrapped;

  /// Empty lists: `No requests match. Clear the search or the filter.`
  final String networkNoMatch;

  /// Empty lists: `No errors yet. Crashes and error logs appear here.`
  final String errorsEmpty;

  /// Empty lists: `No errors match your search.`
  final String errorsNoMatch;

  /// Empty lists: `No page changes yet. Moves between screens appear here once the app uses the
  /// LOGSPY navigator observer.`
  final String routesEmpty;

  /// Empty lists: `No page changes match your search.`
  final String routesNoMatch;

  /// Console, routes and storage: `(empty)`
  final String emptyValue;

  /// Console, routes and storage: `(unnamed)`
  final String unnamed;

  /// Console, routes and storage: `Stack`
  final String stack;

  /// Console, routes and storage: `Storage reading is turned off in this app's LOGSPY setup.`
  final String storageOff;

  /// Console, routes and storage: `Could not read storage. {error}`
  final String storageFailed;

  /// Console, routes and storage: `Reading saved values…`
  final String storageReading;

  /// Console, routes and storage: `Nothing saved yet. Values the app keeps with
  /// SharedPreferences appear here.`
  final String storageEmpty;

  /// Empty lists: `Nothing matches your search.`
  final String storageNoMatch;

  /// Console, routes and storage: `SharedPreferences`
  final String storageHeader;

  /// Console, routes and storage: `SharedPreferences, {count} value`
  final String storageHeaderOne;

  /// Console, routes and storage: `SharedPreferences, {count} values`
  final String storageHeaderMany;

  /// Console, routes and storage: `Refresh`
  final String refresh;

  /// System: `Device facts are not ready yet.`
  final String factsNotReady;

  /// System: `LOGSPY messages`
  final String logspyMessages;

  /// System: `Copy LOGSPY messages`
  final String copyMessages;

  /// System: `LOGSPY messages copied`
  final String messagesCopied;

  /// System: `No messages from LOGSPY.`
  final String noMessages;

  /// Empty lists: `Nothing on System matches your search.`
  final String systemNoMatch;

  /// System: `Warning`
  final String warning;

  /// A request: `{count} ms`
  final String durationMs;

  /// A request: `{count} s`
  final String durationSeconds;

  /// A request: `Back to requests`
  final String backToRequests;

  /// A request: `Copy cURL`
  final String copyCurl;

  /// A request: `cURL copied`
  final String curlCopied;

  /// A request: `Copy request and response`
  final String copyRequest;

  /// A request: `Request and response copied`
  final String requestCopied;

  /// A request: `General`
  final String general;

  /// A request: `URL`
  final String url;

  /// A request: `Method`
  final String method;

  /// A request: `Status`
  final String status;

  /// A request: `Time taken`
  final String timeTaken;

  /// A request: `Started`
  final String started;

  /// A request: `Kind`
  final String kind;

  /// A request, the package it was made with: `Client`
  final String madeBy;

  /// A request that broke off, with the status it had: `Failed after {status}`
  final String failedAfter;

  /// A request: `Copy request body`
  final String copyRequestBody;

  /// A request: `Copy response body`
  final String copyResponseBody;

  /// A request: `Body copied`
  final String bodyCopied;

  /// A request, under the first lines of a long body: `Show all`
  final String showAll;

  /// A request: `Error`
  final String error;

  /// A request: `Request headers`
  final String requestHeaders;

  /// A request: `Request body`
  final String requestBody;

  /// A request: `Response headers`
  final String responseHeaders;

  /// A request: `Response body`
  final String responseBody;

  /// A request: `No headers captured.`
  final String noHeaders;

  /// A request: `No request body.`
  final String noRequestBody;

  /// A request: `No response body.`
  final String noResponseBody;

  /// A request: `Waiting for the response.`
  final String waitingForResponse;

  /// A request: `Showing the first {count} characters. Copy the body to get all of it.`
  final String truncated;

  /// A body of which only the start was kept, with `{kept}` and `{total}`
  /// sizes.
  final String bodyCut;

  /// As [bodyCut] when the whole size is not known, with `{kept}`.
  final String bodyCutUnknown;

  /// [bodyCut] or [bodyCutUnknown] with the sizes in it.
  String cutBody(String kept, String? total) => total == null
      ? bodyCutUnknown.replaceFirst('{kept}', kept)
      : bodyCut.replaceFirst('{kept}', kept).replaceFirst('{total}', total);

  /// A request: `This image could not be shown.`
  final String badImage;

  /// Downloads: `Downloading {name}`
  final String downloading;

  /// Downloads: `Could not start the download.`
  final String downloadFailed;

  /// Downloads: `Could not save the file.`
  final String saveFailed;

  /// Downloads: `Saved to {path}`
  final String savedTo;

  /// Downloads: `Could not export: {error}`
  final String exportFailed;

  /// Logs from the last run: `Logs from the last run`
  final String lastRunTitle;

  /// Logs from the last run: `{time}, {count} items`
  final String lastRunDetail;

  /// Logs from the last run: `Upload`
  final String lastRunUpload;

  /// Logs from the last run: `Discard`
  final String lastRunDiscard;

  /// Logs from the last run: `Last run uploaded`
  final String lastRunUploaded;

  /// Logs from the last run: `Could not upload: {error}`
  final String lastRunFailed;

  /// HAR files: `Download HAR`
  final String downloadHar;

  /// HAR files: `Nothing to download yet.`
  final String harEmpty;

  /// WebSocket messages: `Messages`
  final String messagesTitle;

  /// WebSocket messages: `Sent`
  final String messageSent;

  /// WebSocket messages: `Received`
  final String messageReceived;

  /// WebSocket messages: `No messages yet.`
  final String noWebSocketMessages;

  /// WebSocket messages: `Message copied`
  final String messageCopied;

  /// The connection sheet while `/settings try` is on: `Trying draft settings`
  final String tryingDraft;

  /// On-device viewer: `Copy bug report`
  final String copyBugReport;

  /// On-device viewer: `Bug report copied`
  final String bugReportCopied;

  /// Network detail: `Tree`
  final String jsonTree;

  /// Network detail: `Raw`
  final String jsonRaw;

  /// Network detail: `Search in body`
  final String searchBody;

  /// Network detail: `{count} matches`
  final String bodyMatches;

  /// Issue reporter: `Report issue`
  final String reportIssue;

  /// Issue reporter: `Title`
  final String reportIssueTitle;

  /// Issue reporter: `Short summary of the problem`
  final String reportIssueTitleHint;

  /// Issue reporter: `Details`
  final String reportIssueNote;

  /// Issue reporter: `Steps to reproduce or extra context (optional)`
  final String reportIssueNoteHint;

  /// Issue reporter: `Severity`
  final String reportIssueSeverity;

  /// Issue severity: `Low`
  final String severityLow;

  /// Issue severity: `Medium`
  final String severityMedium;

  /// Issue severity: `High`
  final String severityHigh;

  /// Issue severity: `Critical`
  final String severityCritical;

  /// Issue reporter: `Attach screenshot`
  final String reportIssueIncludeScreenshot;

  /// Issue reporter: `Upload issue`
  final String reportIssueSend;

  /// Issue reporter: `Uploading…`
  final String reportIssueSending;

  /// Issue reporter: `Issue uploaded`
  final String reportIssueSent;

  /// Issue reporter: `Issue uploaded (#{id})`
  final String reportIssueSentWithId;

  /// Issue reporter: `Could not upload issue: {error}`
  final String reportIssueFailed;

  /// Issue reporter: `Connect a LOGSPY server to upload issues.`
  final String reportIssueNoServer;

  /// Issue reporter: `Screenshots are disabled in LogSpyConfig.`
  final String reportIssueScreenshotOff;

  /// Issue reporter: `Enter a short title first.`
  final String reportIssueTitleRequired;

  /// Screenshot annotator: `Draw`
  final String annotatePen;

  /// Screenshot annotator: `Highlight`
  final String annotateBox;

  /// Screenshot annotator: `Mask`
  final String annotateMask;

  /// Screenshot annotator: `Clear`
  final String annotateClear;

  /// Screenshot annotator: `Retake`
  final String annotateRetake;

  /// Returns a copy with [overrides] by field name, merged [terms], and an
  /// optional [textDirection]. Unknown keys in [overrides] are ignored.
  LogSpyStrings withOverrides({
    TextDirection? textDirection,
    Map<String, String> overrides = const {},
    Map<String, String> terms = const {},
  }) {
    if (textDirection == null && overrides.isEmpty && terms.isEmpty) return this;
    String pick(String key, String fallback) {
      final value = overrides[key];
      return value == null || value.isEmpty ? fallback : value;
    }

    return LogSpyStrings(
      textDirection: textDirection ?? this.textDirection,
      terms: terms.isEmpty ? this.terms : {...this.terms, ...terms},
      tryingDraft: pick('tryingDraft', tryingDraft),
      close: pick('close', close),
      back: pick('back', back),
      cancel: pick('cancel', cancel),
      done: pick('done', done),
      copy: pick('copy', copy),
      copyFailed: pick('copyFailed', copyFailed),
      buttonLabel: pick('buttonLabel', buttonLabel),
      buttonOnline: pick('buttonOnline', buttonOnline),
      buttonConnecting: pick('buttonConnecting', buttonConnecting),
      buttonOffline: pick('buttonOffline', buttonOffline),
      buttonOff: pick('buttonOff', buttonOff),
      buttonOnDevice: pick('buttonOnDevice', buttonOnDevice),
      buttonRecording: pick('buttonRecording', buttonRecording),
      buttonTrackingOff: pick('buttonTrackingOff', buttonTrackingOff),
      trackDevice: pick('trackDevice', trackDevice),
      trackingPaused: pick('trackingPaused', trackingPaused),
      trackingHint: pick('trackingHint', trackingHint),
      startRecording: pick('startRecording', startRecording),
      recording: pick('recording', recording),
      saveRecording: pick('saveRecording', saveRecording),
      connectedTo: pick('connectedTo', connectedTo),
      connecting: pick('connecting', connecting),
      offlineRetrying: pick('offlineRetrying', offlineRetrying),
      notConnected: pick('notConnected', notConnected),
      onDeviceOnly: pick('onDeviceOnly', onDeviceOnly),
      onDeviceOnlyHint: pick('onDeviceOnlyHint', onDeviceOnlyHint),
      project: pick('project', project),
      room: pick('room', room),
      version: pick('version', version),
      roomNotCreated: pick('roomNotCreated', roomNotCreated),
      copyDebugLink: pick('copyDebugLink', copyDebugLink),
      debugLinkCopied: pick('debugLinkCopied', debugLinkCopied),
      keepLogs: pick('keepLogs', keepLogs),
      keepLogsHint: pick('keepLogsHint', keepLogsHint),
      viewLogs: pick('viewLogs', viewLogs),
      viewErrorsOne: pick('viewErrorsOne', viewErrorsOne),
      viewErrorsMany: pick('viewErrorsMany', viewErrorsMany),
      viewNewErrorsOne: pick('viewNewErrorsOne', viewNewErrorsOne),
      viewNewErrorsMany: pick('viewNewErrorsMany', viewNewErrorsMany),
      settings: pick('settings', settings),
      uploadLogs: pick('uploadLogs', uploadLogs),
      uploadLogsNothing: pick('uploadLogsNothing', uploadLogsNothing),
      actions: pick('actions', actions),
      actionDone: pick('actionDone', actionDone),
      actionResult: pick('actionResult', actionResult),
      actionFailed: pick('actionFailed', actionFailed),
      actionRunning: pick('actionRunning', actionRunning),
      levelsHeading: pick('levelsHeading', levelsHeading),
      levelDebug: pick('levelDebug', levelDebug),
      levelLog: pick('levelLog', levelLog),
      levelInfo: pick('levelInfo', levelInfo),
      levelWarn: pick('levelWarn', levelWarn),
      levelError: pick('levelError', levelError),
      kindsHeading: pick('kindsHeading', kindsHeading),
      kindApi: pick('kindApi', kindApi),
      kindImage: pick('kindImage', kindImage),
      kindMedia: pick('kindMedia', kindMedia),
      kindOther: pick('kindOther', kindOther),
      panelStillGets: pick('panelStillGets', panelStillGets),
      recordingTitle: pick('recordingTitle', recordingTitle),
      titleLabel: pick('titleLabel', titleLabel),
      noteLabel: pick('noteLabel', noteLabel),
      noteHint: pick('noteHint', noteHint),
      noteRequired: pick('noteRequired', noteRequired),
      stillOnDevice: pick('stillOnDevice', stillOnDevice),
      upload: pick('upload', upload),
      uploading: pick('uploading', uploading),
      uploaded: pick('uploaded', uploaded),
      uploadFailed: pick('uploadFailed', uploadFailed),
      tabConsole: pick('tabConsole', tabConsole),
      tabNetwork: pick('tabNetwork', tabNetwork),
      tabRoutes: pick('tabRoutes', tabRoutes),
      tabErrors: pick('tabErrors', tabErrors),
      tabStorage: pick('tabStorage', tabStorage),
      tabSystem: pick('tabSystem', tabSystem),
      search: pick('search', search),
      clearSearch: pick('clearSearch', clearSearch),
      trackingOffBanner: pick('trackingOffBanner', trackingOffBanner),
      startTracking: pick('startTracking', startTracking),
      filterAll: pick('filterAll', filterAll),
      filterFailed: pick('filterFailed', filterFailed),
      filterPending: pick('filterPending', filterPending),
      newEntries: pick('newEntries', newEntries),
      socketOpen: pick('socketOpen', socketOpen),
      socketClosed: pick('socketClosed', socketClosed),
      chipDebug: pick('chipDebug', chipDebug),
      chipLog: pick('chipLog', chipLog),
      chipInfo: pick('chipInfo', chipInfo),
      chipWarn: pick('chipWarn', chipWarn),
      chipError: pick('chipError', chipError),
      selectedCount: pick('selectedCount', selectedCount),
      cancelSelection: pick('cancelSelection', cancelSelection),
      copyAll: pick('copyAll', copyAll),
      downloadTab: pick('downloadTab', downloadTab),
      downloadAll: pick('downloadAll', downloadAll),
      clear: pick('clear', clear),
      logsCleared: pick('logsCleared', logsCleared),
      nothingToCopy: pick('nothingToCopy', nothingToCopy),
      nothingToDownload: pick('nothingToDownload', nothingToDownload),
      copiedTab: pick('copiedTab', copiedTab),
      copiedLines: pick('copiedLines', copiedLines),
      tabFailed: pick('tabFailed', tabFailed),
      viewerOff: pick('viewerOff', viewerOff),
      consoleEmpty: pick('consoleEmpty', consoleEmpty),
      consoleNoMatch: pick('consoleNoMatch', consoleNoMatch),
      networkEmpty: pick('networkEmpty', networkEmpty),
      networkEmptyWrapped: pick('networkEmptyWrapped', networkEmptyWrapped),
      networkNoMatch: pick('networkNoMatch', networkNoMatch),
      errorsEmpty: pick('errorsEmpty', errorsEmpty),
      errorsNoMatch: pick('errorsNoMatch', errorsNoMatch),
      routesEmpty: pick('routesEmpty', routesEmpty),
      routesNoMatch: pick('routesNoMatch', routesNoMatch),
      emptyValue: pick('emptyValue', emptyValue),
      unnamed: pick('unnamed', unnamed),
      stack: pick('stack', stack),
      storageOff: pick('storageOff', storageOff),
      storageFailed: pick('storageFailed', storageFailed),
      storageReading: pick('storageReading', storageReading),
      storageEmpty: pick('storageEmpty', storageEmpty),
      storageNoMatch: pick('storageNoMatch', storageNoMatch),
      storageHeader: pick('storageHeader', storageHeader),
      storageHeaderOne: pick('storageHeaderOne', storageHeaderOne),
      storageHeaderMany: pick('storageHeaderMany', storageHeaderMany),
      refresh: pick('refresh', refresh),
      factsNotReady: pick('factsNotReady', factsNotReady),
      logspyMessages: pick('logspyMessages', logspyMessages),
      copyMessages: pick('copyMessages', copyMessages),
      messagesCopied: pick('messagesCopied', messagesCopied),
      noMessages: pick('noMessages', noMessages),
      systemNoMatch: pick('systemNoMatch', systemNoMatch),
      warning: pick('warning', warning),
      durationMs: pick('durationMs', durationMs),
      durationSeconds: pick('durationSeconds', durationSeconds),
      backToRequests: pick('backToRequests', backToRequests),
      copyCurl: pick('copyCurl', copyCurl),
      curlCopied: pick('curlCopied', curlCopied),
      copyRequest: pick('copyRequest', copyRequest),
      requestCopied: pick('requestCopied', requestCopied),
      copyBugReport: pick('copyBugReport', copyBugReport),
      bugReportCopied: pick('bugReportCopied', bugReportCopied),
      jsonTree: pick('jsonTree', jsonTree),
      jsonRaw: pick('jsonRaw', jsonRaw),
      searchBody: pick('searchBody', searchBody),
      bodyMatches: pick('bodyMatches', bodyMatches),
      general: pick('general', general),
      url: pick('url', url),
      method: pick('method', method),
      status: pick('status', status),
      timeTaken: pick('timeTaken', timeTaken),
      started: pick('started', started),
      kind: pick('kind', kind),
      madeBy: pick('madeBy', madeBy),
      failedAfter: pick('failedAfter', failedAfter),
      copyRequestBody: pick('copyRequestBody', copyRequestBody),
      copyResponseBody: pick('copyResponseBody', copyResponseBody),
      bodyCopied: pick('bodyCopied', bodyCopied),
      showAll: pick('showAll', showAll),
      error: pick('error', error),
      requestHeaders: pick('requestHeaders', requestHeaders),
      requestBody: pick('requestBody', requestBody),
      responseHeaders: pick('responseHeaders', responseHeaders),
      responseBody: pick('responseBody', responseBody),
      noHeaders: pick('noHeaders', noHeaders),
      noRequestBody: pick('noRequestBody', noRequestBody),
      noResponseBody: pick('noResponseBody', noResponseBody),
      waitingForResponse: pick('waitingForResponse', waitingForResponse),
      truncated: pick('truncated', truncated),
      bodyCut: pick('bodyCut', bodyCut),
      bodyCutUnknown: pick('bodyCutUnknown', bodyCutUnknown),
      badImage: pick('badImage', badImage),
      downloading: pick('downloading', downloading),
      downloadFailed: pick('downloadFailed', downloadFailed),
      saveFailed: pick('saveFailed', saveFailed),
      savedTo: pick('savedTo', savedTo),
      exportFailed: pick('exportFailed', exportFailed),
      lastRunTitle: pick('lastRunTitle', lastRunTitle),
      lastRunDetail: pick('lastRunDetail', lastRunDetail),
      lastRunUpload: pick('lastRunUpload', lastRunUpload),
      lastRunDiscard: pick('lastRunDiscard', lastRunDiscard),
      lastRunUploaded: pick('lastRunUploaded', lastRunUploaded),
      lastRunFailed: pick('lastRunFailed', lastRunFailed),
      downloadHar: pick('downloadHar', downloadHar),
      harEmpty: pick('harEmpty', harEmpty),
      messagesTitle: pick('messagesTitle', messagesTitle),
      messageSent: pick('messageSent', messageSent),
      messageReceived: pick('messageReceived', messageReceived),
      noWebSocketMessages: pick('noWebSocketMessages', noWebSocketMessages),
      messageCopied: pick('messageCopied', messageCopied),
      reportIssue: pick('reportIssue', reportIssue),
      reportIssueTitle: pick('reportIssueTitle', reportIssueTitle),
      reportIssueTitleHint: pick('reportIssueTitleHint', reportIssueTitleHint),
      reportIssueNote: pick('reportIssueNote', reportIssueNote),
      reportIssueNoteHint: pick('reportIssueNoteHint', reportIssueNoteHint),
      reportIssueSeverity: pick('reportIssueSeverity', reportIssueSeverity),
      severityLow: pick('severityLow', severityLow),
      severityMedium: pick('severityMedium', severityMedium),
      severityHigh: pick('severityHigh', severityHigh),
      severityCritical: pick('severityCritical', severityCritical),
      reportIssueIncludeScreenshot:
          pick('reportIssueIncludeScreenshot', reportIssueIncludeScreenshot),
      reportIssueSend: pick('reportIssueSend', reportIssueSend),
      reportIssueSending: pick('reportIssueSending', reportIssueSending),
      reportIssueSent: pick('reportIssueSent', reportIssueSent),
      reportIssueSentWithId: pick('reportIssueSentWithId', reportIssueSentWithId),
      reportIssueFailed: pick('reportIssueFailed', reportIssueFailed),
      reportIssueNoServer: pick('reportIssueNoServer', reportIssueNoServer),
      reportIssueScreenshotOff: pick('reportIssueScreenshotOff', reportIssueScreenshotOff),
      reportIssueTitleRequired: pick('reportIssueTitleRequired', reportIssueTitleRequired),
      annotatePen: pick('annotatePen', annotatePen),
      annotateBox: pick('annotateBox', annotateBox),
      annotateMask: pick('annotateMask', annotateMask),
      annotateClear: pick('annotateClear', annotateClear),
      annotateRetake: pick('annotateRetake', annotateRetake),
      undo: pick('undo', undo),
    );
  }
}
