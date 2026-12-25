export type LogspySdkType =
  | 'logspy'
  | 'logspy-js'
  | 'logspy-rn'
  | 'logspy-swift'
  | 'logspy-android';

export const LOGSPY_SDK_TYPES: readonly LogspySdkType[];

export function isLogspyClient(type?: string | null): boolean;
export function isLogspyWebClient(type?: string | null): boolean;
export function isLogspyNativeClient(type?: string | null): boolean;
export function matchLogspyBrowser(
  uaString?: string,
): { type: LogspySdkType; version: string } | null;
