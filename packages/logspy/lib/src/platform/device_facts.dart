/// App and device facts for the System tab.
///
/// On the web they are read from the browser directly. device_info_plus,
/// package_info_plus and share_plus reach `dart:io` there, which would keep
/// LOGSPY from being WASM-ready.
library;

export 'device_facts_stub.dart'
    if (dart.library.io) 'device_facts_io.dart'
    if (dart.library.js_interop) 'device_facts_web.dart';
