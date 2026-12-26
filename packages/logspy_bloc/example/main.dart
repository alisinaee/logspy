// ignore_for_file: public_member_api_docs
import 'package:bloc/bloc.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_bloc/logspy_bloc.dart';

class CounterCubit extends Cubit<int> {
  CounterCubit() : super(0);
  void increment() => emit(state + 1);
}

Future<void> main() => LogSpy.run(() async {
      Bloc.observer = const LogSpyBlocObserver();
      final cubit = CounterCubit()..increment();
      await cubit.close();
    });
