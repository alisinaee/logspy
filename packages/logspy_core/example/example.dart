// Records and scrubs Wire Protocol v1 envelopes with zero Flutter dependency.
// ignore_for_file: public_member_api_docs
import 'package:logspy_core/logspy_core.dart';

void main() {
  final client = LogSpyCoreClient(
    const LogSpyCoreConfig(enabled: true, server: '192.168.1.20:6752'),
  );
  client.log('Server started', level: LogSpyCoreLevel.info, tag: 'server');
  client.scrubber.headers({'Authorization': 'Bearer example-token'});
}
