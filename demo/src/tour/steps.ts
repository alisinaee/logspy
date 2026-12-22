/** The ten things the tour has the visitor do. */

export interface Step {
  id: string;
  label: string;
  task: string;
  code: string;
  /** Where the visitor acts. */
  where: 'phone' | 'panel' | 'coach';
  /** Panel tab to open, and to ring. */
  tab: string;
  /** Actions "Show me" runs on the phone. */
  run?: string[];
  /** What to do when the phone or panel cannot do it here. */
  extra?: string;
}

export const STEPS: Step[] = [
  {
    id: 'console',
    label: 'Console with data',
    task: 'Tap Add on a product, then open the data in Console.',
    code: "LogSpy.log('Cart updated', data: {'items': 2, 'total': 64});",
    where: 'phone',
    tab: 'Console',
    run: ['Add to cart'],
  },
  {
    id: 'network',
    label: 'Network and cURL',
    task: 'Tap Checkout, then open the request’s menu and copy it as cURL.',
    code: 'dio.interceptors.add(LogSpyDioInterceptor());',
    where: 'phone',
    tab: 'Network',
    run: ['Add to cart', 'Checkout'],
    extra: 'The Authorization header arrives hidden.',
  },
  {
    id: 'errors',
    label: 'Errors with stack trace',
    task: 'Tap Simulate checkout crash, then open the error’s stack trace.',
    code: 'void main() => LogSpy.run(() => runApp(const MyApp()));',
    where: 'phone',
    tab: 'Console',
    run: ['Break checkout'],
  },
  {
    id: 'routes',
    label: 'Screens timeline',
    task: 'Tap a product, go back, and follow it in Routes.',
    code: 'navigatorObservers: [LogSpy.navigatorObserver],',
    where: 'phone',
    tab: 'Routing',
    run: ['Open product', 'Go back'],
  },
  {
    id: 'storage',
    label: 'Storage',
    task: 'Change a switch in Prefs, then press Refresh in Storage.',
    code: '// SharedPreferences is read when you ask for it',
    where: 'phone',
    tab: 'Storage',
    run: ['Change a setting'],
  },
  {
    id: 'viewer',
    label: 'Viewer on the phone',
    task: 'Tap the purple LS button on the phone, then press Done.',
    code: 'builder: LogSpy.overlay,',
    where: 'phone',
    tab: '',
    run: ['Open viewer'],
  },
  {
    id: 'recording',
    label: 'Record and replay',
    task: 'Press Record in the panel and use the phone. Press Save, write a note, then open it in Recordings.',
    code: "await LogSpy.saveRecording(note: 'Checkout fails');",
    where: 'panel',
    tab: 'Console',
  },
  {
    id: 'remote-control',
    label: 'Tracking off and on',
    task: 'In the panel, switch Tracking off, then on again.',
    code: 'LogSpyConfig(tracking: LogSpyTracking.onDemand)',
    where: 'panel',
    tab: 'Console',
  },
  {
    id: 'actions',
    label: 'Run an action',
    task: 'In the panel, open Actions, pick Add to cart and watch the phone.',
    code: "LogSpy.addAction('Clear cart', cart.clear);",
    where: 'panel',
    tab: 'Console',
    run: ['Add to cart'],
  },
  {
    id: 'many-devices',
    label: 'Many devices',
    task: 'Open Many devices and turn tracking on for one of them.',
    code: 'flutter pub add logspy',
    where: 'coach',
    tab: '',
  },
];

/** Links written for the earlier tour. */
export const ALIASES: Record<string, string> = { talker: 'console', system: 'viewer', mcp: 'recording' };
