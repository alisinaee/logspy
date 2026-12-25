import 'package:flutter/foundation.dart';

/// A file in a [LogSpyFormBody]: the field it is sent as, its name and its
/// size in bytes. The content is not recorded.
typedef LogSpyFormFile = ({String field, String? filename, int length});

/// A multipart form, as the body of `LogSpyIntegration.startRequest`.
///
/// Pass this and not your own text for the form. LOGSPY then knows where each
/// value ends, so a secret field is hidden as a whole, also when its value has
/// line breaks, `&` or `=` in it.
@immutable
class LogSpyFormBody {
  /// Creates a form.
  const LogSpyFormBody({this.fields = const [], this.files = const []});

  /// The text fields in order. A name may come more than once.
  final Iterable<MapEntry<String, String>> fields;

  /// The files in order.
  final Iterable<LogSpyFormFile> files;
}
