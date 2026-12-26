// What goes into a report: limits, names and scrubbing. No bodies, headers,
// storage values or secrets ever get in here.
// ignore_for_file: public_member_api_docs
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../format/scrubber.dart';
import '../format/text.dart';

const int maxType = 200;
const int maxMessage = 4000;
const int maxStack = 32000;
const int maxUrl = 2000;
const int maxRoute = 500;
const int maxCrumbText = 500;
const int maxCrumbs = 50;
const int maxName = 200;

/// [value] as valid text of at most [max] characters.
String clip(String value, int max) => wellFormed(cutText(value, max));

/// [event] with [rules] applied once more, for rules that arrived after it was
/// recorded.
Map<String, Object?> scrubEvent(Map<String, Object?> event, LogSpyScrubber rules) {
  String? text(Object? value, int max) => value is String ? clip(rules.console(value), max) : null;
  final request = event['request'];
  final crumbs = event['crumbs'];
  return {
    ...event,
    if (event['type'] != null) 'type': text(event['type'], maxType),
    if (event['message'] != null) 'message': text(event['message'], maxMessage),
    if (event['stack'] != null) 'stack': text(event['stack'], maxStack),
    if (event['route'] != null) 'route': text(event['route'], maxRoute),
    if (event['screenshotCaption'] != null)
      'screenshotCaption': text(event['screenshotCaption'], maxCrumbText),
    if (request is Map)
      'request': {
        ...request,
        'url': scrubUrl('${request['url']}', rules),
        'statusText': text(request['statusText'], maxName),
      },
    if (crumbs is List)
      'crumbs': [
        for (final crumb in crumbs)
          if (crumb is Map) {...crumb, 'text': text(crumb['text'], maxCrumbText)},
      ],
  };
}

/// An address with its secrets hidden.
String scrubUrl(String url, LogSpyScrubber rules) {
  final parsed = Uri.tryParse(url);
  return clip(parsed == null ? rules.text(url) : rules.url(parsed).toString(), maxUrl);
}

/// The name of the error's class, from the object itself; null when it is only
/// a text, or when the build has shortened the names.
String? errorTypeOf(Object? error) {
  // Dart's own classes by test: release and obfuscated builds rename them.
  switch (error) {
    case null || String() || num() || bool():
      return null;
    case StateError():
      return 'StateError';
    case RangeError():
      return 'RangeError';
    case ArgumentError():
      return 'ArgumentError';
    case FlutterError():
      return 'FlutterError';
    case AssertionError():
      return 'AssertionError';
    case NoSuchMethodError():
      return 'NoSuchMethodError';
    case TypeError():
      return 'TypeError';
    case UnimplementedError():
      return 'UnimplementedError';
    case UnsupportedError():
      return 'UnsupportedError';
    case ConcurrentModificationError():
      return 'ConcurrentModificationError';
    case StackOverflowError():
      return 'StackOverflowError';
    case OutOfMemoryError():
      return 'OutOfMemoryError';
    case FormatException():
      return 'FormatException';
    case TimeoutException():
      return 'TimeoutException';
    case PlatformException():
      return 'PlatformException';
    case MissingPluginException():
      return 'MissingPluginException';
  }
  try {
    var name = error.runtimeType.toString();
    while (name.startsWith('_')) {
      name = name.substring(1);
    }
    return name.isEmpty || name.startsWith('minified:') ? null : name;
  } catch (_) {
    return null;
  }
}

final RegExp _named = RegExp(r'^\s*(?:Unhandled Exception:\s*)?(\w*(?:Error|Exception|Failure))\b');

/// The type of an error of which only the text is known.
String errorTypeFromText(String message) {
  final start = message.length > 300 ? message.substring(0, 300) : message;
  if (start.startsWith('Bad state:')) return 'StateError';
  return _named.firstMatch(start)?[1] ?? 'Error';
}

final Random _random = _secure();

Random _secure() {
  try {
    return Random.secure();
  } catch (_) {
    return Random();
  }
}

/// A random UUID (version 4).
String uuid() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}
