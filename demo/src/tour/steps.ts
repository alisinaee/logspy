/** Structured sections, steps, and sub-steps for the interactive LOGSPY tour. */

export type TourMode = 'general' | 'all';

export interface TourSection {
  id: string;
  num: string;
  title: string;
  subtitle: string;
}

export interface SubStep {
  id: string;
  label: string;
}

export interface Step {
  id: string;
  sectionId: string;
  label: string;
  shortDesc: string;
  task: string;
  code: string;
  /** Where the visitor primarily acts. */
  where: 'phone' | 'panel' | 'both' | 'coach';
  /** Panel tab to open and spotlight. */
  tab: string;
  /** Sub-steps animated one by one in the sidebar during "Show me". */
  subSteps: SubStep[];
  /** Actions "Show me" runs on the phone. */
  run?: string[];
  /** Extra context note. */
  extra?: string;
  /** Whether the automated agent opens the virtual keyboard in this step. */
  usesKeyboard?: boolean;
}

export const SECTIONS: TourSection[] = [
  {
    id: 'capture',
    num: '01',
    title: 'Live Capture',
    subtitle: 'Real-time logs, network, crashes & navigation',
  },
  {
    id: 'device',
    num: '02',
    title: 'Device & On-Device',
    subtitle: 'Storage, hardware info & in-app viewer',
  },
  {
    id: 'control',
    num: '03',
    title: 'Remote Control & Replays',
    subtitle: 'Control live phones & share bug sessions',
  },
  {
    id: 'scale',
    num: '04',
    title: 'Policy, Lab & Fleet',
    subtitle: 'Remote rules, simulation & multi-device wall',
  },
];

export const STEPS: Step[] = [
  // 01 · Live Capture
  {
    id: 'console',
    sectionId: 'capture',
    label: 'Console & Structured Data',
    shortDesc: 'Live print lines and expandable JSON payloads.',
    task: 'Tap Add on a product, watch it stream into Console, then expand and filter the data.',
    code: "LogSpy.log('Cart updated', data: {'items': 2, 'total': 64});",
    where: 'phone',
    tab: 'Console',
    usesKeyboard: true,
    run: ['Add to cart'],
    subSteps: [
      { id: 'add', label: 'Add item on phone' },
      { id: 'stream', label: 'Watch structured log stream' },
      { id: 'filter', label: 'Expand payload & filter logs' },
    ],
  },
  {
    id: 'network',
    sectionId: 'capture',
    label: 'Network & Secret Redaction',
    shortDesc: 'Timing, status codes, redacted headers & cURL.',
    task: 'Tap Checkout, inspect the request in Network, and copy it as cURL.',
    code: 'dio.interceptors.add(LogSpyDioInterceptor());',
    where: 'phone',
    tab: 'Network',
    run: ['Add to cart', 'Checkout'],
    extra: 'The Authorization header arrives hidden as <redacted> before leaving the device.',
    subSteps: [
      { id: 'checkout', label: 'Send POST /posts checkout' },
      { id: 'inspect', label: 'Inspect redacted Authorization header' },
      { id: 'curl', label: 'Copy request as cURL' },
    ],
  },
  {
    id: 'errors',
    sectionId: 'capture',
    label: 'Errors & Stack Traces',
    shortDesc: 'Flutter & async crashes alongside Sentry.',
    task: 'Trigger a checkout crash and open its full Dart stack trace in Console.',
    code: 'void main() => LogSpy.run(() => runApp(const MyApp()));',
    where: 'phone',
    tab: 'Console',
    run: ['Break checkout'],
    subSteps: [
      { id: 'crash', label: 'Trigger checkout crash' },
      { id: 'spot', label: 'Spot uncaught error in Console' },
      { id: 'stack', label: 'Inspect full stack trace' },
    ],
  },
  {
    id: 'routes',
    sectionId: 'capture',
    label: 'User Flow Map',
    shortDesc: 'Every screen on a map, with a minimap and replay.',
    task: 'Open a product screen, go back, and follow it in Routes.',
    code: 'navigatorObservers: [LogSpy.navigatorObserver],',
    where: 'phone',
    tab: 'Routing',
    run: ['Open product', 'Go back'],
    subSteps: [
      { id: 'push', label: 'Open product detail screen' },
      { id: 'pop', label: 'Navigate back to Shop' },
      { id: 'timeline', label: 'Review the flow map in Routes' },
    ],
  },

  // 02 · Device & On-Device
  {
    id: 'storage',
    sectionId: 'device',
    label: 'Storage Inspector',
    shortDesc: 'Read SharedPreferences on demand.',
    task: 'Change a setting in Prefs, then refresh Storage in the panel to inspect updated keys.',
    code: '// SharedPreferences is read when you ask for it',
    where: 'both',
    tab: 'Storage',
    run: ['Change a setting'],
    subSteps: [
      { id: 'mutate', label: 'Update demo_user preference' },
      { id: 'switch', label: 'Switch to Storage tab' },
      { id: 'refresh', label: 'Refresh live SharedPreferences' },
    ],
  },
  {
    id: 'system',
    sectionId: 'device',
    label: 'Device & System Info',
    shortDesc: 'OS, model, SDK plugins & live telemetry.',
    task: 'Open the System tab to inspect device hardware, OS details, and SDK capabilities.',
    code: "LogSpy.identify('demo-1042', traits: {'plan': 'pro'});",
    where: 'panel',
    tab: 'System',
    subSteps: [
      { id: 'open', label: 'Open System diagnostics tab' },
      { id: 'inspect', label: 'Inspect OS, model & SDK version' },
      { id: 'telemetry', label: 'Verify live connection telemetry' },
    ],
  },
  {
    id: 'viewer',
    sectionId: 'device',
    label: 'On-Device Viewer (LS)',
    shortDesc: 'Full debugging overlay right on the phone.',
    task: 'Tap the floating purple LS bubble on the phone to browse logs without a laptop.',
    code: 'builder: LogSpy.overlay,',
    where: 'phone',
    tab: '',
    run: ['Open viewer'],
    subSteps: [
      { id: 'bubble', label: 'Tap floating purple LS bubble' },
      { id: 'browse', label: 'Inspect logs directly on phone' },
      { id: 'continue', label: 'Continue to remote control' },
    ],
  },

  // 03 · Remote Control & Replays
  {
    id: 'remote-control',
    sectionId: 'control',
    label: 'Tracking On Demand',
    shortDesc: 'Pause or enable capture per device remotely.',
    task: 'Switch Tracking off in the panel to silence the phone, then turn it back on.',
    code: 'LogSpyConfig(tracking: LogSpyTracking.onDemand)',
    where: 'panel',
    tab: 'Console',
    subSteps: [
      { id: 'off', label: 'Switch Tracking OFF in panel' },
      { id: 'paused', label: 'Confirm capture pauses cleanly' },
      { id: 'on', label: 'Switch Tracking back ON' },
    ],
  },
  {
    id: 'actions',
    sectionId: 'control',
    label: 'Remote Actions & / Commands',
    shortDesc: 'Trigger registered app helpers from the panel.',
    task: 'Type /run Add to cart in Console or pick an item from Actions to drive the live phone.',
    code: "LogSpy.addAction('Add to cart', cart.add);",
    where: 'panel',
    tab: 'Console',
    usesKeyboard: true,
    run: ['Add to cart'],
    subSteps: [
      { id: 'type', label: 'Type /run Add to cart in console' },
      { id: 'exec', label: 'Run action on the live phone' },
      { id: 'menu', label: 'Verify phone reply & Actions menu' },
    ],
  },
  {
    id: 'recording',
    sectionId: 'control',
    label: 'Record & Replay Sessions',
    shortDesc: 'Save a bug session with a note for your team.',
    task: 'Press Record, reproduce checkout, save with a note, and replay it in Recordings.',
    code: "await LogSpy.saveRecording(note: 'Checkout fails');",
    where: 'both',
    tab: 'Console',
    usesKeyboard: true,
    subSteps: [
      { id: 'start', label: 'Start recording in panel' },
      { id: 'repro', label: 'Reproduce cart & checkout flow' },
      { id: 'save', label: 'Type bug note & save recording' },
      { id: 'replay', label: 'Replay saved session in Recordings' },
    ],
  },

  {
    id: 'phone-upload',
    sectionId: 'control',
    label: 'Upload Logs from the Phone',
    shortDesc: 'A tester sends the logs with a note, no panel needed.',
    task: 'Tap the LS bubble, tap Upload logs, write a note and tap Upload.',
    code: 'builder: LogSpy.overlay, // Upload logs is in the LS menu',
    where: 'phone',
    tab: 'Console',
    usesKeyboard: true,
    subSteps: [
      { id: 'open', label: 'Open the LS menu on the phone' },
      { id: 'upload', label: 'Tap Upload logs' },
      { id: 'note', label: 'Write the required note' },
      { id: 'send', label: 'Send the upload' },
    ],
  },

  // 04 · Policy, Lab & Fleet
  {
    id: 'admin-lab',
    sectionId: 'scale',
    label: 'Admin Settings & LOGSPY Lab',
    shortDesc: 'Remote privacy policy rules & live draft lab.',
    task: 'Open Settings to see remote redaction rules, then explore LOGSPY Lab without a phone.',
    code: '// Server policy overrides apply live without rebuilding',
    where: 'panel',
    tab: '',
    subSteps: [
      { id: 'settings', label: 'Open Settings for remote privacy rules' },
      { id: 'lab', label: 'Open LOGSPY Lab to test draft rules' },
      { id: 'return', label: 'Return to live device panel' },
    ],
  },
  {
    id: 'many-devices',
    sectionId: 'scale',
    label: 'Many Devices (Fleet)',
    shortDesc: 'Monitor up to 24 simulated devices at once.',
    task: 'Open Many Devices, turn Tracking on for a failing phone, and inspect its network error.',
    code: 'flutter pub add logspy && dart run logspy:setup',
    where: 'coach',
    tab: '',
    subSteps: [
      { id: 'open', label: 'Open Many Devices fleet wall' },
      { id: 'track', label: 'Pick a device & enable Tracking' },
      { id: 'find', label: 'Find the failing network request' },
    ],
  },
];

export const GENERAL_SECTION: TourSection = {
  id: 'general',
  num: '00',
  title: 'General Overview',
  subtitle: 'Full end-to-end walkthrough of LOGSPY in ~60s',
};

export const GENERAL_STEPS: Step[] = [
  {
    id: 'general-live',
    sectionId: 'general',
    label: 'Live Phone → Panel Stream',
    shortDesc: 'Tap in the app and watch structured logs appear.',
    task: 'Tap Hoodie + on the phone and watch the structured cart payload stream live into Console.',
    code: "LogSpy.log('Cart updated', data: {'items': 2, 'total': 128});",
    where: 'both',
    tab: 'Console',
    subSteps: [
      { id: 'tap', label: 'Tap Hoodie + on phone' },
      { id: 'stream', label: 'Watch structured log arrive in Console' },
      { id: 'expand', label: 'Expand JSON payload' },
    ],
  },
  {
    id: 'general-network',
    sectionId: 'general',
    label: 'Network Capture & Redaction',
    shortDesc: 'POST request, hidden secrets & cURL export.',
    task: 'Checkout on the phone, dismiss the dialog, inspect the redacted auth header, and copy cURL.',
    code: 'dio.interceptors.add(LogSpyDioInterceptor());',
    where: 'both',
    tab: 'Network',
    extra: 'Passwords, tokens, and Authorization headers are redacted on the device before sending.',
    subSteps: [
      { id: 'checkout', label: 'Scroll & tap Checkout on phone' },
      { id: 'dialog', label: 'Close Order confirmed dialog' },
      { id: 'curl', label: 'Inspect redacted auth & copy cURL' },
    ],
  },
  {
    id: 'general-crash-routes',
    sectionId: 'general',
    label: 'Screen Journey & Crash Trace',
    shortDesc: 'The user flow map plus uncaught Dart stack traces.',
    task: 'Navigate to /product and back, trigger a crash, then review the flow map in Routes and the stack trace in Console.',
    code: 'navigatorObservers: [LogSpy.navigatorObserver],',
    where: 'both',
    tab: 'Console',
    subSteps: [
      { id: 'routes', label: 'Push & pop /product screen' },
      { id: 'crash', label: 'Trigger checkout crash on phone' },
      { id: 'inspect', label: 'Check the flow map & stack trace' },
    ],
  },
  {
    id: 'general-remote',
    sectionId: 'general',
    label: 'Remote Control & On-Device Viewer',
    shortDesc: 'Run app actions from panel & open floating LS sheet.',
    task: 'Type /run Add to cart in Console to drive the phone, then tap the floating purple LS bubble.',
    code: "LogSpy.addAction('Add to cart', cart.add);",
    where: 'both',
    tab: 'Console',
    usesKeyboard: true,
    subSteps: [
      { id: 'run', label: 'Type /run Add to cart in Console' },
      { id: 'badge', label: 'Watch phone cart update live' },
      { id: 'bubble', label: 'Tap floating LS bubble for on-device viewer' },
    ],
  },
  {
    id: 'general-scale',
    sectionId: 'general',
    label: 'Admin Policy, Lab & Fleet',
    shortDesc: 'Remote config, draft sandbox & 24-device wall.',
    task: 'Preview remote Capture rules in Settings, dry-run them in LOGSPY Lab, then explore Fleet Wall.',
    code: 'flutter pub add logspy && dart run logspy:setup',
    where: 'panel',
    tab: '',
    subSteps: [
      { id: 'settings', label: 'Open remote Admin Settings' },
      { id: 'lab', label: 'Preview rules in LOGSPY Lab' },
      { id: 'fleet', label: 'Launch Many Devices Fleet Wall' },
    ],
  },
];

export function getTourData(mode: TourMode): { sections: TourSection[]; steps: Step[] } {
  return mode === 'general'
    ? { sections: [GENERAL_SECTION], steps: GENERAL_STEPS }
    : { sections: SECTIONS, steps: STEPS };
}

/** Backward-compatible links written for earlier tours. */
export const ALIASES: Record<string, string> = {
  talker: 'console',
  mcp: 'recording',
  admin: 'admin-lab',
  lab: 'admin-lab',
  settings: 'admin-lab',
};
