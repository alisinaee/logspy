// GENERATED CODE. DO NOT EDIT BY HAND.
// Copied by tool/gen_settings.dart from packages/logspy/lib/src/rules/body_limit.dart.
// Formatted here at 80 columns.
// ignore_for_file: curly_braces_in_flow_control_structures

/// How much of a body is kept, and how a longer one is cut.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

import 'capture.dart';

/// The limits for the bodies of one URL.
@immutable
class LogSpyBodyLimit {
  /// The limits [capture] has for [url].
  factory LogSpyBodyLimit(LogSpyCapture capture, String url) {
    var max = capture.maxBodyBytes;
    for (final MapEntry(:key, :value) in capture.urlLimits.entries) {
      if (url.contains(key)) {
        max = value;
        break;
      }
    }
    max = math.max(max, 0);
    return LogSpyBodyLimit._(
      max,
      math.max(math.min(capture.bodyPreviewBytes, max), 0),
    );
  }

  const LogSpyBodyLimit._(this.max, this.preview);

  /// A body up to this many bytes is kept whole, and no more is ever buffered.
  final int max;

  /// How much of a longer text body is kept. 0 keeps a note only.
  final int preview;
}

/// That a recorded body is only the start of the real one.
@immutable
class LogSpyCut {
  /// Creates the mark.
  const LogSpyCut(this.kept, this.total);

  /// Bytes of the text that is kept.
  final int kept;

  /// Bytes of the whole body, or null when that is not known.
  final int? total;

  /// The `requestTruncated` or `responseTruncated` field.
  Map<String, Object?> toWire() => {'kept': kept, 'total': total};

  /// `First 200 KB of 8.4 MB`.
  String get label {
    final all = total;
    return all == null
        ? 'First ${sizeText(kept)}'
        : 'First ${sizeText(kept)} of ${sizeText(all)}';
  }

  /// `12 B`, `200 KB`, `8.4 MB`.
  static String sizeText(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final mb = bytes >= 1024 * 1024;
    var number = (bytes / (mb ? 1024 * 1024 : 1024)).toStringAsFixed(1);
    if (number.endsWith('.0')) number = number.substring(0, number.length - 2);
    return '$number ${mb ? 'MB' : 'KB'}';
  }
}

/// The start of a body that was longer than LOGSPY buffers.
class LogSpyPartialBody {
  /// Creates it from the [head] that was buffered of [total] bytes.
  const LogSpyPartialBody(this.head, this.total);

  /// The first bytes.
  final List<int> head;

  /// The size of the whole body, or null when that is not known.
  final int? total;
}

/// The size of [text] in UTF-8.
int utf8Length(String text) {
  var length = 0;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    if (unit < 0x80) {
      length += 1;
    } else if (unit < 0x800) {
      length += 2;
    } else if (unit & 0xFC00 == 0xD800 &&
        i + 1 < text.length &&
        text.codeUnitAt(i + 1) & 0xFC00 == 0xDC00) {
      length += 4;
      i++;
    } else {
      length += 3;
    }
  }
  return length;
}

/// The start of [text] that fits in [max] bytes of UTF-8. A surrogate pair is
/// never split.
String utf8Prefix(String text, int max) {
  var length = 0;
  for (var i = 0; i < text.length; i++) {
    final unit = text.codeUnitAt(i);
    var size =
        unit < 0x80
            ? 1
            : unit < 0x800
            ? 2
            : 3;
    final pair =
        unit & 0xFC00 == 0xD800 &&
        i + 1 < text.length &&
        text.codeUnitAt(i + 1) & 0xFC00 == 0xDC00;
    if (pair) size = 4;
    if (length + size > max) return text.substring(0, i);
    length += size;
    if (pair) i++;
  }
  return text;
}

/// [bytes] without a UTF-8 sequence that is cut off at the end.
List<int> wholeUtf8(List<int> bytes) {
  var start = bytes.length - 1;
  while (start >= 0 &&
      start > bytes.length - 4 &&
      bytes[start] & 0xC0 == 0x80) {
    start--;
  }
  if (start < 0) return bytes;
  final lead = bytes[start];
  final size =
      lead >= 0xF0
          ? 4
          : lead >= 0xE0
          ? 3
          : lead >= 0xC0
          ? 2
          : 1;
  return start + size > bytes.length ? bytes.sublist(0, start) : bytes;
}

// Whitespace , ; & { } [ ] "
bool _isDelimiter(int c) =>
    c == 0x20 ||
    (c >= 0x09 && c <= 0x0d) ||
    c == 0x2c ||
    c == 0x3b ||
    c == 0x26 ||
    c == 0x7b ||
    c == 0x7d ||
    c == 0x5b ||
    c == 0x5d ||
    c == 0x22;

/// The longest unbroken run that [dropLastRun] takes for half a secret. A token
/// is shorter, even a JWT. A longer run is data, for example a long string
/// field or base64, and dropping it would empty the preview.
const int maxTokenRun = 4096;

/// [text], which was cut off, without what comes after its last delimiter, so
/// that half a secret never stays.
String dropLastRun(String text) {
  var end = text.length;
  while (end > 0 && !_isDelimiter(text.codeUnitAt(end - 1))) {
    end--;
  }
  if (text.length - end > maxTokenRun) return text;
  return text.substring(0, end);
}

/// Takes bytes and keeps the first [max] of them.
class CappedBytes implements Sink<List<int>> {
  /// Creates an empty buffer.
  CappedBytes(this.max);

  /// Most bytes kept.
  final int max;

  final BytesBuilder _kept = BytesBuilder();

  /// Bytes added, kept or not.
  int total = 0;

  /// Whether more was added than is kept.
  bool get isCut => total > max;

  @override
  void add(List<int> chunk) {
    total += chunk.length;
    final room = max - _kept.length;
    if (room <= 0) return;
    if (chunk.length <= room) {
      _kept.add(chunk);
    } else {
      _kept.add(
        chunk is Uint8List
            ? Uint8List.sublistView(chunk, 0, room)
            : chunk.sublist(0, room),
      );
    }
  }

  /// What was kept.
  Uint8List get bytes => _kept.toBytes();

  @override
  void close() {}
}

/// [value] as JSON, of which at most [max] bytes are built up in memory.
CappedBytes encodeJson(Object value, int max) {
  final out = CappedBytes(max);
  JsonUtf8Encoder(null, (Object? v) => '$v').startChunkedConversion(out)
    ..add(value)
    ..close();
  return out;
}
