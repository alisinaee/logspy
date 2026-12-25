import { RequestFailed } from '@/apis/RequestFailed';
import { locateServerError } from './server-errors';

export interface ServerFieldError {
  project: string;
  /** The key as the tabs look errors up, with the project prefix. */
  errorKey: string;
  tab: string;
  message: string;
}

export interface SaveFailure {
  kind: 'conflict' | 'login' | 'message';
  message: string;
  field?: ServerFieldError;
}

const fieldError = (
  message: string,
  projects: string[],
): ServerFieldError | undefined => {
  const found = locateServerError(message, projects);
  if (!found?.tab) return undefined;
  const prefix = found.project ? `projects.${found.project}.` : '';
  return {
    project: found.project,
    errorKey: `${prefix}${found.key}`,
    tab: found.tab,
    message,
  };
};

export const describeSaveError = (
  err: unknown,
  projects: string[],
): SaveFailure => {
  const status = err instanceof RequestFailed ? err.statusCode : 0;
  const message = (err as Error)?.message || 'Could not save settings.';
  if (status === 409) return { kind: 'conflict', message };
  if (status === 401) {
    return { kind: 'login', message: 'Sign in again. Your draft is kept.' };
  }
  if (status === 403) {
    return {
      kind: 'message',
      message:
        'This server has no panel password. Set AUTH_PASSWORD to save settings.',
    };
  }
  return {
    kind: 'message',
    message,
    field: status === 400 ? fieldError(message, projects) : undefined,
  };
};
