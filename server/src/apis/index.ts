import { default as request } from './request';

export const getSpyRoom = (group: string = '') => {
  return request.get<I.SpyRoomList>(`/room/list`, {
    params: group?.trim()
      ? {
          group,
        }
      : {},
  });
};

export const getSpyLogs = (params: {
  project?: string;
  title?: string;
  roomId?: string;
  page: number;
  size: number;
}) => {
  return request.get<I.SpyLogList>(`/log/list`, {
    params: {
      ...params,
    },
  });
};

export const deleteSpyLog = (fileIds: string[]) => {
  const params = Object.values(fileIds).reduce((acc, cur) => {
    acc.append('fileId', cur);
    return acc;
  }, new URLSearchParams());
  return request.delete<I.SpyLogList>(`/log/delete?${params.toString()}`);
};

export const checkRoomSecret = (params: {
  address: string;
  secret: string;
}) => {
  return request.get<I.Response<any>>('/room/check', {
    params,
  });
};

export const requestAuthStatus = () => {
  return request.get<I.Response<{ passwordConfigured: boolean }>>(
    '/auth/status',
  );
};

export const requestLogin = (data: { password: string }) => {
  return request.post<I.AuthVerifyResult>('/auth/verify', {
    data,
  });
};

export const requestGetLogFileContent = async (url: string) => {
  if (!request.isSameApiOrigin(url)) {
    throw new Error('Refusing to load a recording from another origin');
  }
  return request.get<any>(url);
};

/** Readable without a password. Optional `project` merges project overrides. */
export const getRemoteSettings = (project?: string) => {
  return request.get<I.Response<I.RemoteSettingsResponse>>('/settings', {
    params: project?.trim() ? { project: project.trim() } : {},
  });
};

/** `version` must be the stored one, else the server answers 409. */
export const saveRemoteSettings = (payload: I.SaveRemoteSettingsPayload) => {
  return request.put<I.Response<I.RemoteSettingsResponse>>('/settings', {
    data: payload,
  });
};

/** Revision history of saved remote settings. */
export const getRemoteSettingsHistory = () => {
  return request.get<I.Response<I.RemoteSettingsHistoryEntry[]>>(
    '/settings/history',
  );
};

/** Restores a previous revision by `targetVersion`. */
export const rollbackRemoteSettings = (
  payload: I.RollbackRemoteSettingsPayload,
) => {
  return request.post<I.Response<I.RemoteSettingsResponse>>(
    '/settings/rollback',
    {
      data: payload,
    },
  );
};
