# logspy_example

Demo app for LOGSPY on all six platforms, with Dio, http, Talker and Sentry wired in.

Run it with a LOGSPY server on your network (use your computer's address):

```sh
flutter run --dart-define=LOGSPY_ENABLED=true --dart-define=LOGSPY_SERVER=192.168.1.20:6752
```

It does not show the other LOGSPY adapters (logger, logging, Bloc, Riverpod, GraphQL, gRPC, Chopper, Hive, Drift).
