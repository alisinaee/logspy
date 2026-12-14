// Shows every Dio request in LOGSPY.
//
// Run it with:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
// ignore_for_file: public_member_api_docs
import 'package:dio/dio.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_dio/logspy_dio.dart';

Future<void> main() => LogSpy.run(() async {
      final dio = Dio();
      dio.interceptors.add(LogSpyDioInterceptor());
      await dio.get<Object?>('https://example.com');
    });
