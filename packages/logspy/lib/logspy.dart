/// LOGSPY: remote debugging for Flutter.
///
/// See the README for setup. The main entry points are [LogSpy.run],
/// [LogSpy.overlay] and [LogSpy.navigatorObserver].
library;

export 'src/capture/network/http_client.dart' show LogSpyHttpClient;
export 'src/capture/routes.dart' show LogSpyNavigatorObserver;
export 'src/core/config.dart'
    show LogSpyBuilder, LogSpyCapture, LogSpyConfig, LogSpyLevel, LogSpyTimeZone, LogSpyTracking;
export 'src/core/logspy.dart' show LogSpy;
export 'src/transport/socket.dart' show LogSpyConnection;
export 'src/ui/customization.dart'
    show LogSpyBuiltInItem, LogSpyButton, LogSpyButtonState, LogSpyMenuItem, LogSpyTab, LogSpyUi;
export 'src/ui/embedded_viewer.dart' show LogSpyViewer;
export 'src/ui/strings.dart' show LogSpyStrings;
export 'src/ui/theme.dart' show LogSpyTheme;
