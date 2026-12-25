import 'package:http/http.dart' as http;

import 'api.dart';
import 'command.dart';
import 'device.dart';
import 'recording.dart';
import 'session.dart';

/// Talks to one LOGSPY server: lists devices and recordings, opens live views
/// and sends commands. Call [close] when done.
class LogspyClient {
  /// Creates a client for [server], given as `host:port` or a URL.
  LogspyClient({
    required String server,
    bool ssl = false,
    String? password,
    String? roomSecret,
    Future<String?> Function()? onPasswordNeeded,
    Duration readyTimeout = const Duration(seconds: 2),
    Duration idleTimeout = const Duration(minutes: 10),
    http.Client? httpClient,
  }) : _api = LogspyApi(
         server: server,
         ssl: ssl,
         password: password,
         onPasswordNeeded: onPasswordNeeded,
         client: httpClient,
       ) {
    _sessions = SessionManager(
      _api,
      roomSecret: roomSecret,
      readyTimeout: readyTimeout,
      idleTimeout: idleTimeout,
    );
  }

  final LogspyApi _api;
  late final SessionManager _sessions;

  Uri _panelRoute(String page) {
    final base = _api.uri('');
    final root = base.path.replaceAll(RegExp(r'/api/v1$'), '/');
    return Uri.parse(
      '${base.scheme}://${base.authority}$root'
      '${page.isEmpty ? '' : '#$page'}',
    );
  }

  /// The address of the web panel, or of one device's page in it.
  Uri panelUrl([LogspyDevice? device]) {
    // A device with a secret is opened from the list, which asks for it.
    final page =
        device == null
            ? ''
            : device.hasSecret
            ? '/room-list'
            : '/devtools?address=${Uri.encodeQueryComponent(device.address)}';
    return _panelRoute(page);
  }

  /// The address of the Admin Panel settings page (`/#/settings`).
  Uri settingsUrl() => _panelRoute('/settings');

  /// The address of the LOGSPY Lab simulator page (`/#/lab`).
  Uri labUrl() => _panelRoute('/lab');

  /// The devices the server lists, filtered.
  Future<List<LogspyDevice>> devices({
    String? project,
    String? user,
    bool? tracking,
    bool? recording,
  }) async => [
    for (final (d, _) in await _sessions.rooms(project: project))
      if ((user == null || d.user == user) &&
          (tracking == null || d.tracking == tracking) &&
          (recording == null || (d.recordingSince != null) == recording))
        d,
  ];

  /// One device by address, unique prefix, user id or title. Throws
  /// [LogspyNotFoundException], with the candidates when ambiguous.
  Future<LogspyDevice> device(String query) async =>
      (await _sessions.resolve(query)).$1;

  /// A live view of a device, shared by calls for the same one.
  Future<DeviceSession> connect(String query) => _sessions.session(query);

  /// Sends a `/` command and returns the device's reply. Waits 5
  /// seconds, 35 for `/run` or 65 for `/record save`, then throws
  /// [LogspyTimeoutException].
  Future<CommandReply> sendCommand(
    String query,
    String text, {
    Duration? timeout,
  }) async {
    final (device, room) = await _sessions.resolve(query);
    return sendRoomCommand(
      _api,
      device,
      room,
      text,
      roomSecret: _sessions.roomSecret,
      timeout: timeout,
    );
  }

  /// Uploaded recordings, newest first.
  Future<List<LogspyRecording>> recordings({int limit = 20}) async => [
    for (final log in await _api.listRecordings(size: limit))
      LogspyRecording.fromLog(log),
  ];

  /// One recording, decoded.
  Future<Recording> recording(String fileId) async =>
      Recording.parse(fileId, await _api.downloadRecording(fileId));

  /// One recording as the server stores it (the panel's JSON format).
  Future<Object?> downloadRecording(String fileId) =>
      _api.downloadRecording(fileId);

  /// Remote server settings document (merged when [project] is given).
  Future<Map<String, Object?>> settings({String? project}) =>
      _api.getSettings(project: project);

  /// Saves global settings and project overrides using optimistic concurrency.
  Future<Map<String, Object?>> saveSettings({
    required int version,
    required Map<String, Object?> settings,
    Map<String, Object?>? projects,
    String? note,
  }) => _api.saveSettings(
    version: version,
    settings: settings,
    projects: projects,
    note: note,
  );

  /// Saved settings revisions, newest first.
  Future<List<Map<String, Object?>>> settingsHistory() =>
      _api.getSettingsHistory();

  /// Rolls settings back to [targetVersion] using optimistic concurrency.
  Future<Map<String, Object?>> rollbackSettings({
    required int version,
    required int targetVersion,
    String? note,
  }) => _api.rollbackSettings(
    version: version,
    targetVersion: targetVersion,
    note: note,
  );

  /// Issues of the server: `{total, counts, items}`.
  Future<Map<String, Object?>> issues({
    String? project,
    String status = 'open',
    String? kind,
    String range = '7d',
    String? search,
    int limit = 50,
  }) => _api.listIssues({
    'project': project,
    'status': status,
    'kind': kind,
    'range': range,
    'q': search,
    'limit': limit,
  });

  /// One issue with its counts and latest event.
  Future<Map<String, Object?>> issue(String id, {String range = '7d'}) =>
      _api.getIssue(id, range: range);

  /// Sets [status] on the issues [ids]: `{changed}`.
  Future<Map<String, Object?>> setIssueStatus(
    List<String> ids,
    String status,
  ) => _api.setIssueStatus(ids, status);

  /// Asks a connected device to reload settings from the server immediately.
  Future<CommandReply> pushSettings(String deviceQuery, {Duration? timeout}) =>
      sendCommand(deviceQuery, '/settings reload', timeout: timeout);

  /// Tries [draft] (server settings, nested) on top of the published settings
  /// of one device, in its memory only, or ends the trial when [draft] is null.
  Future<CommandReply> trySettings(
    String deviceQuery,
    Map<String, Object?>? draft, {
    Duration? timeout,
  }) => sendCommand(deviceQuery, trySettingsCommand(draft), timeout: timeout);

  /// Closes every connection.
  Future<void> close() async {
    await _sessions.dispose();
    _api.close();
  }
}
