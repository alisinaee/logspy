/// `package:bloc` observer adapter for LOGSPY.
///
/// ```dart
/// Bloc.observer = LogSpyBlocObserver(inner: MyExistingObserver());
/// ```
library;

import 'package:bloc/bloc.dart';
import 'package:logspy/integration.dart';

/// A read-only [BlocObserver] that forwards Bloc/Cubit lifecycle events,
/// transitions, state changes, and errors to LOGSPY.
///
/// Pass [inner] to keep running your existing [BlocObserver]. Does nothing
/// when LOGSPY is off.
class LogSpyBlocObserver extends BlocObserver {
  /// Creates a [LogSpyBlocObserver].
  const LogSpyBlocObserver({
    this.inner,
    this.logEvents = true,
    this.logTransitions = true,
    this.logChanges = true,
    this.logCreations = true,
    this.logClosings = true,
  });

  /// Optional existing observer that continues to receive every callback.
  final BlocObserver? inner;

  /// Log Bloc events in [onEvent].
  final bool logEvents;

  /// Log Bloc transitions in [onTransition].
  final bool logTransitions;

  /// Log Cubit state changes in [onChange]. Skipped for `Bloc` instances when
  /// [logTransitions] is true to avoid duplicate entries.
  final bool logChanges;

  /// Log creations in [onCreate].
  final bool logCreations;

  /// Log closings in [onClose].
  final bool logClosings;

  void _emit(
    LogSpyLevel level,
    BlocBase<dynamic> bloc,
    List<Object?> parts, {
    StackTrace? stackTrace,
  }) {
    try {
      if (!LogSpyIntegration.isActive) return;
      LogSpyIntegration.log(
        level: level,
        parts: parts,
        tag: 'bloc:${bloc.runtimeType}',
        stackTrace: stackTrace,
        source: 'bloc',
      );
    } catch (_) {
      // Forwarding must never break Bloc/Cubit execution.
    }
  }

  @override
  void onCreate(BlocBase<dynamic> bloc) {
    super.onCreate(bloc);
    if (logCreations) {
      _emit(LogSpyLevel.debug, bloc, ['created ${bloc.runtimeType}']);
    }
    inner?.onCreate(bloc);
  }

  @override
  void onEvent(Bloc<dynamic, dynamic> bloc, Object? event) {
    super.onEvent(bloc, event);
    if (logEvents) {
      _emit(LogSpyLevel.info, bloc, ['event', event]);
    }
    inner?.onEvent(bloc, event);
  }

  @override
  void onChange(BlocBase<dynamic> bloc, Change<dynamic> change) {
    super.onChange(bloc, change);
    final skipForTransition = bloc is Bloc && logTransitions;
    if (logChanges && !skipForTransition) {
      _emit(LogSpyLevel.debug, bloc, [
        'change',
        {'current': change.currentState, 'next': change.nextState},
      ]);
    }
    inner?.onChange(bloc, change);
  }

  @override
  void onTransition(
    Bloc<dynamic, dynamic> bloc,
    Transition<dynamic, dynamic> transition,
  ) {
    super.onTransition(bloc, transition);
    if (logTransitions) {
      _emit(LogSpyLevel.debug, bloc, [
        'transition',
        {
          'event': transition.event,
          'current': transition.currentState,
          'next': transition.nextState,
        },
      ]);
    }
    inner?.onTransition(bloc, transition);
  }

  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    super.onError(bloc, error, stackTrace);
    _emit(LogSpyLevel.error, bloc, ['error', error], stackTrace: stackTrace);
    inner?.onError(bloc, error, stackTrace);
  }

  @override
  void onClose(BlocBase<dynamic> bloc) {
    super.onClose(bloc);
    if (logClosings) {
      _emit(LogSpyLevel.debug, bloc, ['closed ${bloc.runtimeType}']);
    }
    inner?.onClose(bloc);
  }
}
