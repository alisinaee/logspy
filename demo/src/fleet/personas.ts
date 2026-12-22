/** Who the simulated devices are, and what their users do. */

export type Problem = 'checkout' | 'session' | 'upload';

export interface Persona {
  os: 'android' | 'ios' | 'macos' | 'windows' | 'linux';
  osVersion: string;
  osLabel: string;
  model: string;
  app: string;
  project: string;
  userId: string;
  userName: string;
  plan: 'free' | 'pro' | 'team';
  problem?: Problem;
  actions: string[];
}

const SYSTEMS = [
  ['android', '15', 'Pixel 9'],
  ['ios', '18.5', 'iPhone 16'],
  ['android', '14', 'Galaxy S23'],
  ['macos', '15.2', 'MacBook Air'],
  ['windows', '10.0', 'ThinkPad X1'],
  ['ios', '17.6', 'iPhone 13'],
  ['linux', '6.8', 'Framework 13'],
  ['android', '13', 'Redmi Note 12'],
] as const;

const OS_LABEL = { android: 'Android', ios: 'iOS', macos: 'macOS', windows: 'Windows', linux: 'Linux' } as const;

const APPS = ['Kettle Shop', 'Parcel Post', 'Trail Mix', 'Ledger Lite', 'Studio Desk', 'Green Grocer'];

const NAMES = [
  'Sara Karimi', 'Jonas Weber', 'Mei Tanaka', 'Omar Haddad', 'Lucia Romero', 'Nils Berg',
  'Priya Nair', 'Diego Alves', 'Hana Novak', 'Kofi Mensah', 'Elena Petrova', 'Sam Okafor',
  'Yuki Mori', 'Farah Aziz', 'Liam Byrne', 'Noor Saleh', 'Ines Costa', 'Mateo Cruz',
  'Ada Kowalski', 'Ravi Patel', 'Zoe Martin', 'Emre Yilmaz', 'Ana Silva', 'Theo Laurent',
];

/** The first of these is what the guide asks the tester to find. */
const PROBLEMS: Record<number, Problem> = { 0: 'checkout', 5: 'session', 10: 'upload', 17: 'checkout' };

const ACTIONS = [
  ['Retry checkout', 'Clear cart', 'Open product'],
  ['Refresh feed', 'Sign out', 'Clear cache', 'Open product'],
  ['Clear cart', 'Sync now', 'Open profile'],
];

export const REPORTS: Record<Problem, string> = {
  checkout: 'Says checkout fails',
  session: 'Says the feed is empty',
  upload: 'Says the photo will not upload',
};

export function persona(i: number): Persona {
  const [os, osVersion, model] = SYSTEMS[i % SYSTEMS.length];
  const app = APPS[(i + Math.floor(i / APPS.length)) % APPS.length];
  const userName = NAMES[i % NAMES.length];
  return {
    os,
    osVersion,
    osLabel: `${OS_LABEL[os]} ${os === 'windows' ? '11' : osVersion}`,
    model,
    app,
    project: app.toLowerCase().replace(/\s+/g, '-'),
    userId: `u_${1042 + i * 37}`,
    userName,
    plan: (['pro', 'free', 'team'] as const)[i % 3],
    problem: PROBLEMS[i],
    actions: ACTIONS[i % ACTIONS.length],
  };
}

export interface Call {
  method: 'GET' | 'POST' | 'PUT';
  path: string;
  body?: unknown;
  status: number;
  response: unknown;
}

export type Step =
  | { go: string }
  | { log: string; data?: Record<string, unknown>; level?: 'info' | 'warn' | 'error' | 'log' }
  | { call: Call }
  | { error: string };

const ITEMS = [
  { sku: 'kt-01', name: 'Steel kettle', price: 39 },
  { sku: 'mg-12', name: 'Stone mug', price: 14 },
  { sku: 'tw-07', name: 'Linen towel', price: 11 },
];

/** One round of a user's day: shop, product, checkout, feed, profile. */
export function script(p: Persona, round: number): Step[] {
  const item = ITEMS[(round + p.userName.length) % ITEMS.length];
  const cart = { items: 1 + (round % 3), total: item.price * (1 + (round % 3)), currency: 'EUR' };

  const checkout: Step[] =
    p.problem === 'checkout'
      ? [
          { call: { method: 'POST', path: '/v1/orders', body: { ...cart, coupon: null }, status: 500, response: { error: 'internal', message: 'tax service: null region' } } },
          { error: `StateError: Checkout failed with HTTP 500\n#0      CheckoutRepository.submit (package:shop/checkout/repository.dart:58:7)\n#1      CheckoutController.pay (package:shop/checkout/controller.dart:31:5)` },
        ]
      : [
          { call: { method: 'POST', path: '/v1/orders', body: cart, status: 201, response: { orderId: `ord_${7000 + round}`, state: 'paid' } } },
          { log: 'Order placed', data: cart },
        ];

  const feed: Step[] =
    p.problem === 'session'
      ? [
          { call: { method: 'GET', path: '/v1/feed?page=1', status: 401, response: { error: 'token_expired' } } },
          { log: 'Session expired, showing an empty feed', level: 'warn' },
        ]
      : [{ call: { method: 'GET', path: '/v1/feed?page=1', status: 200, response: { posts: [{ id: 1, title: 'New in store' }, { id: 2, title: 'Weekend offers' }], next: 2 } } }];

  const profile: Step[] =
    p.problem === 'upload'
      ? [
          { call: { method: 'PUT', path: '/v1/me/photo', body: { bytes: 9_437_184, type: 'image/jpeg' }, status: 413, response: { error: 'payload_too_large', limit: 5_242_880 } } },
          { error: `HttpException: Upload failed with HTTP 413\n#0      ProfileRepository.upload (package:shop/profile/repository.dart:72:9)` },
        ]
      : [{ call: { method: 'GET', path: '/v1/me', status: 200, response: { id: p.userId, name: p.userName, plan: p.plan } } }];

  return [
    { go: '/shop' },
    { call: { method: 'GET', path: '/v1/products', status: 200, response: { products: ITEMS } } },
    { go: `/product/${item.sku}` },
    { log: 'Cart updated', data: { action: 'add', product: item.sku, ...cart } },
    { go: '/checkout' },
    ...checkout,
    { go: '/feed' },
    ...feed,
    { log: round % 4 === 3 ? 'Image cache is 82% full' : 'Feed rendered', level: round % 4 === 3 ? 'warn' : 'log' },
    { go: '/profile' },
    ...profile,
  ];
}
