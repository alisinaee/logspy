// ignore_for_file: public_member_api_docs
import 'package:logspy/logspy.dart';
import 'package:logspy_riverpod/logspy_riverpod.dart';
import 'package:riverpod/riverpod.dart';

final counterProvider = StateProvider<int>((ref) => 0, name: 'counter');

Future<void> main() => LogSpy.run(() async {
      final container = ProviderContainer(observers: const [LogSpyProviderObserver()]);
      container.read(counterProvider.notifier).state = 1;
      container.dispose();
    });
