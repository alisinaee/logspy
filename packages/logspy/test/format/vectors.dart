// A copy of vectors.json and vectors_parts.json, which every LOGSPY SDK runs. Chrome cannot read files.

const String patternVectors = r'''
[
 {
  "in": "got eyJhbGciOiJGQUtFIn0.eyJzdWIiOiJmYWtlLXVzZXIifQ.ZmFrZS1zaWduYXR1cmU ok",
  "out": "got <redacted> ok"
 },
 {
  "in": "x=eyJhbGciOiJGQUtFIn0.eyJzdWIiOiJmYWtlLXVzZXIifQ.ZmFrZS1zaWduYXR1cmU,y=1",
  "out": "x=<redacted>,y=1"
 },
 {
  "in": "Authorization: Bearer abc123DEF456",
  "out": "Authorization: <redacted>"
 },
 {
  "in": "sent Bearer abc123DEF456 now",
  "out": "sent Bearer <redacted> now"
 },
 {
  "in": "sent basic dXNlcjpwYXNz= now",
  "out": "sent basic <redacted> now"
 },
 {
  "in": "Bearer authentication failed",
  "out": "Bearer authentication failed"
 },
 {
  "in": "Basic information page",
  "out": "Basic information page"
 },
 {
  "in": "{password: hunter2, name: Ali}",
  "out": "{password: <redacted>, name: Ali}"
 },
 {
  "in": "accessToken=abc&x=1",
  "out": "accessToken=<redacted>&x=1"
 },
 {
  "in": "{\"refresh_token\":\"a b,c\",\"n\":1}",
  "out": "{\"refresh_token\":\"<redacted>\",\"n\":1}"
 },
 {
  "in": "{\\\"token\\\":\\\"abc\\\",\\\"n\\\":1}",
  "out": "{\\\"token\\\":\\\"<redacted>\\\",\\\"n\\\":1}"
 },
 {
  "in": "Cookie: a=1; b=2\nHost: x",
  "out": "Cookie: <redacted>\nHost: x"
 },
 {
  "in": "token: null",
  "out": "token: null"
 },
 {
  "in": "token=",
  "out": "token="
 },
 {
  "in": "tokenizer: fast",
  "out": "tokenizer: fast"
 },
 {
  "in": "pinned: 3",
  "out": "pinned: 3"
 },
 {
  "in": "the token expired",
  "out": "the token expired"
 },
 {
  "in": "https://bob:pw1@h.test/x",
  "out": "https://bob:<redacted>@h.test/x"
 },
 {
  "in": "card 4111 1111 1111 1111.",
  "out": "card <redacted>."
 },
 {
  "in": "card 4111111111111112",
  "out": "card 4111111111111112"
 },
 {
  "in": "at 1766640000000 ms",
  "out": "at 1766640000000 ms"
 },
 {
  "in": "id 550e8400-e29b-41d4-a716-446655440000",
  "out": "id 550e8400-e29b-41d4-a716-446655440000"
 },
 {
  "in": "call +98 912 345 6789 now",
  "out": "call +98 912 345 6789 now"
 },
 {
  "in": "call +98 912 345 6789 now",
  "out": "call <redacted> now",
  "enable": [
   "phone"
  ]
 },
 {
  "in": "call 09123456789 now",
  "out": "call <redacted> now",
  "enable": [
   "phone"
  ]
 },
 {
  "in": "nid 0499370899",
  "out": "nid 0499370899"
 },
 {
  "in": "nid 0499370899",
  "out": "nid <redacted>",
  "enable": [
   "iran_national_id"
  ]
 },
 {
  "in": "nid 0499370898",
  "out": "nid 0499370898",
  "enable": [
   "iran_national_id"
  ]
 },
 {
  "in": "token: <redacted>",
  "out": "token: <redacted>"
 },
 {
  "in": "سلام password=راز1 تمام",
  "out": "سلام password=<redacted> تمام"
 }
]
''';

const String partVectors = r'''
[
 {
  "in": [
   "token:",
   "abc123xyz"
  ],
  "out": [
   "token:",
   "<redacted>"
  ]
 },
 {
  "in": [
   "token",
   "abc123xyz"
  ],
  "out": [
   "token",
   "<redacted>"
  ]
 },
 {
  "in": [
   "my password =",
   "hunter2"
  ],
  "out": [
   "my password =",
   "<redacted>"
  ]
 },
 {
  "in": [
   "got accessToken: ",
   "abc",
   7
  ],
  "out": [
   "got accessToken: ",
   "<redacted>",
   7
  ]
 },
 {
  "in": [
   "otp:",
   123456
  ],
  "out": [
   "otp:",
   "<redacted>"
  ]
 },
 {
  "in": [
   "token:",
   {
    "a": "b"
   }
  ],
  "out": [
   "token:",
   "<redacted>"
  ]
 },
 {
  "in": [
   "auth.token:",
   "abc"
  ],
  "out": [
   "auth.token:",
   "<redacted>"
  ]
 },
 {
  "in": [
   "auth.token=abc"
  ],
  "out": [
   "auth.token=<redacted>"
  ]
 },
 {
  "in": [
   "token:",
   null
  ],
  "out": [
   "token:",
   null
  ]
 },
 {
  "in": [
   "token:",
   true
  ],
  "out": [
   "token:",
   true
  ]
 },
 {
  "in": [
   "token:",
   ""
  ],
  "out": [
   "token:",
   ""
  ]
 },
 {
  "in": [
   "the token expired",
   "at noon"
  ],
  "out": [
   "the token expired",
   "at noon"
  ]
 },
 {
  "in": [
   "refresh the token",
   "now"
  ],
  "out": [
   "refresh the token",
   "now"
  ]
 },
 {
  "in": [
   "count:",
   "5"
  ],
  "out": [
   "count:",
   "5"
  ]
 },
 {
  "in": [
   "tokenizer:",
   "fast"
  ],
  "out": [
   "tokenizer:",
   "fast"
  ]
 },
 {
  "in": [
   "%cuser %s token: %s",
   "color:red",
   "ali",
   "abc123"
  ],
  "out": [
   "%cuser %s token: %s",
   "color:red",
   "ali",
   "<redacted>"
  ],
  "web": true
 },
 {
  "in": [
   "100%% token=%s",
   "abc"
  ],
  "out": [
   "100%% token=%s",
   "<redacted>"
  ],
  "web": true
 }
]
''';
