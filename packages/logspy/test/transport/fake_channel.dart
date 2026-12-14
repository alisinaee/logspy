// A WebSocketChannel that never touches the network, for socket tests.
// stream_channel is a transitive dependency (through web_socket_channel).
// ignore_for_file: depend_on_referenced_packages, public_member_api_docs, close_sinks
import 'dart:async';
import 'dart:convert';

import 'package:stream_channel/stream_channel.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// What the device sends is read from [sent]; what the "server" sends is
/// pushed with [serverSend].
class FakeChannel extends StreamChannelMixin<dynamic> implements WebSocketChannel {
  FakeChannel({this.failReady = false, this.neverReady = false}) {
    _sink = _FakeSink(this);
    if (failReady) {
      _ready.future.ignore();
      _ready.completeError(StateError('refused'));
    } else if (!neverReady) {
      _ready.complete();
    }
  }

  final bool failReady;
  final bool neverReady;
  final StreamController<dynamic> _fromServer = StreamController<dynamic>();
  final Completer<void> _ready = Completer<void>();
  late final _FakeSink _sink;

  /// Raw items the device wrote.
  final List<Object?> rawSent = [];

  /// Whether the device closed the sink.
  bool closed = false;

  /// Frames the device sent, decoded.
  List<Map<String, Object?>> get sent => [
        for (final raw in rawSent)
          if (raw is String) jsonDecode(raw) as Map<String, Object?>,
      ];

  /// Frames of one type the device sent.
  List<Map<String, Object?>> sentOf(String type) => [
        for (final f in sent)
          if (f['type'] == type) f
      ];

  void serverSend(Map<String, Object?> frame) => _fromServer.add(jsonEncode(frame));

  void serverSendRaw(Object? data) => _fromServer.add(data);

  void serverClose() => unawaited(_fromServer.close());

  void serverError(Object error) => _fromServer.addError(error);

  @override
  Future<void> get ready => _ready.future;

  @override
  Stream<dynamic> get stream => _fromServer.stream;

  @override
  WebSocketSink get sink => _sink;

  @override
  int? get closeCode => null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;
}

class _FakeSink implements WebSocketSink {
  _FakeSink(this._channel);

  final FakeChannel _channel;

  @override
  void add(Object? data) => _channel.rawSent.add(data);

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<dynamic> stream) => stream.forEach(add);

  @override
  Future<void> close([int? closeCode, String? closeReason]) async {
    _channel.closed = true;
  }

  @override
  Future<void> get done async {}
}
