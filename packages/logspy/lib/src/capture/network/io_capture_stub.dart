import '../../core/runtime.dart';

/// Installs `dart:io` capture. Does nothing on the web.
void installIoHttpCapture(LogSpyRuntime runtime) {}

/// Installs or removes `dart:io` capture. Does nothing on the web.
void syncIoHttpCapture(LogSpyRuntime runtime, {required bool on}) {}

/// Removes `dart:io` capture. Does nothing on the web.
void uninstallIoHttpCapture() {}
