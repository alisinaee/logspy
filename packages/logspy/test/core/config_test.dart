import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/src/core/config.dart';

const plus0330 = LogSpyTimeZone.fixed(Duration(hours: 3, minutes: 30), 'UTC+03:30');

void main() {
  group('LogSpyTimeZone', () {
    test('a +03:30 zone converts a UTC time to +03:30', () {
      final utc = DateTime.utc(2024, 3, 10, 12, 0, 0);
      final local = plus0330.convert(utc);
      expect([local.year, local.month, local.day, local.hour, local.minute], [2024, 3, 10, 15, 30]);
      expect(plus0330.label, 'UTC+03:30');
      expect(plus0330.offset, const Duration(hours: 3, minutes: 30));
      expect(plus0330.isLocal, isFalse);
    });

    test('a +03:30 zone crosses midnight and month ends', () {
      final t = plus0330.convert(DateTime.utc(2024, 2, 29, 21, 0));
      expect([t.month, t.day, t.hour, t.minute], [3, 1, 0, 30]);
    });

    test('a +03:30 zone treats a non-UTC input by its instant', () {
      final instant = DateTime.utc(2024, 1, 1, 0, 0);
      final asLocal = instant.toLocal();
      final a = plus0330.convert(asLocal);
      final b = plus0330.convert(instant);
      expect(a.hour, b.hour);
      expect(a.minute, b.minute);
      expect(b.hour, 3);
      expect(b.minute, 30);
    });

    test('utc keeps the clock', () {
      final t = LogSpyTimeZone.utc.convert(DateTime.utc(2024, 1, 1, 8, 5));
      expect([t.hour, t.minute], [8, 5]);
      expect(LogSpyTimeZone.utc.label, 'UTC');
    });

    test('local follows the device', () {
      final utc = DateTime.utc(2024, 6, 1, 10);
      expect(LogSpyTimeZone.local.isLocal, isTrue);
      expect(LogSpyTimeZone.local.convert(utc), utc.toLocal());
      expect(LogSpyTimeZone.local.label, '');
    });

    test('fixed zones can have any offset, including negative', () {
      const ny = LogSpyTimeZone.fixed(Duration(hours: -5), 'EST');
      final t = ny.convert(DateTime.utc(2024, 1, 1, 3));
      expect([t.day, t.hour], [31, 22]);
    });
  });

  group('LogSpyConfig', () {
    test('canConnect needs enabled and a server', () {
      expect(const LogSpyConfig(enabled: true, server: 'h:1').canConnect, isTrue);
      expect(const LogSpyConfig(enabled: false, server: 'h:1').canConnect, isFalse);
      expect(const LogSpyConfig(enabled: true, server: '').canConnect, isFalse);
      expect(const LogSpyConfig(enabled: true, server: '   ').canConnect, isFalse);
      expect(LogSpyConfig.disabled.canConnect, isFalse);
    });

    test('defaults', () {
      const c = LogSpyConfig(enabled: true, server: 'h');
      expect(c.project, 'default');
      expect(c.ssl, isNull);
      expect(c.secret, isNull);
      expect(c.timeZone, LogSpyTimeZone.local);
      expect(c.showFloatingButton, isTrue);
      expect(c.capture.print, isTrue);
      expect(c.capture.maxBodyBytes, 2 * 1024 * 1024);
    });

    test('fromEnvironment is off without dart-defines', () {
      final c = LogSpyConfig.fromEnvironment();
      expect(c.enabled, isFalse);
      expect(c.project, 'default');
      expect(c.canConnect, isFalse);
    });

    test('copyWith replaces fields and keeps the rest', () {
      const c = LogSpyConfig(enabled: true, server: 'h', project: 'p', secret: 's', title: 't');
      final d = c.copyWith(server: 'other', ssl: true, timeZone: plus0330);
      expect(d.server, 'other');
      expect(d.ssl, isTrue);
      expect(d.timeZone, plus0330);
      expect(d.project, 'p');
      expect(d.secret, 's');
      expect(d.title, 't');
      expect(d.enabled, isTrue);
    });
  });
}
