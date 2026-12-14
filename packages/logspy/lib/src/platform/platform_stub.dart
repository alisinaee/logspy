/// Lower-case OS name: android, ios, macos, windows, linux, fuchsia.
String get osName => 'unknown';

/// Best-effort OS version, digits and dots only.
String get osVersion => '';

/// Whether this is a web build.
bool get isWeb => false;

/// Whether the page is served over https (web only).
bool get pageIsHttps => false;

/// The page address (web) or an empty string.
String get pageUrl => '';

/// The browser user agent (web) or the Dart runtime version.
String get runtimeDescription => '';

/// zlib-compressed bytes, or null where compression is unavailable.
List<int>? zlibDeflate(List<int> bytes) => null;

/// Starts a browser download (web). Returns false elsewhere.
bool browserDownload(String fileName, String content, String mimeType) => false;

/// Writes [content] to the user's Downloads folder (desktop). Returns the
/// path, or null when that is not possible.
String? saveToDownloads(String fileName, String content) => null;
