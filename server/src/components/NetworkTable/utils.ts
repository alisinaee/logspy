import { getObjectKeys, ResolvedNetworkInfo } from '@/utils';
import { isFailed, semanticSize, socketState } from './request-info';

export { semanticSize };

export function downloadFile(filename: string, url: string) {
  const aTag = document.createElement('a');
  aTag.download = filename;
  aTag.href = url;
  document.body.append(aTag);
  aTag.click();
  aTag.remove();
}
export function dataUrlToBlob(data: string) {
  try {
    const arr = data.split(',');
    const mime = arr[0].match(/:(.*?);/)![1];
    const rest = atob(arr[1]);
    let restLen = rest.length;
    const uint8List = new Uint8Array(restLen);
    // eslint-disable-next-line no-plusplus
    while (restLen--) {
      uint8List[restLen] = rest.charCodeAt(restLen);
    }
    return {
      blob: new Blob([uint8List], { type: mime }),
      mime,
    };
  } catch (e) {
    return {
      blob: null,
      mime: null,
      data,
    };
  }
}
export interface StatusInfo {
  status: 'unknown' | 'pending' | 'success' | 'error' | 'redirect';
  text: 'Unknown' | 'Pending' | 'Failed' | string | number;
  /** Set for a WebSocket, which has a state instead of an HTTP status. */
  socket?: ReturnType<typeof socketState>;
}
export function getStatusInfo(row: ResolvedNetworkInfo): StatusInfo {
  let statusType: StatusInfo['status'] = 'unknown';
  let statusText: StatusInfo['text'] = 'Unknown';

  if (row.requestType === 'websocket') {
    const socket = socketState(row);
    if (socket.state === 'pending') statusType = 'pending';
    else if (isFailed(row)) statusType = 'error';
    else if (socket.state === 'open') statusType = 'success';
    const words = {
      pending: 'Pending',
      open: 'Open',
      error: 'Error',
      closed: `Closed ${socket.code}`,
    };
    return { status: statusType, text: words[socket.state], socket };
  }

  const { readyState, status, responseType } = row;
  const code = Number(status);
  if (code < 200) {
    if (readyState <= 1) {
      statusType = 'pending';
      statusText = 'Pending';
    } else {
      const isResource = responseType === 'resource';
      statusType = isResource ? 'unknown' : 'error';
      statusText = isResource ? 'Unknown' : 'Failed';
    }
  } else {
    if (code < 300) {
      statusType = 'success';
    } else if (code < 400) {
      statusType = 'redirect';
    } else {
      statusType = 'error';
    }
    statusText = code;
  }
  return {
    status: statusType,
    text: statusText,
  };
}

export function getTime(time: number) {
  if (time < 1000) return `${Math.ceil(time)} ms`;
  if (time < 60 * 1000) return `${(time / 1000).toFixed(2)} s`;
  return `${(time / 60 / 1000).toFixed(1)} min`;
}

export function validValues(value: any) {
  return value !== null && getObjectKeys(value).length > 0 ? value : null;
}

export function validEntries(
  value: [string, string][] | null,
): value is [string, string][] {
  if (value !== null && value.length > 0) return true;
  return false;
}

export const getContentType = (
  headers: ResolvedNetworkInfo['requestHeader'],
) => {
  if (!headers) return 'text/plain';
  const contentType = headers.find(
    ([key]) => key.toLowerCase() === 'content-type',
  );
  return contentType?.[1] || 'text/plain';
};

export const getRowClassName = (row: ResolvedNetworkInfo) => {
  if (row.responseType === 'resource' && row.status === 0) return 'unknown';

  if (row.readyState === 4 && (row.status === 0 || Number(row.status) >= 400))
    return 'error';

  return '';
};

/** Best-effort payload size: Content-Length header, else string length. */
export const getSizeText = (row: ResolvedNetworkInfo) => {
  // A cut body is shorter than the response was.
  const total = row.responseTruncated?.total;
  if (typeof total === 'number') return semanticSize(total);
  if (row.responseTruncated) return '-';
  const header = row.responseHeader?.find(
    ([key]) => key.toLowerCase() === 'content-length',
  );
  const fromHeader = header ? Number(header[1]) : NaN;
  if (Number.isFinite(fromHeader)) return semanticSize(fromHeader);
  if (typeof row.response === 'string' && row.response.length)
    return semanticSize(row.response.length);
  return '-';
};
