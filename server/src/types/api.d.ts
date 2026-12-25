declare namespace I {
  export interface SpyConnection {
    address: string;
    name: string;
    userId: string;
  }
  export interface SpyRoom {
    createdAt: string;
    activeAt: string;
    connections: SpyConnection[];
    address: string;
    group: string;
    name: string; // TODO this `name` is used for browser and os info, should be reconsidered.
    password: string;
    tags: Record<string, any>;
    useSecret: boolean;
  }

  export interface SpyLog {
    createdAt: string;
    updatedAt: string;
    status: 'Created' | 'Saved' | 'Error' | 'Unknown';
    size: number;
    fileId: string;
    name: string;
    tags: {
      key: string;
      value: string;
    }[];
    [k: string]: any;
  }

  export type ButtonAlignment =
    | 'right-top'
    | 'right-center'
    | 'right-bottom'
    | 'left-top'
    | 'left-center'
    | 'left-bottom';

  export type ViewerTabId =
    | 'console'
    | 'network'
    | 'routes'
    | 'errors'
    | 'storage'
    | 'system';

  export type BuiltInMenuItemId =
    | 'tracking'
    | 'recording'
    | 'status'
    | 'details'
    | 'debugLink'
    | 'keepLogs'
    | 'viewLogs'
    | 'settings'
    | 'upload'
    | 'actions';

  export interface RemoteSettingsData {
    reports: {
      errors: boolean | null;
      requests: boolean | null;
      breadcrumbs: number | null;
    };
    privacy: {
      headers: string[];
      keys: string[];
      patterns: string[];
      maxBodyBytes: number | null;
      bodyPreviewBytes: number | null;
      urlLimits: Record<string, number>;
    };
    capture: {
      print: boolean | null;
      debugPrint: boolean | null;
      errors: boolean | null;
      network: boolean | null;
      ioHttpClient: boolean | null;
      routes: boolean | null;
      storage: boolean | null;
      ignoreUrls: string[];
    };
    tracking: {
      mode: 'always' | 'on-demand' | null;
      keepLastRun: boolean | null;
      remoteControl: boolean | null;
      timeZone: string | null;
      title: string | null;
    };
    ui: {
      showButton: boolean | null;
      title: string | null;
      followAppTheme: boolean | null;
      openWithTwoFingerHold: boolean | null;
      button: {
        label: string | null;
        size: number | null;
        idleOpacity: number | null;
        alignment: ButtonAlignment | null;
      };
      tabs: ViewerTabId[] | null;
      hiddenMenuItems: BuiltInMenuItemId[];
    };
    theme: {
      preset: 'dark' | 'light' | 'app' | null;
      accent: string | null;
      colors: Record<string, string>;
      radius: number | null;
      fontFamily: string | null;
      monoFontFamily: string | null;
    };
    strings: {
      textDirection: 'auto' | 'ltr' | 'rtl' | null;
      overrides: Record<string, string>;
      terms: Record<string, string>;
    };
  }

  export interface RemoteSettingsResponse {
    schemaVersion: number;
    version: number;
    updatedAt: string;
    note?: string;
    editable: boolean;
    settings: RemoteSettingsData;
    projects: Record<string, RemoteSettingsData>;
    project?: string;
  }

  export interface SaveRemoteSettingsPayload {
    version: number;
    settings: RemoteSettingsData;
    projects?: Record<string, RemoteSettingsData>;
    note?: string;
  }

  export interface RemoteSettingsHistoryEntry {
    version: number;
    savedAt: string;
    updatedAt?: string;
    note?: string;
    settings: RemoteSettingsData;
    projects?: Record<string, RemoteSettingsData>;
    changedKeys?: string[];
    summary?: string;
  }

  export interface RollbackRemoteSettingsPayload {
    version: number;
    targetVersion: number;
    note?: string;
  }

  interface Response<T> {
    code: number | string;
    message: string;
    success: boolean;
    data: T;
  }

  export type SpyRoomList = Response<SpyRoom[]>;

  export type SpyLogList = Response<{
    total: number;
    data: SpyLog[];
  }>;

  export type AuthVerifyResult = Response<{
    token: string;
    message: string;
    expiresIn: number;
  }>;
}

// Recursive Required
type RRequired<T> = {
  [K in keyof T]-?: T[K] extends Array<infer U>
    ? Array<RRequired<U>>
    : T[K] extends object
    ? RRequired<T[K]>
    : Required<T[K]>;
};
