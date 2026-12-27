import 'package:flutter_test/flutter_test.dart';
import 'package:logspy_grpc/logspy_grpc.dart';

void main() {
  test('LogSpyGrpcInterceptor constructs with custom host', () {
    final interceptor = LogSpyGrpcInterceptor(host: 'rpc.example.com');
    expect(interceptor.host, 'rpc.example.com');
  });
}
