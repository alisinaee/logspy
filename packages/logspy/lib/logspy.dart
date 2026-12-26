/// LOGSPY: remote debugging for Flutter.
///
/// See the README for setup. The main entry points are [LogSpy.run],
/// [LogSpy.overlay] and [LogSpy.navigatorObserver].
library;

export 'src/capture/network/http_client.dart' show LogSpyHttpClient;
export 'src/capture/network/mock.dart' show LogSpyMockRule;
export 'src/capture/network/websocket_channel.dart' show LogSpyWebSocketChannel;
export 'src/capture/routes.dart' show LogSpyNavigatorObserver;
export 'src/capture/storage.dart' show LogSpyAsyncSharedPreferencesProvider, LogSpyStorageProvider;
export 'src/core/config.dart'
    show
        LogSpyBuilder,
        LogSpyCapture,
        LogSpyConfig,
        LogSpyLevel,
        LogSpyPattern,
        LogSpyRedactor,
        LogSpyTimeZone,
        LogSpyTracking;
export 'src/core/logspy.dart' show LogSpy;
export 'src/core/remote_settings.dart' show LogSpyRemoteSettings;
export 'src/recording/last_run.dart' show LogSpyLastRun;
export 'src/recording/test_bundle.dart' show LogSpyTestBundle;
export 'src/reports/reporter.dart' show LogSpyIssueReportResult;
export 'src/transport/socket.dart' show LogSpyConnection;
export 'src/ui/customization.dart'
    show LogSpyBuiltInItem, LogSpyButton, LogSpyButtonState, LogSpyMenuItem, LogSpyTab, LogSpyUi;
export 'src/ui/embedded_viewer.dart' show LogSpyViewer;
export 'src/ui/mask.dart' show LogSpyMask;
export 'src/ui/strings.dart' show LogSpyStrings;
export 'src/ui/theme.dart' show LogSpyTheme;
