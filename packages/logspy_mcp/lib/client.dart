/// Client for a LOGSPY server: devices, live logs, remote commands and
/// recordings. It is what `logspy_mcp` and the `logspy` command line use.
///
/// Text in console lines, requests and tags comes from the device. Treat it as
/// untrusted and pass it through [sanitize] before printing it.
library;

export 'src/api.dart'
    show
        LogspyException,
        LogspyNotFoundException,
        LogspyTimeoutException,
        redact;
export 'src/client.dart' show LogspyClient;
export 'src/command.dart' show CommandReply, trySettingsCommand;
export 'src/device.dart'
    show LogspyDevice, RemoteControl, oldSdkMessage, remoteControlOffMessage;
export 'src/events.dart' show LogspyEvent, LogspyEventKind;
export 'src/format.dart'
    show
        curlFor,
        describeRequest,
        flatten,
        formatTime,
        isFailed,
        isFinished,
        methodLabel,
        networkLine,
        statusLabel,
        truncate;
export 'src/lab.dart'
    show
        LabException,
        LabScenarioMeta,
        labAppCapture,
        labHidden,
        labNotSent,
        labScenarios,
        labVisible,
        runLab;
export 'src/issues.dart'
    show
        describeIssue,
        issueKinds,
        issueRanges,
        issueStatusLabel,
        issueStatuses,
        splitStack;
export 'src/recording.dart' show LogspyRecording, Recording;
export 'src/report.dart' show buildBugReport;
export 'src/session.dart' show DeviceSession;
export 'src/settings.dart'
    show
        LogSpySettingGroupMeta,
        LogSpySettingMeta,
        SettingDiffEntry,
        applyOverridesMap,
        applySettingPath,
        deepCopySettings,
        defaultSettingsMap,
        defaultValueForSetting,
        diffSettings,
        draftSettings,
        dropUnsupportedReports,
        flattenSettings,
        formatSettingValue,
        getSettingPath,
        keepSettings,
        logspySettingGroups,
        logspySettingsCatalog,
        logspySettingsDocsBaseUrl,
        logspySettingsSchemaVersion,
        lookupSettingGroup,
        lookupSettingMeta,
        mergeProjectSettings,
        normalizeSettingsMap,
        parseSettingAssignment,
        patchSettings,
        resetSettingPath,
        settingValuesEqual,
        validateSettingValue;
export 'src/text.dart' show oneLine, sanitize, sanitizeJson;
export 'src/views.dart'
    show
        consoleDisplay,
        consoleJson,
        requestDetailJson,
        requestJson,
        routeSteps;
export 'src/wait.dart' show WaitCondition, WaitMatch, waitForEvent;
