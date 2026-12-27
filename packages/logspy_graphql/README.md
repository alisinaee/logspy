# logspy_graphql

Read-only adapter for [LOGSPY](https://github.com/alisinaee/logspy).

## Install

```bash
flutter pub add logspy logspy_graphql gql_http_link
```

## Use

```dart
import 'package:gql_http_link/gql_http_link.dart';
import 'package:gql_link/gql_link.dart';
import 'package:logspy_graphql/logspy_graphql.dart';

final endpoint = Uri.parse('https://api.example.com/graphql');
final link = Link.from([
  LogSpyGraphQLLink(endpoint: endpoint),
  HttpLink(endpoint.toString()),
]);
```

Put it before the link that sends the request.
