import { useMemo } from 'react';
import copy from 'copy-to-clipboard';
import { ArrowLeft, Copy, Download, MapPin, Route } from 'lucide-react';
import type { SpyConsole } from '@huolala-tech/page-spy-types';
import { ConsoleList } from '@/components/ConsoleList';
import { NetworkTable } from '@/components/NetworkTable';
import { NetworkDetail } from '@/components/NetworkTable/NetworkDetail';
import { StatusCode } from '@/components/NetworkTable/StatusCode';
import {
  buildCurlCommand,
  responseLogText,
} from '@/components/NetworkTable/body-codec';
import { methodLabel } from '@/components/NetworkTable/request-info';
import { PanelEmpty } from '@/components/panel';
import { Button } from '@/components/ui/button';
import type { WorkspaceTab } from '@/store/devtools-tabs';
import { ResolvedNetworkInfo } from '@/utils';
import { formatDateTime } from '@/utils/clock';
import {
  consoleLineText,
  normalizeForExport,
  suggestDeviceLogName,
} from '@/utils/device-session';
import {
  routeAddressOf,
  routeTitleOf,
  type FlowRouteNode,
} from '@/utils/flow-map.js';
import { message } from '@/utils/message';
import { routeWindow } from '@/utils/route-trace.js';
import { confirmLogFileName } from '../save-log-dialog';

const stepOf = (node: FlowRouteNode) =>
  node.from ? `${node.operation} from ${node.from}` : node.operation;

const networkBlock = (item: ResolvedNetworkInfo) => {
  const status =
    item.status == null || item.status === '' ? '' : String(item.status);
  const body =
    responseLogText(
      item.response,
      item.responseReason,
      item.responseTruncated,
    ) || '(empty)';
  const lines = [buildCurlCommand(item), ''];
  if (status) lines.push('# Status', status, '');
  lines.push('# Response', body);
  return lines.join('\n');
};

export const pageLogText = (
  node: FlowRouteNode,
  consoleRows: SpyConsole.DataItem[],
  networkRows: ResolvedNetworkInfo[],
) => {
  const consoleLines = consoleRows.map(
    (item) => `${formatDateTime(item.time)} ${consoleLineText(item)}`,
  );
  const networkBlocks = networkRows.map((item) => networkBlock(item));
  return [
    '# Page',
    routeTitleOf(node),
    [stepOf(node), routeAddressOf(node), node.jsonUrl]
      .filter(Boolean)
      .join('\n'),
    '',
    '# Console',
    consoleLines.join('\n') || '(none)',
    '',
    '# Network',
    networkBlocks.join('\n\n') || '(none)',
  ].join('\n');
};

export const downloadPageLogs = async (
  deviceId: string,
  node: FlowRouteNode,
  consoleRows: SpyConsole.DataItem[],
  networkRows: ResolvedNetworkInfo[],
) => {
  const fileName = await confirmLogFileName(
    suggestDeviceLogName(deviceId, routeTitleOf(node)),
  );
  if (!fileName) return;
  const blob = new Blob(
    [
      JSON.stringify(
        normalizeForExport({
          exportedAt: formatDateTime(new Date()),
          deviceId,
          section: 'route',
          page: {
            name: node.name,
            operation: node.operation,
            from: node.from,
            kind: node.kind,
            address: node.address,
            jsonUrl: node.jsonUrl,
            time: node.time,
          },
          console: consoleRows,
          network: networkRows,
        }),
        null,
        2,
      ),
    ],
    { type: 'application/json' },
  );
  const url = URL.createObjectURL(blob);
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = fileName.endsWith('.json') ? fileName : `${fileName}.json`;
  anchor.click();
  URL.revokeObjectURL(url);
};

interface OpenedTabViewProps {
  tab: WorkspaceTab;
  nodes: FlowRouteNode[];
  console: SpyConsole.DataItem[];
  network: ResolvedNetworkInfo[];
  deviceId: string;
  onSubTabChange: (subTab: 'console' | 'network') => void;
  onRevealOnMap: (nodeId: string) => void;
  onBackToMap: () => void;
  onOpenRouteTab?: (node: FlowRouteNode) => void;
}

export const OpenedTabView = ({
  tab,
  nodes,
  console: consoleMsg,
  network: networkMsg,
  deviceId,
  onSubTabChange,
  onRevealOnMap,
  onBackToMap,
  onOpenRouteTab,
}: OpenedTabViewProps) => {
  const resolvedNode = useMemo(() => {
    if (tab.kind !== 'route') return null;
    const exact = nodes.find((node) => node.id === tab.refId);
    if (exact) return exact;
    const first = nodes[0];
    if (first?.first && tab.nodeKey && (first.address || first.name) === tab.nodeKey) {
      return first;
    }
    return null;
  }, [tab.kind, tab.refId, tab.nodeKey, nodes]);

  const span = useMemo(
    () => (resolvedNode ? routeWindow(nodes, resolvedNode.id) : null),
    [nodes, resolvedNode],
  );

  const consoleRows = useMemo(
    () => (span ? consoleMsg.slice(span.startIndex, span.endIndex) : []),
    [consoleMsg, span],
  );

  const networkRows = useMemo(() => {
    if (!span) return [];
    return networkMsg.filter((item) => {
      const time = Number(item.startTime) || 0;
      return time >= span.start && time < span.end;
    });
  }, [networkMsg, span]);

  const resolvedRequest = useMemo(
    () =>
      tab.kind === 'network'
        ? networkMsg.find((item) => String(item.id) === tab.refId) || null
        : null,
    [tab.kind, tab.refId, networkMsg],
  );

  const resolvedError = useMemo(() => {
    if (tab.kind !== 'error') return null;
    const idx = consoleMsg.findIndex((item) => String(item.id) === tab.refId);
    if (idx < 0) return null;
    const entry = consoleMsg[idx];
    const context = consoleMsg.slice(Math.max(0, idx - 4), idx + 5);
    return { entry, context };
  }, [tab.kind, tab.refId, consoleMsg]);

  const ownerNode = useMemo(() => {
    const time =
      tab.kind === 'network'
        ? Number(resolvedRequest?.startTime) || 0
        : tab.kind === 'error'
        ? Number(resolvedError?.entry.time) || 0
        : 0;
    if (!time) return null;
    const visible = nodes.filter((n) => n.kind === 'page' || n.kind === 'dialog' || n.kind === 'sheet');
    for (let i = visible.length - 1; i >= 0; i -= 1) {
      if ((Number(visible[i].time) || 0) <= time) return visible[i];
    }
    return visible[0] || null;
  }, [tab.kind, resolvedRequest, resolvedError, nodes]);

  if (tab.kind === 'route') {
    if (!resolvedNode || !span) {
      return (
        <PanelEmpty
          icon={<Route />}
          title="This step is no longer in the buffer"
          action={
            <Button type="button" variant="outline" size="sm" onClick={onBackToMap}>
              <ArrowLeft />
              Back to Flow Map
            </Button>
          }
        />
      );
    }
    const logTab = tab.subTab ?? 'console';
    return (
      <div className="flex h-full min-h-0 flex-col">
        <div className="flex shrink-0 flex-wrap items-center justify-between gap-2 border-b border-border bg-card px-3 py-2.5">
          <div className="min-w-0 flex-1">
            <div className="truncate text-sm font-semibold text-foreground">
              {routeTitleOf(resolvedNode)}
            </div>
            <div className="truncate font-mono text-xs text-muted-foreground">
              {[
                stepOf(resolvedNode),
                routeAddressOf(resolvedNode),
                resolvedNode.time > 0 ? formatDateTime(resolvedNode.time) : '',
              ]
                .filter(Boolean)
                .join(' · ')}
            </div>
            {resolvedNode.jsonUrl && (
              <div className="break-all font-mono text-xs text-muted-foreground">
                {resolvedNode.jsonUrl}
              </div>
            )}
          </div>
          <div className="flex shrink-0 flex-wrap items-center gap-1.5">
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() => {
                if (copy(pageLogText(resolvedNode, consoleRows, networkRows))) {
                  message.success('Copied');
                } else {
                  message.error('Copy failed');
                }
              }}
            >
              <Copy />
              Copy all
            </Button>
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() => {
                void downloadPageLogs(
                  deviceId,
                  resolvedNode,
                  consoleRows,
                  networkRows,
                );
              }}
            >
              <Download />
              Download all
            </Button>
            <Button
              type="button"
              size="sm"
              onClick={() => onRevealOnMap(resolvedNode.id)}
            >
              <MapPin />
              Reveal on Map
            </Button>
          </div>
        </div>

        <div className="flex shrink-0 gap-2 border-b border-border px-3 py-2">
          {(['console', 'network'] as const).map((key) => (
            <Button
              key={key}
              type="button"
              size="sm"
              variant={logTab === key ? 'default' : 'outline'}
              className="capitalize"
              onClick={() => onSubTabChange(key)}
            >
              {key}{' '}
              {key === 'console' ? consoleRows.length : networkRows.length}
            </Button>
          ))}
        </div>

        <div className="flex min-h-0 flex-1 flex-col">
          {logTab === 'console' ? (
            consoleRows.length ? (
              <div className="min-h-0 flex-1">
                <ConsoleList data={consoleRows} onScroll={() => undefined} />
              </div>
            ) : (
              <PanelEmpty
                icon={<Route />}
                title="No console logs on this page"
              />
            )
          ) : networkRows.length ? (
            <NetworkTable
              data={networkRows}
              filterType="All"
              filterKeyword=""
            />
          ) : (
            <PanelEmpty
              icon={<Route />}
              title="No network requests on this page"
            />
          )}
        </div>
      </div>
    );
  }

  if (tab.kind === 'network') {
    if (!resolvedRequest) {
      return (
        <PanelEmpty
          icon={<Route />}
          title="Request is no longer available"
          action={
            <Button type="button" variant="outline" size="sm" onClick={onBackToMap}>
              <ArrowLeft />
              Back to Flow Map
            </Button>
          }
        />
      );
    }
    return (
      <div className="flex h-full min-h-0 flex-col">
        <div className="flex shrink-0 flex-wrap items-center justify-between gap-2 border-b border-border bg-card px-3 py-2.5">
          <div className="min-w-0 flex-1">
            <div className="flex flex-wrap items-center gap-2">
              <StatusCode data={resolvedRequest} />
              <span className="font-mono text-sm font-semibold text-foreground">
                {methodLabel(resolvedRequest)}
              </span>
              <span className="truncate font-mono text-xs text-muted-foreground">
                {resolvedRequest.url}
              </span>
            </div>
          </div>
          <div className="flex shrink-0 items-center gap-1.5">
            {ownerNode && onOpenRouteTab && (
              <Button
                type="button"
                size="sm"
                variant="outline"
                onClick={() => onOpenRouteTab(ownerNode)}
              >
                Open Screen
              </Button>
            )}
            {ownerNode && (
              <Button
                type="button"
                size="sm"
                onClick={() => onRevealOnMap(ownerNode.id)}
              >
                <MapPin />
                Reveal on Map
              </Button>
            )}
          </div>
        </div>
        <div className="min-h-0 flex-1 overflow-y-auto">
          <NetworkDetail data={resolvedRequest} />
        </div>
      </div>
    );
  }

  // Error tab
  if (!resolvedError) {
    return (
      <PanelEmpty
        icon={<Route />}
        title="Error entry is no longer available"
        action={
          <Button type="button" variant="outline" size="sm" onClick={onBackToMap}>
            <ArrowLeft />
            Back to Flow Map
          </Button>
        }
      />
    );
  }

  const errorText = consoleLineText(resolvedError.entry);
  return (
    <div className="flex h-full min-h-0 flex-col">
      <div className="flex shrink-0 flex-wrap items-center justify-between gap-2 border-b border-border bg-card px-3 py-2.5">
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-2">
            <span className="rounded bg-destructive/15 px-1.5 py-0.5 font-mono text-xs font-semibold text-destructive">
              ERROR
            </span>
            <span className="truncate text-sm font-semibold text-foreground">
              {errorText.split('\n')[0]}
            </span>
          </div>
          <div className="mt-0.5 font-mono text-xs text-muted-foreground">
            {ownerNode ? `${routeTitleOf(ownerNode)} · ` : ''}
            {resolvedError.entry.time
              ? formatDateTime(resolvedError.entry.time)
              : ''}
          </div>
        </div>
        <div className="flex shrink-0 items-center gap-1.5">
          <Button
            type="button"
            size="sm"
            variant="outline"
            onClick={() => {
              if (copy(errorText)) message.success('Copied');
              else message.error('Copy failed');
            }}
          >
            <Copy />
            Copy
          </Button>
          {ownerNode && onOpenRouteTab && (
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() => onOpenRouteTab(ownerNode)}
            >
              Open Screen
            </Button>
          )}
          {ownerNode && (
            <Button
              type="button"
              size="sm"
              onClick={() => onRevealOnMap(ownerNode.id)}
            >
              <MapPin />
              Reveal on Map
            </Button>
          )}
        </div>
      </div>

      <div className="flex min-h-0 flex-1 flex-col gap-3 overflow-y-auto p-3">
        <section className="shrink-0 rounded-lg border border-destructive/40 bg-destructive/10 p-3">
          <div className="mb-1.5 text-xs font-semibold uppercase tracking-wide text-destructive">
            Error Message / Stack
          </div>
          <pre className="overflow-x-auto whitespace-pre-wrap font-mono text-xs text-foreground">
            {errorText}
          </pre>
        </section>

        <section className="flex min-h-[240px] flex-1 flex-col overflow-hidden rounded-lg border border-border bg-card">
          <div className="shrink-0 border-b border-border px-3 py-2 text-xs font-semibold uppercase tracking-wide text-muted-foreground">
            Surrounding Console Context
          </div>
          <div className="min-h-0 flex-1">
            <ConsoleList
              data={resolvedError.context}
              onScroll={() => undefined}
            />
          </div>
        </section>
      </div>
    </div>
  );
};
