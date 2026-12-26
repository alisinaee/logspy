import 'package:bloc/bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy/src/core/runtime.dart';
import 'package:logspy/src/model/entries.dart';
import 'package:logspy_bloc/logspy_bloc.dart';

class _TestCubit extends Cubit<int> {
  _TestCubit() : super(0);
  void inc() => emit(state + 1);
  void boom() => addError(StateError('cubit failed'), StackTrace.current);
}

class _TestEvent {}

class _TestBloc extends Bloc<_TestEvent, int> {
  _TestBloc() : super(0) {
    on<_TestEvent>((_, emit) => emit(state + 1));
  }
}

class _InnerObserver extends BlocObserver {
  int events = 0;

  @override
  void onEvent(Bloc<dynamic, dynamic> bloc, Object? event) {
    super.onEvent(bloc, event);
    events++;
  }
}

LogSpyRuntime _on() => LogSpyRuntime.forTest(
      const LogSpyConfig(enabled: true, server: 'localhost:1'),
      activate: true,
    );

Future<void> _pump() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(() {
    Bloc.observer = const _NoopObserver();
    LogSpyRuntime.reset();
  });

  test('logs Cubit lifecycle, change and error', () async {
    final runtime = _on();
    Bloc.observer = const LogSpyBlocObserver();

    final cubit = _TestCubit()..inc();
    cubit.boom();
    await cubit.close();
    await _pump();

    final logs = runtime.store.logs;
    expect(logs.any((l) => l.text.contains('created _TestCubit')), isTrue);
    expect(logs.any((l) => l.text.contains('change')), isTrue);
    expect(logs.any((l) => l.level == LogSpyLevel.error && l.stackTrace != null), isTrue);
    expect(logs.any((l) => l.text.contains('closed _TestCubit')), isTrue);
    expect(logs.every((l) => l.source == LogSpySource.integration), isTrue);
    expect(logs.every((l) => l.sourceName == 'bloc'), isTrue);
  });

  test('logs Bloc event and transition without duplicate change, calls inner', () async {
    final runtime = _on();
    final inner = _InnerObserver();
    Bloc.observer = LogSpyBlocObserver(inner: inner);

    final bloc = _TestBloc()..add(_TestEvent());
    await _pump();
    await bloc.close();
    await _pump();

    expect(inner.events, 1);
    final logs = runtime.store.logs;
    expect(logs.where((l) => l.text.contains('transition')), hasLength(1));
    expect(logs.where((l) => l.text.contains('change')), isEmpty);
  });
}

class _NoopObserver extends BlocObserver {
  const _NoopObserver();
}
