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
export 'src/command.dart' show CommandReply;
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
export 'src/recording.dart' show LogspyRecording, Recording;
export 'src/report.dart' show buildBugReport;
export 'src/session.dart' show DeviceSession;
export 'src/text.dart' show oneLine, sanitize, sanitizeJson;
export 'src/views.dart'
    show
        consoleDisplay,
        consoleJson,
        requestDetailJson,
        requestJson,
        routeSteps;
export 'src/wait.dart' show WaitCondition, WaitMatch, waitForEvent;
