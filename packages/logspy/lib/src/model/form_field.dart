/// A field of a recorded multipart form.
class LogSpyFormField {
  /// A text field.
  const LogSpyFormField(this.name, this.value) : size = null;

  /// A file with its [value] as the file name, or an empty one.
  const LogSpyFormField.file(this.name, this.value, int this.size);

  /// The name of the field.
  final String name;

  /// The text, or the name of the file.
  final String value;

  /// The size of the file in bytes. Null for a text field.
  final int? size;

  /// The pair the panel reads.
  List<String> toWire() => [
        name,
        if (size == null)
          value
        else
          '(file ${value.isEmpty ? '' : 'name="${value.replaceAll('"', '%22')}" '}size=$size)',
      ];

  /// The line people read: `name=text` or `name=@photo.png (12 bytes)`.
  @override
  String toString() =>
      size == null ? '$name=$value' : '$name=@${value.isEmpty ? 'file' : value} ($size bytes)';

  static final RegExp _line = RegExp(r'^([^=\r\n]{1,128})=(.*)$');
  static final RegExp _file = RegExp(r'^@(.*) \((\d+) bytes\)$');

  /// The fields back from their lines. A line that names no field goes on with
  /// the one before.
  static List<LogSpyFormField> parse(String text) {
    final out = <LogSpyFormField>[];
    for (final line in text.split('\n')) {
      final match = _line.firstMatch(line);
      if (match == null) {
        if (out.isEmpty) continue;
        out.add(LogSpyFormField(out.last.name, '${out.removeLast().value}\n$line'));
        continue;
      }
      final file = _file.firstMatch(match[2]!);
      out.add(file == null
          ? LogSpyFormField(match[1]!, match[2]!)
          : LogSpyFormField.file(match[1]!, file[1]!, int.parse(file[2]!)));
    }
    return out;
  }
}
