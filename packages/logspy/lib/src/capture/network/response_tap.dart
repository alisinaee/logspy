import 'dart:async';
import 'dart:typed_data';

import 'recorder.dart';

/// Why a row is finished although its response was not read to the end.
const String stoppedReading = 'The app stopped reading the response';

/// Why a row is finished once the app has its connection.
const String tookConnection = 'The app took over the connection';

/// Whether the response to [method] has no body. An app often looks at its
/// status only and never reads it.
bool hasNoBody(String method, int status, int? contentLength) =>
    method.toUpperCase() == 'HEAD' || status == 204 || status == 304 || contentLength == 0;

/// The body [source] for the app, as it is, while [call] records it: up to
/// [max] bytes, the error if one ends it, and when the app stops reading.
Stream<List<int>> tapResponse(Stream<List<int>> source, LogSpyNetworkCall call, int max) {
  final kept = BytesBuilder();
  var over = false;
  void finish({String? reason}) {
    try {
      call.complete(body: over ? null : kept.takeBytes(), oversize: over, reason: reason);
    } catch (_) {}
  }

  final recorded = source.transform<List<int>>(StreamTransformer.fromHandlers(
    handleData: (chunk, sink) {
      try {
        if (!over) {
          if (kept.length + chunk.length > max) {
            over = true;
            kept.clear();
          } else {
            kept.add(chunk);
          }
        }
      } catch (_) {}
      sink.add(chunk);
    },
    handleError: (error, stack, sink) {
      call.fail(error);
      sink.addError(error, stack);
    },
    handleDone: (sink) {
      finish();
      sink.close();
    },
  ));
  return _TappedStream(recorded, () => finish(reason: stoppedReading));
}

// A transformer hears of data, errors and the end, but not of a cancel.
class _TappedStream extends Stream<List<int>> {
  _TappedStream(this._source, this._onCancel);

  final Stream<List<int>> _source;
  final void Function() _onCancel;

  @override
  bool get isBroadcast => _source.isBroadcast;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      _TappedSubscription(
        _source.listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError),
        _onCancel,
      );
}

class _TappedSubscription implements StreamSubscription<List<int>> {
  _TappedSubscription(this._inner, this._onCancel);

  final StreamSubscription<List<int>> _inner;
  final void Function() _onCancel;

  @override
  Future<void> cancel() {
    _onCancel();
    return _inner.cancel();
  }

  @override
  void onData(void Function(List<int> data)? handleData) => _inner.onData(handleData);
  @override
  void onError(Function? handleError) => _inner.onError(handleError);
  @override
  void onDone(void Function()? handleDone) => _inner.onDone(handleDone);
  @override
  void pause([Future<void>? resumeSignal]) => _inner.pause(resumeSignal);
  @override
  void resume() => _inner.resume();
  @override
  bool get isPaused => _inner.isPaused;
  @override
  Future<E> asFuture<E>([E? futureValue]) => _inner.asFuture<E>(futureValue);
}
