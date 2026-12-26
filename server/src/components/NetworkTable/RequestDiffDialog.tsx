import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { ResolvedNetworkInfo } from '@/utils';
import { methodLabel } from './request-info';
import { getTime } from './utils';

const formatHeaders = (headers?: Array<[string, string]>) =>
  headers && headers.length
    ? headers.map(([k, v]) => `${k}: ${v}`).join('\n')
    : '(empty)';

const formatBody = (value: unknown) => {
  if (value === null || value === undefined || value === '') return '(empty)';
  if (typeof value === 'string') return value;
  try {
    return JSON.stringify(value, null, 2);
  } catch {
    return String(value);
  }
};

const DiffRow = ({
  label,
  left,
  right,
}: {
  label: string;
  left: string;
  right: string;
}) => {
  const diff = left !== right;
  return (
    <div className="border-b border-border/50 pb-2">
      <div className="mb-1 flex items-center gap-2 text-xs font-semibold">
        <span>{label}</span>
        {diff && (
          <span className="rounded bg-warning/20 px-1.5 py-0.5 text-[10px] font-medium text-warning">
            Changed
          </span>
        )}
      </div>
      <div className="grid gap-2 md:grid-cols-2">
        <pre
          className={`m-0 max-h-48 overflow-auto rounded p-2 font-mono text-xs break-all whitespace-pre-wrap ${
            diff ? 'bg-destructive/10' : 'bg-muted/40'
          }`}
        >
          {left}
        </pre>
        <pre
          className={`m-0 max-h-48 overflow-auto rounded p-2 font-mono text-xs break-all whitespace-pre-wrap ${
            diff ? 'bg-success/10' : 'bg-muted/40'
          }`}
        >
          {right}
        </pre>
      </div>
    </div>
  );
};

export const RequestDiffDialog = ({
  pair,
  onClose,
}: {
  pair: [ResolvedNetworkInfo, ResolvedNetworkInfo] | null;
  onClose: () => void;
}) => {
  if (!pair) return null;
  const [a, b] = pair;
  return (
    <Dialog open onOpenChange={(open) => !open && onClose()}>
      <DialogContent className="max-w-5xl">
        <DialogHeader>
          <DialogTitle>Compare requests</DialogTitle>
          <DialogDescription>
            Side-by-side comparison of Request A and Request B.
          </DialogDescription>
        </DialogHeader>
        <div className="flex max-h-[70vh] flex-col gap-3 overflow-y-auto pr-1">
          <DiffRow
            label="Method & URL"
            left={`${methodLabel(a)} ${a.url}`}
            right={`${methodLabel(b)} ${b.url}`}
          />
          <DiffRow
            label="Status"
            left={String(a.status ?? '-')}
            right={String(b.status ?? '-')}
          />
          <DiffRow
            label="Duration"
            left={getTime(a.costTime)}
            right={getTime(b.costTime)}
          />
          <DiffRow
            label="Request headers"
            left={formatHeaders(a.requestHeader as Array<[string, string]>)}
            right={formatHeaders(b.requestHeader as Array<[string, string]>)}
          />
          <DiffRow
            label="Response headers"
            left={formatHeaders(a.responseHeader as Array<[string, string]>)}
            right={formatHeaders(b.responseHeader as Array<[string, string]>)}
          />
          <DiffRow
            label="Request body"
            left={formatBody(a.requestPayload)}
            right={formatBody(b.requestPayload)}
          />
          <DiffRow
            label="Response body"
            left={formatBody(a.response)}
            right={formatBody(b.response)}
          />
        </div>
      </DialogContent>
    </Dialog>
  );
};
