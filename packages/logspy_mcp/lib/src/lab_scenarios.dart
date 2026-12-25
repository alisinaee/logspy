/// The Lab's scenarios, defined once for the web Lab, the command line and the
/// MCP server. Every secret in them is made up.
library;

import 'dart:convert';

/// One thing the app does in a scenario.
sealed class LabAction {
  const LabAction({this.group});

  /// Actions with the same group are reported as one item with a count.
  final String? group;
}

/// An HTTP request and its answer.
class LabRequest extends LabAction {
  /// A request.
  const LabRequest(
    this.method,
    this.url, {
    this.headers = const {},
    this.body = '',
    this.responseHeaders = const {'content-type': 'application/json'},
    this.responseBody = '',
    this.io = false,
    super.group,
  });

  /// The HTTP method.
  final String method;

  /// The whole URL.
  final String url;

  /// Request headers.
  final Map<String, String> headers;

  /// Request body.
  final String body;

  /// Response headers.
  final Map<String, String> responseHeaders;

  /// Response body.
  final String responseBody;

  /// Seen by the `dart:io` hook only, as `Image.network` is.
  final bool io;
}

/// A console line.
class LabLog extends LabAction {
  /// A line from [source]: `print`, `debugPrint`, `talker` or `log`.
  const LabLog(this.source, this.parts, {this.tag, super.group});

  /// Where the line comes from.
  final String source;

  /// The parts of the call.
  final List<Object?> parts;

  /// The tag, if any.
  final String? tag;
}

/// An uncaught error.
class LabError extends LabAction {
  /// An error with its stack trace.
  const LabError(this.message, this.stack);

  /// The error's text.
  final String message;

  /// The stack trace.
  final String stack;
}

/// A navigation step.
class LabRoute extends LabAction {
  /// A step to the route [name] at [address].
  const LabRoute(this.operation, this.name, this.address);

  /// `push`, `pop` or `replace`.
  final String operation;

  /// The route's name.
  final String name;

  /// Its path.
  final String address;
}

/// A value in SharedPreferences.
class LabStored extends LabAction {
  /// The [value] under [key].
  const LabStored(this.key, this.value);

  /// The key.
  final String key;

  /// The value.
  final String value;
}

/// A WebSocket and its messages.
class LabSocket extends LabAction {
  /// The socket at [url].
  const LabSocket(this.url, this.messages);

  /// The URL.
  final String url;

  /// Milliseconds after the start, whether the app sent it, and the text.
  final List<(int, bool, String)> messages;
}

/// A made up secret a scenario plants.
class LabSecret {
  /// The secret [value], shown as [label].
  const LabSecret(this.id, this.label, this.value);

  /// Stable id.
  final String id;

  /// What it is.
  final String label;

  /// The text to look for in what is sent.
  final String value;
}

/// Descriptive metadata for a scenario.
class LabScenarioMeta {
  /// Creates scenario metadata.
  const LabScenarioMeta({
    required this.id,
    required this.title,
    required this.category,
    required this.description,
  });

  /// Scenario identifier.
  final String id;

  /// Short title.
  final String title;

  /// `network`, `console`, `error`, `storage`, `routes` or `custom`.
  final String category;

  /// What it shows.
  final String description;

  /// Stable JSON representation.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'category': category,
    'description': description,
  };
}

/// A scenario: what the app does and which secrets are in it.
class LabScenario {
  /// Creates a scenario.
  const LabScenario(this.meta, this.secrets, this.actions, {this.away = false});

  /// Its metadata.
  final LabScenarioMeta meta;

  /// The secrets to follow.
  final List<LabSecret> secrets;

  /// What the app does.
  final List<LabAction> Function() actions;

  /// No panel is connected: the device's history decides what arrives.
  final bool away;
}

const _jwt =
    'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.'
    'eyJzdWIiOiJ1Xzg2IiwiZW1haWwiOiJzYXJhQHNob3AudGVzdCJ9.'
    'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk';

const _api = 'https://api.shop.test';
const _json = {'content-type': 'application/json'};
const _auth = {
  'authorization': 'Bearer $_jwt',
  'content-type': 'application/json',
};

// Order lines, about 290 bytes each.
String _export(int count, {String first = '', String last = ''}) => jsonEncode({
  if (first.isNotEmpty) 'exportToken': first,
  'count': count,
  'items': [
    for (var i = 0; i < count; i++)
      {
        'orderId': 'ord_${10000 + i}',
        'sku': 'SKU-${'$i'.padLeft(5, '0')}',
        'title': 'Wireless Noise-Cancelling Headphones Edition $i',
        'price': 199,
        'status': i % 3 == 0 ? 'shipped' : 'delivered',
        'notes':
            'Warehouse dispatch batch #${i % 17} verified with standard '
            'packaging and express carrier handoff.',
      },
  ],
  if (last.isNotEmpty) 'downloadSecret': last,
});

final String _large = _export(
  6500,
  first: 'exp_tok_first_9911',
  last: 'dl_secret_last_7733',
);

final String _page = _export(2000);

// About 3 MB: a photo in base64 pieces.
final String _upload = () {
  final piece = 'QUJDREVGR0hJSktMTU5PUFFSU1RVVldY' * 32;
  return jsonEncode({
    'uploadSignature': 'sig_upload_first_2244',
    'fileName': 'passport.jpg',
    'chunks': [for (var i = 0; i < 3000; i++) piece],
    'ownerCode': 'own_code_last_8866',
  });
}();

/// Every scenario, in the order they are listed.
final List<LabScenario> labScenarioList = [
  LabScenario(
    const LabScenarioMeta(
      id: 'login-auth',
      title: 'Login & Authentication',
      category: 'network',
      description:
          'A login with a bearer token, cookies, a password, an OTP and new '
          'tokens in the answer.',
    ),
    const [
      LabSecret('api_key', 'API key in the URL', 'ak_live_987654321'),
      LabSecret('jwt', 'Login token', _jwt),
      LabSecret('session', 'Session cookie', 'sid_abc123xy'),
      LabSecret('internal', 'Custom token header', 'int_tok_441122'),
      LabSecret('password', 'Password', 'Winter!Sunset42'),
      LabSecret('otp', 'One-time code', '482913'),
      LabSecret('refresh_cookie', 'Set-Cookie value', 'rc_998877'),
      LabSecret('refresh', 'Refresh token', 'rt_live_774411'),
      LabSecret('tenant', 'Tenant key', 'tk_prod_331982'),
      LabSecret('phone', 'Phone number', '+14155552671'),
    ],
    () => [
      LabRequest(
        'POST',
        '$_api/api/v1/auth/login?api_key=ak_live_987654321&v=2',
        headers: const {
          ..._auth,
          'cookie': 'session_id=sid_abc123xy; locale=en',
          'x-internal-token': 'int_tok_441122',
        },
        body: jsonEncode({
          'email': 'sara@shop.test',
          'password': 'Winter!Sunset42',
          'otp': '482913',
          'device': 'Pixel 8',
        }),
        responseHeaders: const {
          ..._json,
          'set-cookie': 'refresh_cookie=rc_998877; HttpOnly',
        },
        responseBody: jsonEncode({
          'access_token': _jwt,
          'refreshToken': 'rt_live_774411',
          'tenant_key': 'tk_prod_331982',
          'user': {'id': 'u_86', 'phone': '+14155552671'},
        }),
      ),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'payment-pii',
      title: 'Payment & Personal Data',
      category: 'network',
      description:
          'A checkout with a card number, CVV, IBAN, phone numbers and an '
          'Iranian national id.',
    ),
    const [
      LabSecret('card', 'Card number', '4242-4242-4242-4242'),
      LabSecret('cvv', 'CVV', '9317'),
      LabSecret('iban', 'IBAN', 'IR820540102680020817909002'),
      LabSecret('national', 'National id', '0013542419'),
      LabSecret('mobile', 'Mobile number', '09123456789'),
      LabSecret('merchant', 'Merchant key header', 'mk_live_991100'),
    ],
    () => [
      LabRequest(
        'POST',
        '$_api/api/v1/checkout/pay',
        headers: const {..._auth, 'x-merchant-key': 'mk_live_991100'},
        body: jsonEncode({
          'amount': 129000,
          'currency': 'IRR',
          'card_number': '4242-4242-4242-4242',
          'cvv': '9317',
          'iban': 'IR820540102680020817909002',
          'national_code': '0013542419',
          'mobile': '09123456789',
        }),
        responseBody: jsonEncode({
          'status': 'paid',
          'maskedCard': '4242-4242-4242-4242',
          'customerPhone': '09123456789',
        }),
      ),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'large-response',
      title: 'Large Export Response',
      category: 'network',
      description:
          'A 1.5 MB JSON answer: kept whole under the 2 MB limit, cut when a '
          'byte limit is lower.',
    ),
    const [
      LabSecret('first', 'Token at the start', 'exp_tok_first_9911'),
      LabSecret('last', 'Secret at the end', 'dl_secret_last_7733'),
    ],
    () => [
      LabRequest(
        'GET',
        '$_api/api/v1/export/orders?limit=6500',
        responseBody: _large,
      ),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'console-talker',
      title: 'Console & Talker Logs',
      category: 'console',
      description:
          'print(), debugPrint(), Talker and logged maps with secret names, '
          'split arguments, bearer tokens and passwords in URLs.',
    ),
    const [
      LabSecret('live', 'Key after a dotted name', 'sk_live_55443322'),
      LabSecret('db', 'Password in a URL', 'dbPass99x'),
      LabSecret('jwt', 'Bearer token', _jwt),
      LabSecret('new_password', 'new_password=', 'Abc77xyz'),
      LabSecret('split', 'Token as a second argument', 'tok_split_889900'),
      LabSecret('phone', 'Phone number', '09123456789'),
      LabSecret('pin', 'PIN inside a map', '7731zz'),
    ],
    () => const [
      LabLog('print', [
        'auth.token=sk_live_55443322 connecting to '
            'postgres://admin:dbPass99x@db.internal:5432/shop',
      ]),
      LabLog('print', ['reset form new_password=Abc77xyz']),
      LabLog('debugPrint', ['Authorization header was Bearer $_jwt on retry']),
      LabLog('talker', [
        'token:',
        'tok_split_889900',
        'phone:',
        '09123456789',
      ], tag: 'auth'),
      LabLog('log', [
        'profile',
        {
          'user': 'sara',
          'profile': {'pin': '7731zz', 'city': 'Tehran'},
        },
      ]),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'uncaught-error',
      title: 'Uncaught Error & Stack Trace',
      category: 'error',
      description:
          'An uncaught exception that quotes a URL with a password and a '
          'token.',
    ),
    const [
      LabSecret('url_password', 'Password in a URL', 'topSecret99'),
      LabSecret('token', 'Token in a query', 'at_991122'),
      LabSecret('phone', 'Phone number', '09123456789'),
    ],
    () => const [
      LabError(
        'StateError: Charge failed for https://svc:topSecret99@pay.internal'
            '/v2/charge?access_token=at_991122 (customer 09123456789)',
        '#0      PaymentService.charge (package:shop/pay.dart:84:7)\n'
            '#1      CheckoutBloc._onSubmit (package:shop/checkout.dart:112:18)',
      ),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'app-storage',
      title: 'App Storage (SharedPreferences)',
      category: 'storage',
      description:
          'Stored values: secret key names, a JSON value and LOGSPY\'s own '
          'keys.',
    ),
    const [
      LabSecret('jwt', 'Stored login token', _jwt),
      LabSecret('user_token', 'userToken', 'tok_user_987654'),
      LabSecret('phone', 'Phone in JSON', '+989123456789'),
      LabSecret('iban', 'IBAN in JSON', 'IR820540102680020817909002'),
    ],
    () => [
      const LabStored('theme_mode', 'dark'),
      const LabStored('auth.token', _jwt),
      const LabStored('userToken', 'tok_user_987654'),
      const LabStored('token_expiry', '2026-12-31T23:59:59Z'),
      LabStored(
        'cached_profile',
        jsonEncode({
          'name': 'Sara',
          'phone': '+989123456789',
          'iban': 'IR820540102680020817909002',
        }),
      ),
      const LabStored('logspy.room_id', 'internal'),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'noisy-endpoints',
      title: 'Noisy Endpoints',
      category: 'network',
      description:
          'Health checks, analytics, a product and an image: what ignored URLs '
          'and capture switches leave out.',
    ),
    const [
      LabSecret('ad', 'Advertising id', 'adid_5f3c91ab'),
      LabSecret('image', 'Token in an image URL', 'img_tok_5511'),
    ],
    () => [
      const LabRequest('GET', '$_api/health', responseBody: '{"ok":true}'),
      const LabRequest(
        'POST',
        '$_api/analytics/events',
        headers: _json,
        body: '{"event":"scroll","advertising_id":"adid_5f3c91ab"}',
      ),
      const LabRequest(
        'GET',
        '$_api/api/v1/products/42',
        responseBody: '{"id":42,"name":"Espresso Machine","price":420}',
      ),
      const LabRequest(
        'GET',
        'https://cdn.shop.test/p/42.png?token=img_tok_5511',
        responseHeaders: {'content-type': 'image/png'},
        io: true,
      ),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'navigation-routes',
      title: 'Navigation & Deep Links',
      category: 'routes',
      description:
          'Route steps with a password-reset deep link that carries tokens.',
    ),
    const [
      LabSecret('reset', 'Reset token', 'reset_999'),
      LabSecret('url_password', 'Password in a URL', 'pw123zz'),
      LabSecret('fragment', 'Token in a fragment', 'frag_123'),
    ],
    () => const [
      LabRoute('push', 'Home', '/home'),
      LabRoute(
        'push',
        'ResetPassword',
        '/reset-password?token=reset_999&next=https://sara:pw123zz@app.shop.test'
            '/home#access_token=frag_123',
      ),
      LabRoute('replace', 'Checkout', '/checkout/ord_1001'),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'big-upload',
      title: 'Big Upload (3 MB)',
      category: 'network',
      description:
          'A request body over the limit: only its start is sent, after '
          'secrets are hidden.',
    ),
    const [
      LabSecret('first', 'Signature at the start', 'sig_upload_first_2244'),
      LabSecret('last', 'Code at the end', 'own_code_last_8866'),
    ],
    () => [
      LabRequest(
        'POST',
        '$_api/api/v1/kyc/upload',
        headers: _json,
        body: _upload,
        responseBody: '{"ok":true}',
      ),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'websocket-chat',
      title: 'WebSocket Chat',
      category: 'network',
      description:
          'A chat socket with a token, a card number and a burst of messages '
          'over the limit of one second.',
    ),
    const [
      LabSecret('ws', 'Token in the socket URL', 'ws_tok_661122'),
      LabSecret('auth', 'Token in a message', 'at_chat_334455'),
      LabSecret('card', 'Card number in a message', '4242 4242 4242 4242'),
      LabSecret('phone', 'Phone number', '09121112233'),
      LabSecret('burst', 'Code inside the burst', 'burst_code_5577'),
    ],
    () => [
      LabSocket('wss://chat.shop.test/socket?token=ws_tok_661122', [
        (0, true, '{"type":"auth","access_token":"at_chat_334455"}'),
        (100, false, '{"type":"ready","agent":"Reza"}'),
        (
          200,
          true,
          '{"type":"message","text":"my card is 4242 4242 4242 4242, call '
              '09121112233"}',
        ),
        for (var i = 0; i < 70; i++)
          (
            1500 + i * 5,
            false,
            i == 64
                ? '{"type":"typing","note":"burst_code_5577"}'
                : '{"type":"typing","at":$i}',
          ),
        (4000, false, '{"type":"message","text":"Thank you"}'),
      ]),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'form-login',
      title: 'Form Login (urlencoded)',
      category: 'network',
      description: 'A form posted as name=value pairs, with a cookie answer.',
    ),
    const [
      LabSecret('password', 'Password', 'Form-Pass-2026'),
      LabSecret('client', 'Client secret', 'cs_web_112233'),
      LabSecret('code', 'Captcha answer', 'captcha_7yq2'),
      LabSecret('cookie', 'Session cookie', 'sess_form_8899'),
    ],
    () => const [
      LabRequest(
        'POST',
        '$_api/login',
        headers: {'content-type': 'application/x-www-form-urlencoded'},
        body:
            'username=sara&password=Form-Pass-2026&client_secret=cs_web_112233'
            '&captcha=captcha_7yq2&remember=true',
        responseHeaders: {
          'content-type': 'text/html',
          'set-cookie': 'sid=sess_form_8899; Path=/',
        },
        responseBody: '<html><body>Welcome, sara</body></html>',
      ),
    ],
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'offline-queue',
      title: 'Offline Queue',
      category: 'console',
      description:
          'No panel is connected while 60 large answers arrive: what the '
          "device's history still has when one joins.",
    ),
    const [
      LabSecret('early', 'Token logged first', 'early_tok_1100'),
      LabSecret('late', 'Token logged last', 'late_tok_2200'),
    ],
    () => [
      const LabLog('print', ['session token=early_tok_1100 opened']),
      for (var i = 0; i < 60; i++)
        LabRequest(
          'GET',
          '$_api/api/v1/sync/orders?page=$i',
          responseBody: _page,
          group: 'GET /api/v1/sync/orders',
        ),
      for (var i = 0; i < 200; i++)
        LabLog('print', ['sync step $i done'], group: 'print sync step'),
      const LabLog('print', ['session token=late_tok_2200 refreshed']),
    ],
    away: true,
  ),
  LabScenario(
    const LabScenarioMeta(
      id: 'log-flood',
      title: 'Log Flood',
      category: 'console',
      description:
          '6000 lines at once: all reach a connected panel, a later one gets '
          'the last 5000.',
    ),
    const [
      LabSecret('early', 'Token in line 10', 'flood_tok_3300'),
      LabSecret('name', 'Customer e-mail', 'mina@customer.test'),
    ],
    () => [
      for (var i = 0; i < 6000; i++)
        LabLog('print', [
          if (i == 9)
            'retry with token=flood_tok_3300'
          else if (i == 5000)
            'mail queued for mina@customer.test'
          else
            'frame $i rendered',
        ], group: 'print frames'),
    ],
  ),
];

/// The metadata of every scenario.
final List<LabScenarioMeta> labScenarios = [
  for (final s in labScenarioList) s.meta,
];
