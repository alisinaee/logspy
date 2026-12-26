import 'dart:io';

/// Returns process RSS in bytes on native platforms.
int? currentRssBytes() {
  try {
    return ProcessInfo.currentRss;
  } catch (_) {
    return null;
  }
}
