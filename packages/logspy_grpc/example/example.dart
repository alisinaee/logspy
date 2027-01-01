// Shows unary and streaming gRPC calls in LOGSPY.
//
// Run it with:
//   flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
// ignore_for_file: public_member_api_docs
import 'package:grpc/grpc.dart';
import 'package:logspy/logspy.dart';
import 'package:logspy_grpc/logspy_grpc.dart';

Future<void> main() => LogSpy.run(() async {
      final channel = ClientChannel('api.example.com');
      final interceptor = LogSpyGrpcInterceptor(host: 'api.example.com');
      // Pass interceptors: [interceptor] to your generated gRPC service client.
      assert(interceptor.host == 'api.example.com');
      await channel.shutdown();
    });
