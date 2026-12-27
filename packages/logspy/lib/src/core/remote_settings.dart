/// Remote settings fetched from `GET /api/v1/settings`.
///
/// What the app's own code limits, the panel cannot open. Everything else the
/// panel decides. The capture and privacy rules are in `rules/merge.dart`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../format/text.dart';
import '../rules/merge.dart';
import '../ui/customization.dart';
import '../ui/theme.dart';
import 'config.dart';
import 'policy.dart';
import 'remote_settings_schema.g.dart' show logspyStringDefaults;

export '../rules/merge.dart' show LogSpyRemoteCapture, LogSpyRemotePrivacy;

/// Tracking and control overrides inside [LogSpyRemoteSettings].
@immutable
class LogSpyRemoteTracking {
  /// Creates tracking overrides.
  const LogSpyRemoteTracking({
    this.mode,
    this.keepLastRun,
    this.remoteControl,
    this.timeZone,
    this.title,
  });

  /// No tracking overrides.
  static const LogSpyRemoteTracking empty = LogSpyRemoteTracking();

  /// Override for tracking mode (`always` or `on-demand`).
  final LogSpyTracking? mode;

  /// Override for keeping the last run on disk (next start).
  final bool? keepLastRun;

  /// Override for remote control (never re-enables app `false`).
  final bool? remoteControl;

  /// Override for on-device timestamp zone.
  final LogSpyTimeZone? timeZone;

  /// Label of the device in the panel's list.
  final String? title;

  LogSpyRemoteTracking _overlaid(LogSpyRemoteTracking draft) => LogSpyRemoteTracking(
        mode: mode == LogSpyTracking.onDemand ? mode : draft.mode ?? mode,
        keepLastRun: draft.keepLastRun ?? keepLastRun,
        remoteControl: remoteControl == false ? false : draft.remoteControl ?? remoteControl,
        timeZone: draft.timeZone ?? timeZone,
        title: draft.title ?? title,
      );

  /// Whether no tracking override is set.
  bool get isEmpty =>
      mode == null &&
      keepLastRun == null &&
      remoteControl == null &&
      timeZone == null &&
      title == null;

  /// Whether this equals [other] field by field.
  bool sameAs(LogSpyRemoteTracking other) =>
      mode == other.mode &&
      keepLastRun == other.keepLastRun &&
      remoteControl == other.remoteControl &&
      title == other.title &&
      _sameTimeZone(timeZone, other.timeZone);

  /// JSON representation matching the server wire format.
  Map<String, Object?> toJson() => {
        'mode': switch (mode) {
          LogSpyTracking.always => 'always',
          LogSpyTracking.onDemand => 'on-demand',
          null => null,
        },
        'keepLastRun': keepLastRun,
        'remoteControl': remoteControl,
        'timeZone': timeZone == null ? null : _formatTimeZone(timeZone!),
        'title': title,
      };
}

/// Floating button and viewer UI overrides inside [LogSpyRemoteSettings].
@immutable
class LogSpyRemoteUi {
  /// Creates UI overrides.
  const LogSpyRemoteUi({
    this.showButton,
    this.title,
    this.followAppTheme,
    this.openWithTwoFingerHold,
    this.buttonLabel,
    this.buttonSize,
    this.buttonIdleOpacity,
    this.buttonAlignment,
    this.tabs,
    this.hiddenMenuItems = const {},
  });

  /// No UI overrides.
  static const LogSpyRemoteUi empty = LogSpyRemoteUi();

  /// Override for floating button visibility.
  final bool? showButton;

  /// Override for sheet and viewer title.
  final String? title;

  /// Override for following the host app's `ColorScheme`.
  final bool? followAppTheme;

  /// Override for opening the viewer with a two-finger hold.
  final bool? openWithTwoFingerHold;

  /// Override for the floating button text label.
  final String? buttonLabel;

  /// Override for the floating button diameter in logical pixels.
  final double? buttonSize;

  /// Override for the floating button idle opacity.
  final double? buttonIdleOpacity;

  /// Override for the initial floating button alignment.
  final AlignmentGeometry? buttonAlignment;

  /// Override for built-in viewer tabs and their display order.
  final List<LogSpyTab>? tabs;

  /// Extra built-in sheet items to hide.
  final Set<LogSpyBuiltInItem> hiddenMenuItems;

  LogSpyRemoteUi _overlaid(LogSpyRemoteUi draft) => LogSpyRemoteUi(
        showButton: draft.showButton ?? showButton,
        title: draft.title ?? title,
        followAppTheme: draft.followAppTheme ?? followAppTheme,
        openWithTwoFingerHold: draft.openWithTwoFingerHold ?? openWithTwoFingerHold,
        buttonLabel: draft.buttonLabel ?? buttonLabel,
        buttonSize: draft.buttonSize ?? buttonSize,
        buttonIdleOpacity: draft.buttonIdleOpacity ?? buttonIdleOpacity,
        buttonAlignment: draft.buttonAlignment ?? buttonAlignment,
        tabs: draft.tabs ?? tabs,
        hiddenMenuItems: {...hiddenMenuItems, ...draft.hiddenMenuItems},
      );

  /// Whether no button appearance override is set.
  bool get _hasButton =>
      buttonLabel != null ||
      buttonSize != null ||
      buttonIdleOpacity != null ||
      buttonAlignment != null;

  /// Whether no UI override is set.
  bool get isEmpty =>
      showButton == null &&
      title == null &&
      followAppTheme == null &&
      openWithTwoFingerHold == null &&
      !_hasButton &&
      tabs == null &&
      hiddenMenuItems.isEmpty;

  /// Whether this equals [other] field by field.
  bool sameAs(LogSpyRemoteUi other) =>
      showButton == other.showButton &&
      title == other.title &&
      followAppTheme == other.followAppTheme &&
      openWithTwoFingerHold == other.openWithTwoFingerHold &&
      buttonLabel == other.buttonLabel &&
      buttonSize == other.buttonSize &&
      buttonIdleOpacity == other.buttonIdleOpacity &&
      buttonAlignment == other.buttonAlignment &&
      _sameTabs(tabs, other.tabs) &&
      setEquals(hiddenMenuItems, other.hiddenMenuItems);

  /// JSON representation matching the server wire format.
  Map<String, Object?> toJson() => {
        'showButton': showButton,
        'title': title,
        'followAppTheme': followAppTheme,
        'openWithTwoFingerHold': openWithTwoFingerHold,
        'button': {
          'label': buttonLabel,
          'size': buttonSize,
          'idleOpacity': buttonIdleOpacity,
          'alignment': buttonAlignment == null ? null : _formatAlignment(buttonAlignment!),
        },
        'tabs': tabs == null ? null : [for (final t in tabs!) t.id],
        'hiddenMenuItems': [for (final item in hiddenMenuItems) item.name],
      };
}

/// Theme overrides inside [LogSpyRemoteSettings].
@immutable
class LogSpyRemoteTheme {
  /// Creates theme overrides.
  const LogSpyRemoteTheme({
    this.preset,
    this.accent,
    this.radius,
    this.fontFamily,
    this.monoFontFamily,
    this.colors = const {},
  });

  /// No theme overrides.
  static const LogSpyRemoteTheme empty = LogSpyRemoteTheme();

  /// Base palette preset: `'dark'`, `'light'`, or `'app'`.
  final String? preset;

  /// Brand accent color parsed from `#RRGGBB`.
  final Color? accent;

  /// Corner radius override in logical pixels.
  final double? radius;

  /// UI font family override.
  final String? fontFamily;

  /// Monospace font family override.
  final String? monoFontFamily;

  /// Colours of [LogSpyTheme] by field name; `accent` here beats [accent].
  final Map<String, Color> colors;

  /// The names [colors] can have.
  static const List<String> colorNames = [
    'background',
    'card',
    'popover',
    'muted',
    'foreground',
    'mutedForeground',
    'border',
    'accent',
    'accentForeground',
    'accentText',
    'success',
    'warning',
    'destructive',
    'info',
  ];

  Color? get _accent => colors['accent'] ?? accent;

  /// [theme] with [colors] in place of its own.
  LogSpyTheme paint(LogSpyTheme theme) => colors.isEmpty
      ? theme
      : theme.copyWith(
          background: colors['background'],
          card: colors['card'],
          popover: colors['popover'],
          muted: colors['muted'],
          foreground: colors['foreground'],
          mutedForeground: colors['mutedForeground'],
          border: colors['border'],
          accent: colors['accent'],
          accentForeground: colors['accentForeground'],
          accentText: colors['accentText'],
          success: colors['success'],
          warning: colors['warning'],
          destructive: colors['destructive'],
          info: colors['info'],
        );

  LogSpyRemoteTheme _overlaid(LogSpyRemoteTheme draft) => LogSpyRemoteTheme(
        preset: draft.preset ?? preset,
        accent: draft.accent ?? accent,
        radius: draft.radius ?? radius,
        fontFamily: draft.fontFamily ?? fontFamily,
        monoFontFamily: draft.monoFontFamily ?? monoFontFamily,
        colors: {
          // A draft accent beats the published one in either place.
          for (final e in colors.entries)
            if (e.key != 'accent' || draft.accent == null) e.key: e.value,
          ...draft.colors,
        },
      );

  /// Whether any style field besides [preset] is set.
  bool get _hasStyle =>
      accent != null ||
      radius != null ||
      fontFamily != null ||
      monoFontFamily != null ||
      colors.isNotEmpty;

  /// Whether no theme override is set.
  bool get isEmpty => preset == null && !_hasStyle;

  /// Whether this equals [other] field by field.
  bool sameAs(LogSpyRemoteTheme other) =>
      preset == other.preset &&
      accent == other.accent &&
      radius == other.radius &&
      fontFamily == other.fontFamily &&
      monoFontFamily == other.monoFontFamily &&
      mapEquals(colors, other.colors);

  /// JSON representation matching the server wire format.
  Map<String, Object?> toJson() => {
        'preset': preset,
        'accent': accent == null ? null : _formatColor(accent!),
        'radius': radius,
        'fontFamily': fontFamily,
        'monoFontFamily': monoFontFamily,
        'colors': {for (final e in colors.entries) e.key: _formatColor(e.value)},
      };
}

/// String and text-direction overrides inside [LogSpyRemoteSettings].
@immutable
class LogSpyRemoteStrings {
  /// Creates string overrides.
  const LogSpyRemoteStrings({
    this.textDirection,
    this.overrides = const {},
    this.terms = const {},
  });

  /// No string overrides.
  static const LogSpyRemoteStrings empty = LogSpyRemoteStrings();

  /// Explicit layout direction (`ltr` or `rtl`); null follows the app.
  final TextDirection? textDirection;

  /// `LogSpyStrings` texts by field name.
  final Map<String, String> overrides;

  /// Vocabulary term translations merged with `LogSpyStrings.terms`.
  final Map<String, String> terms;

  LogSpyRemoteStrings _overlaid(LogSpyRemoteStrings draft) => LogSpyRemoteStrings(
        textDirection: draft.textDirection ?? textDirection,
        overrides: {...overrides, ...draft.overrides},
        terms: {...terms, ...draft.terms},
      );

  /// Whether no string override is set.
  bool get isEmpty => textDirection == null && overrides.isEmpty && terms.isEmpty;

  /// Whether this equals [other] field by field.
  bool sameAs(LogSpyRemoteStrings other) =>
      textDirection == other.textDirection &&
      mapEquals(overrides, other.overrides) &&
      mapEquals(terms, other.terms);

  /// JSON representation matching the server wire format.
  Map<String, Object?> toJson() => {
        'textDirection': switch (textDirection) {
          TextDirection.ltr => 'ltr',
          TextDirection.rtl => 'rtl',
          null => null,
        },
        'overrides': Map<String, String>.from(overrides),
        'terms': Map<String, String>.from(terms),
      };
}

/// What the server stores of this device's errors and failed requests.
@immutable
class LogSpyRemoteReports {
  /// Creates report settings.
  const LogSpyRemoteReports({
    this.errors,
    this.requests,
    this.autoScreenshot,
    this.breadcrumbs,
  });

  /// Nothing set: reports are off.
  static const LogSpyRemoteReports empty = LogSpyRemoteReports();

  /// Whether errors are stored.
  final bool? errors;

  /// Whether failed requests are stored.
  final bool? requests;

  /// Whether a masked screenshot is attached when an issue is reported.
  final bool? autoScreenshot;

  /// How many steps before an error go along, 0 to 50; 20 when null.
  final int? breadcrumbs;

  // A draft can switch reports off, never on: it must not make the server
  // store what the published settings do not.
  LogSpyRemoteReports _overlaid(LogSpyRemoteReports draft) => LogSpyRemoteReports(
        errors: errors == true ? draft.errors ?? errors : errors,
        requests: requests == true ? draft.requests ?? requests : requests,
        autoScreenshot:
            autoScreenshot == true ? draft.autoScreenshot ?? autoScreenshot : autoScreenshot,
        breadcrumbs: draft.breadcrumbs ?? breadcrumbs,
      );

  /// Whether no report setting is set.
  bool get isEmpty =>
      errors == null && requests == null && autoScreenshot == null && breadcrumbs == null;

  /// Whether this equals [other] field by field.
  bool sameAs(LogSpyRemoteReports other) =>
      errors == other.errors &&
      requests == other.requests &&
      autoScreenshot == other.autoScreenshot &&
      breadcrumbs == other.breadcrumbs;

  /// JSON representation matching the server wire format.
  Map<String, Object?> toJson() => {
        'errors': errors,
        'requests': requests,
        'autoScreenshot': autoScreenshot,
        'breadcrumbs': breadcrumbs,
      };
}

/// Remote settings returned by `GET /api/v1/settings?project=<project>`.
@immutable
class LogSpyRemoteSettings {
  const LogSpyRemoteSettings._({
    this.version = 0,
    this.updatedAt,
    this.note,
    this.privacy = LogSpyRemotePrivacy.empty,
    this.capture = LogSpyRemoteCapture.empty,
    this.tracking = LogSpyRemoteTracking.empty,
    this.ui = LogSpyRemoteUi.empty,
    this.theme = LogSpyRemoteTheme.empty,
    this.strings = LogSpyRemoteStrings.empty,
    this.reports = LogSpyRemoteReports.empty,
    this.ignored = const [],
  });

  /// Empty settings when none have been loaded or saved on the server.
  static const LogSpyRemoteSettings none = LogSpyRemoteSettings._();

  /// SharedPreferences key used to cache remote settings on the device.
  static const String prefsKey = 'logspy.remote_settings.v1';

  /// Longest server response body read in bytes.
  static const int maxAnswer = 1024 * 1024;

  /// Timeout for fetching settings from the server.
  static const Duration timeout = Duration(seconds: 5);

  static const int _maxTitleLen = 48;
  static const int _maxTrackingTitleLen = 60;
  static const int _maxButtonLabelLen = 6;
  static const double _minButtonSize = 36.0;
  static const double _maxButtonSize = 80.0;
  static const double _minIdleOpacity = 0.1;
  static const double _maxIdleOpacity = 1.0;
  static const double _minRadius = 0.0;
  static const double _maxRadius = 24.0;
  static const int _maxFontFamilyLen = 64;
  static const int _maxOverrides = 250;
  static const int _maxOverrideValueLen = 500;
  static const int _maxTerms = 40;
  static const int _maxTermKeyLen = 64;
  static const int _maxTermValueLen = 80;

  static final RegExp _timeZoneOffset = RegExp(r'^UTC([+-])(\d{2}):(\d{2})$');
  static final RegExp _hexColor = RegExp(r'^#[0-9A-Fa-f]{6}$');

  static const Map<String, Alignment> _alignments = {
    'right-top': Alignment.topRight,
    'right-center': Alignment.centerRight,
    'right-bottom': Alignment.bottomRight,
    'left-top': Alignment.topLeft,
    'left-center': Alignment.centerLeft,
    'left-bottom': Alignment.bottomLeft,
  };

  static const Map<String, LogSpyTab> _builtInTabs = {
    'console': LogSpyTab.console,
    'network': LogSpyTab.network,
    'routes': LogSpyTab.routes,
    'errors': LogSpyTab.errors,
    'storage': LogSpyTab.storage,
    'system': LogSpyTab.system,
  };

  static final Map<String, LogSpyBuiltInItem> _builtInMenuItems = {
    for (final item in LogSpyBuiltInItem.values) item.name: item,
  };

  /// Settings revision number; 0 when no revision has been saved.
  final int version;

  /// Server ISO timestamp of the revision, when provided.
  final String? updatedAt;

  /// Optional admin note attached to the revision.
  final String? note;

  /// Privacy rules and body size caps.
  final LogSpyRemotePrivacy privacy;

  /// Capture channel toggles and ignored URLs.
  final LogSpyRemoteCapture capture;

  /// Tracking mode, crash retention, remote control and time zone.
  final LogSpyRemoteTracking tracking;

  /// Floating button and viewer layout overrides.
  final LogSpyRemoteUi ui;

  /// Palette, accent, corner radius and font overrides.
  final LogSpyRemoteTheme theme;

  /// Text direction, UI label overrides and vocabulary terms.
  final LogSpyRemoteStrings strings;

  /// Which reports the server stores.
  final LogSpyRemoteReports reports;

  /// Keys of the answer that were not known or not valid, and so left out.
  final List<String> ignored;

  /// The settings in a draft of `/settings try`: the JSON of `settings` in the
  /// server's store. What is not valid is left out and named in [ignored].
  static LogSpyRemoteSettings parseDraft(Map<Object?, Object?> draft) =>
      _parseData({'version': 0, 'settings': draft}) ?? none;

  /// These settings with [draft] on top. The draft decides the look; what
  /// these settings restrict, it cannot open.
  LogSpyRemoteSettings overlaid(LogSpyRemoteSettings draft) => LogSpyRemoteSettings._(
        version: version,
        updatedAt: updatedAt,
        note: note,
        privacy: privacy.overlaid(draft.privacy),
        capture: capture.overlaid(draft.capture),
        tracking: tracking._overlaid(draft.tracking),
        ui: ui._overlaid(draft.ui),
        theme: theme._overlaid(draft.theme),
        strings: strings._overlaid(draft.strings),
        reports: reports._overlaid(draft.reports),
      );

  /// Parses the server envelope `{success: true, data: {version, settings: {...}}}`.
  ///
  /// Invalid entries are ignored. Returns null when the envelope itself is invalid.
  static LogSpyRemoteSettings? parse(Object? answer) {
    if (answer is! Map || answer['success'] != true) return null;
    return _parseData(answer['data']);
  }

  /// Restores cached settings from [toJson] output (or a full server envelope).
  static LogSpyRemoteSettings? fromJson(Object? json) {
    if (json is! Map) return null;
    if (json.containsKey('success')) return parse(json);
    return _parseData(json);
  }

  /// Serializes these settings for caching under [prefsKey].
  Map<String, Object?> toJson() => {
        'version': version,
        'updatedAt': updatedAt,
        'note': note,
        'settings': {
          'privacy': privacy.toJson(),
          'capture': capture.toJson(),
          'tracking': tracking.toJson(),
          'ui': ui.toJson(),
          'theme': theme.toJson(),
          'strings': strings.toJson(),
          'reports': reports.toJson(),
        },
      };

  static LogSpyRemoteSettings? _parseData(Object? data) {
    if (data is! Map) return null;
    final version = data['version'];
    if (version is! int || version < 0) return null;
    final rawSettings = data['settings'];
    if (rawSettings == null && version == 0) return none;
    if (rawSettings is! Map) return null;
    final updatedAt = data['updatedAt'];
    final note = data['note'];
    final parsed = LogSpyRemoteSettings._(
      version: version,
      updatedAt: updatedAt is String && updatedAt.isNotEmpty ? updatedAt : null,
      note: note is String && note.isNotEmpty ? note : null,
      privacy: LogSpyRemotePrivacy.parse(rawSettings['privacy']),
      capture: LogSpyRemoteCapture.parse(rawSettings['capture']),
      tracking: _parseTracking(rawSettings['tracking']),
      ui: _parseUi(rawSettings['ui']),
      theme: _parseTheme(rawSettings['theme']),
      strings: _parseStrings(rawSettings['strings']),
      reports: _parseReports(rawSettings['reports']),
    );
    final ignored = <String>[];
    _findIgnored(rawSettings, parsed.toJson()['settings'], '', ignored);
    return ignored.isEmpty ? parsed : parsed._withIgnored(ignored);
  }

  LogSpyRemoteSettings _withIgnored(List<String> ignored) => LogSpyRemoteSettings._(
        version: version,
        updatedAt: updatedAt,
        note: note,
        privacy: privacy,
        capture: capture,
        tracking: tracking,
        ui: ui,
        theme: theme,
        strings: strings,
        reports: reports,
        ignored: List.unmodifiable(ignored),
      );

  static const int _maxIgnored = 20;

  // What is in [raw] and did not get into [kept], which has every known key.
  static void _findIgnored(Object? raw, Object? kept, String path, List<String> out) {
    void add(String key) {
      if (out.length < _maxIgnored) out.add(wellFormed(cutText(key, 100)));
    }

    if (raw is Map) {
      if (kept is! Map) return add(path);
      for (final entry in raw.entries) {
        if (out.length >= _maxIgnored) return;
        final key = path.isEmpty ? '${entry.key}' : '$path.${entry.key}';
        // The same as not saying anything.
        if (key == 'strings.textDirection' && entry.value == 'auto') continue;
        if (!kept.containsKey(entry.key)) {
          add(key);
        } else {
          _findIgnored(entry.value, kept[entry.key], key, out);
        }
      }
    } else if (raw is List) {
      if (kept is! List || raw.any((item) => !kept.contains(item))) add(path);
    } else if (raw != null && kept == null) {
      add(path);
    }
  }

  static LogSpyRemoteTracking _parseTracking(Object? raw) {
    if (raw is! Map) return LogSpyRemoteTracking.empty;
    final mode = switch (raw['mode']) {
      'always' => LogSpyTracking.always,
      'on-demand' => LogSpyTracking.onDemand,
      _ => null,
    };
    final rawZone = raw['timeZone'];
    return LogSpyRemoteTracking(
      mode: mode,
      keepLastRun: _asBool(raw['keepLastRun']),
      remoteControl: _asBool(raw['remoteControl']),
      timeZone: rawZone is String ? parseTimeZone(rawZone) : null,
      title: _asText(raw['title'], _maxTrackingTitleLen),
    );
  }

  static LogSpyRemoteUi _parseUi(Object? raw) {
    if (raw is! Map) return LogSpyRemoteUi.empty;
    final button = raw['button'];
    String? buttonLabel;
    double? buttonSize;
    double? buttonIdleOpacity;
    AlignmentGeometry? buttonAlignment;
    if (button is Map) {
      buttonLabel = _asText(button['label'], _maxButtonLabelLen);
      buttonSize = _asDouble(button['size'], _minButtonSize, _maxButtonSize);
      buttonIdleOpacity = _asDouble(button['idleOpacity'], _minIdleOpacity, _maxIdleOpacity);
      final rawAlign = button['alignment'];
      if (rawAlign is String) buttonAlignment = parseAlignment(rawAlign);
    }
    List<LogSpyTab>? tabs;
    final rawTabs = raw['tabs'];
    if (rawTabs is List) {
      final seen = <String>{};
      final parsed = <LogSpyTab>[];
      for (final item in rawTabs) {
        if (item is String && seen.add(item)) {
          final tab = _builtInTabs[item];
          if (tab != null) parsed.add(tab);
        }
      }
      if (parsed.isNotEmpty) tabs = List.unmodifiable(parsed);
    }
    final hidden = <LogSpyBuiltInItem>{};
    final rawHidden = raw['hiddenMenuItems'];
    if (rawHidden is List) {
      for (final item in rawHidden) {
        if (item is String) {
          final builtIn = _builtInMenuItems[item];
          if (builtIn != null) hidden.add(builtIn);
        }
      }
    }
    return LogSpyRemoteUi(
      showButton: _asBool(raw['showButton']),
      title: _asText(raw['title'], _maxTitleLen),
      followAppTheme: _asBool(raw['followAppTheme']),
      openWithTwoFingerHold: _asBool(raw['openWithTwoFingerHold']),
      buttonLabel: buttonLabel,
      buttonSize: buttonSize,
      buttonIdleOpacity: buttonIdleOpacity,
      buttonAlignment: buttonAlignment,
      tabs: tabs,
      hiddenMenuItems: Set.unmodifiable(hidden),
    );
  }

  static LogSpyRemoteTheme _parseTheme(Object? raw) {
    if (raw is! Map) return LogSpyRemoteTheme.empty;
    final rawPreset = raw['preset'];
    final preset = rawPreset == 'dark' || rawPreset == 'light' || rawPreset == 'app'
        ? rawPreset as String
        : null;
    final rawAccent = raw['accent'];
    final colors = <String, Color>{};
    final rawColors = raw['colors'];
    if (rawColors is Map) {
      for (final name in LogSpyRemoteTheme.colorNames) {
        final value = rawColors[name];
        final color = value is String ? parseColor(value) : null;
        if (color != null) colors[name] = color;
      }
    }
    return LogSpyRemoteTheme(
      colors: Map.unmodifiable(colors),
      preset: preset,
      accent: rawAccent is String ? parseColor(rawAccent) : null,
      radius: _asDouble(raw['radius'], _minRadius, _maxRadius),
      fontFamily: _asText(raw['fontFamily'], _maxFontFamilyLen),
      monoFontFamily: _asText(raw['monoFontFamily'], _maxFontFamilyLen),
    );
  }

  static LogSpyRemoteStrings _parseStrings(Object? raw) {
    if (raw is! Map) return LogSpyRemoteStrings.empty;
    final direction = switch (raw['textDirection']) {
      'ltr' => TextDirection.ltr,
      'rtl' => TextDirection.rtl,
      _ => null,
    };
    final overrides = <String, String>{};
    final rawOverrides = raw['overrides'];
    if (rawOverrides is Map) {
      for (final entry in rawOverrides.entries) {
        if (overrides.length >= _maxOverrides) break;
        final key = entry.key;
        final value = entry.value;
        if (key is String &&
            logspyStringDefaults.containsKey(key) &&
            value is String &&
            value.isNotEmpty &&
            value.runes.length <= _maxOverrideValueLen) {
          overrides[key] = wellFormed(value);
        }
      }
    }
    final terms = <String, String>{};
    final rawTerms = raw['terms'];
    if (rawTerms is Map) {
      for (final entry in rawTerms.entries) {
        if (terms.length >= _maxTerms) break;
        final key = entry.key;
        final value = entry.value;
        if (key is String &&
            key.trim().isNotEmpty &&
            key.runes.length <= _maxTermKeyLen &&
            value is String &&
            value.isNotEmpty &&
            value.runes.length <= _maxTermValueLen) {
          terms[key] = wellFormed(value);
        }
      }
    }
    return LogSpyRemoteStrings(
      textDirection: direction,
      overrides: Map.unmodifiable(overrides),
      terms: Map.unmodifiable(terms),
    );
  }

  static LogSpyRemoteReports _parseReports(Object? raw) {
    if (raw is! Map) return LogSpyRemoteReports.empty;
    final steps = raw['breadcrumbs'];
    return LogSpyRemoteReports(
      errors: _asBool(raw['errors']),
      requests: _asBool(raw['requests']),
      autoScreenshot: _asBool(raw['autoScreenshot']),
      breadcrumbs: steps is int && steps >= 0 && steps <= 50 ? steps : null,
    );
  }

  static bool? _asBool(Object? value) => value is bool ? value : null;

  static String? _asText(Object? value, int maxLen) {
    if (value is! String) return null;
    if (value.trim().isEmpty || value.runes.length > maxLen) return null;
    return wellFormed(value);
  }

  static double? _asDouble(Object? value, double min, double max) {
    if (value is! num) return null;
    final d = value.toDouble();
    if (!d.isFinite || d < min || d > max) return null;
    return d;
  }

  /// Parses `'local'`, `'utc'`, `'UTC+HH:MM'`, or `'UTC-HH:MM'`.
  static LogSpyTimeZone? parseTimeZone(String raw) {
    if (raw == 'local') return LogSpyTimeZone.local;
    if (raw == 'utc') return LogSpyTimeZone.utc;
    final match = _timeZoneOffset.firstMatch(raw);
    if (match == null) return null;
    final hours = int.parse(match[2]!);
    final minutes = int.parse(match[3]!);
    if (hours > 14 || minutes > 59) return null;
    final sign = match[1] == '-' ? -1 : 1;
    final offset = Duration(hours: hours, minutes: minutes) * sign;
    return LogSpyTimeZone.fixed(offset, raw);
  }

  /// Parses a floating button edge alignment name.
  static AlignmentGeometry? parseAlignment(String raw) => _alignments[raw];

  /// Parses a `#RRGGBB` hex color.
  static Color? parseColor(String raw) {
    if (!_hexColor.hasMatch(raw)) return null;
    return Color(0xFF000000 | int.parse(raw.substring(1), radix: 16));
  }

  /// Converts the privacy subset into a [LogSpyPolicy].
  LogSpyPolicy toPolicy() =>
      LogSpyPolicy.parse({
        'success': true,
        'data': {
          'version': version,
          'headers': privacy.headers.toList(),
          'keys': privacy.keys.toList(),
          'patterns': [for (final p in privacy.patterns) p.id],
          'maxBodyBytes': privacy.maxBodyBytes,
        },
      }) ??
      LogSpyPolicy.none;

  /// Merges privacy and capture rules into [own]; see [mergeCaptureRules].
  LogSpyCapture applyToCapture(LogSpyCapture own) =>
      mergeCaptureRules(own, privacy: privacy, capture: capture);

  /// Merges UI, theme, and string overrides into [base] while preserving Dart
  /// callbacks and widgets (`logo`, `menuItems`, `openShortcut`, button icon
  /// and builder, and custom tabs).
  LogSpyUi applyToUi(LogSpyUi base, {LogSpyTheme? configTheme}) {
    if (ui.isEmpty && theme.isEmpty && strings.isEmpty) return base;
    final button = ui._hasButton
        ? LogSpyButton(
            label: ui.buttonLabel ?? base.button.label,
            icon: base.button.icon,
            size: ui.buttonSize ?? base.button.size,
            alignment: ui.buttonAlignment ?? base.button.alignment,
            idleOpacity: ui.buttonIdleOpacity ?? base.button.idleOpacity,
            builder: base.button.builder,
          )
        : base.button;
    final List<LogSpyTab>? tabs;
    if (ui.tabs == null) {
      tabs = base.tabs;
    } else {
      final customTabs = [
        if (base.tabs != null)
          for (final tab in base.tabs!)
            if (tab.isCustom) tab,
      ];
      tabs = [...ui.tabs!, ...customTabs];
    }
    final (resolvedTheme, followAppTheme) = _mergeTheme(base, configTheme);
    final mergedStrings = strings.isEmpty
        ? base.strings
        : base.strings.withOverrides(
            textDirection: strings.textDirection,
            overrides: strings.overrides,
            terms: strings.terms,
          );
    return LogSpyUi(
      theme: resolvedTheme == null ? null : theme.paint(resolvedTheme),
      followAppTheme: followAppTheme,
      title: ui.title ?? base.title,
      logo: base.logo,
      showButton: ui.showButton ?? base.showButton,
      button: button,
      tabs: tabs,
      menuItems: base.menuItems,
      hiddenMenuItems: ui.hiddenMenuItems.isEmpty
          ? base.hiddenMenuItems
          : {...base.hiddenMenuItems, ...ui.hiddenMenuItems},
      strings: mergedStrings,
      openShortcut: base.openShortcut,
      openWithTwoFingerHold: ui.openWithTwoFingerHold ?? base.openWithTwoFingerHold,
    );
  }

  (LogSpyTheme?, bool) _mergeTheme(LogSpyUi base, LogSpyTheme? configTheme) {
    final current = base.theme ?? configTheme;
    final preset = theme.preset;
    final follow = preset == 'app'
        ? true
        : (preset == 'dark' || preset == 'light')
            ? (ui.followAppTheme ?? false)
            : (ui.followAppTheme ?? base.followAppTheme);
    if (preset == 'app') {
      if (!theme._hasStyle) return (base.theme, follow);
      final source = current ?? LogSpyTheme.dark();
      final built = theme._accent == null
          ? source
          : (source.brightness == Brightness.light
              ? LogSpyTheme.light(accent: theme._accent)
              : LogSpyTheme.dark(accent: theme._accent));
      return (
        built.copyWith(
          radius: theme.radius ?? source.radius,
          fontFamily: theme.fontFamily ?? source.fontFamily,
          monoFontFamily: theme.monoFontFamily ?? source.monoFontFamily,
        ),
        follow,
      );
    }
    if (preset == 'dark' || preset == 'light') {
      final built = preset == 'light'
          ? LogSpyTheme.light(accent: theme._accent)
          : LogSpyTheme.dark(accent: theme._accent);
      return (
        built.copyWith(
          radius: theme.radius ?? current?.radius,
          fontFamily: theme.fontFamily ?? current?.fontFamily,
          monoFontFamily: theme.monoFontFamily ?? current?.monoFontFamily,
        ),
        follow,
      );
    }
    if (!theme._hasStyle) return (base.theme, follow);
    final source = current ?? LogSpyTheme.dark();
    final built = theme._accent == null
        ? source
        : (source.brightness == Brightness.light
            ? LogSpyTheme.light(accent: theme._accent)
            : LogSpyTheme.dark(accent: theme._accent));
    return (
      built.copyWith(
        radius: theme.radius ?? source.radius,
        fontFamily: theme.fontFamily ?? source.fontFamily,
        monoFontFamily: theme.monoFontFamily ?? source.monoFontFamily,
      ),
      follow,
    );
  }

  /// Resolves remote control without ever overriding an app's `false`.
  bool effectiveRemoteControl(bool appRemoteControl) =>
      appRemoteControl && (tracking.remoteControl ?? true);

  /// Resolves the on-device display time zone.
  LogSpyTimeZone effectiveTimeZone(LogSpyTimeZone own) => tracking.timeZone ?? own;

  /// Resolves floating button visibility with admin override support.
  bool effectiveShowButton(bool configShowFloatingButton, bool uiShowButton) =>
      ui.showButton ?? (configShowFloatingButton && uiShowButton);

  /// Whether UI, theme, or string fields are identical to [other].
  bool lookSameAs(LogSpyRemoteSettings other) =>
      ui.sameAs(other.ui) && theme.sameAs(other.theme) && strings.sameAs(other.strings);

  /// Whether all fields are identical to [other].
  bool sameAs(LogSpyRemoteSettings other) =>
      version == other.version &&
      updatedAt == other.updatedAt &&
      note == other.note &&
      privacy.sameAs(other.privacy) &&
      capture.sameAs(other.capture) &&
      tracking.sameAs(other.tracking) &&
      reports.sameAs(other.reports) &&
      lookSameAs(other);

  /// Fetches settings from [uri]. Returns null on any error or oversize answer;
  /// never throws.
  static Future<LogSpyRemoteSettings?> fetch(
    http.Client client,
    Uri uri, {
    String? ingestKey,
  }) async {
    Future<LogSpyRemoteSettings?> read() async {
      final request = http.Request('GET', uri);
      if (ingestKey != null && ingestKey.isNotEmpty) {
        request.headers['X-LogSpy-Key'] = ingestKey;
      }
      final response = await client.send(request);
      // Listen incrementally so oversized responses abort immediately and fake
      // time in browser tests finishes cleanly.
      final body = Completer<List<int>?>();
      final bytes = <int>[];
      late final StreamSubscription<List<int>> subscription;
      subscription = response.stream.listen(
        (chunk) {
          if (body.isCompleted) return;
          if (bytes.length + chunk.length <= maxAnswer) {
            bytes.addAll(chunk);
            return;
          }
          body.complete(null);
          unawaited(subscription.cancel());
        },
        onError: (Object _) {
          if (!body.isCompleted) body.complete(null);
        },
        onDone: () {
          if (!body.isCompleted) body.complete(bytes);
        },
        cancelOnError: true,
      );
      final answer = await body.future;
      if (answer == null || response.statusCode != 200) return null;
      return parse(jsonDecode(utf8.decode(answer)));
    }

    try {
      return await read().timeout(timeout);
    } catch (_) {
      return null;
    }
  }
}

bool _sameTimeZone(LogSpyTimeZone? a, LogSpyTimeZone? b) {
  if (a == null || b == null) return a == b;
  return a.isLocal == b.isLocal && a.offset == b.offset && a.label == b.label;
}

String _formatTimeZone(LogSpyTimeZone zone) {
  if (zone.isLocal) return 'local';
  if (zone.offset == Duration.zero && zone.label == 'UTC') return 'utc';
  final sign = zone.offset.isNegative ? '-' : '+';
  final abs = zone.offset.abs();
  final hh = abs.inHours.toString().padLeft(2, '0');
  final mm = (abs.inMinutes % 60).toString().padLeft(2, '0');
  return 'UTC$sign$hh:$mm';
}

String? _formatAlignment(AlignmentGeometry alignment) {
  for (final entry in LogSpyRemoteSettings._alignments.entries) {
    if (entry.value == alignment) return entry.key;
  }
  return null;
}

String _formatColor(Color color) {
  String hex(double channel) =>
      (channel * 255.0).round().clamp(0, 255).toRadixString(16).padLeft(2, '0').toUpperCase();
  return '#${hex(color.r)}${hex(color.g)}${hex(color.b)}';
}

bool _sameTabs(List<LogSpyTab>? a, List<LogSpyTab>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].id != b[i].id || a[i].isCustom != b[i].isCustom) return false;
  }
  return true;
}
