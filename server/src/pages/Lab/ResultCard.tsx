import { useState } from 'react';
import copy from 'copy-to-clipboard';
import { Copy } from 'lucide-react';
import { Alert, AlertDescription } from '@/components/ui/alert';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { message } from '@/utils/message';
import { formatBytesShort } from '../Settings/settings-model';
import type { CompareItem, SimItem, ViewMode } from './types';

const SECRET_BADGE = {
  visible: 'border-destructive/50 text-destructive',
  hidden: 'border-success/50 text-success',
  'not sent': 'text-muted-foreground',
};

/** How many items of a scenario are listed before the rest is asked for. */
const FIRST_ITEMS = 4;

const ItemView = ({ item, viewMode }: { item: SimItem; viewMode: string }) => {
  const copyCurl = () => {
    copy(item.curl || '');
    message.success('cURL copied');
  };
  return (
    <div className="flex flex-col gap-2 rounded-lg border border-border/70 p-2.5">
      <div className="flex flex-wrap items-center gap-1.5 text-xs">
        <code className="min-w-0 break-all font-mono">{item.title}</code>
        {item.count > 1 && <Badge variant="outline">×{item.count}</Badge>}
        {item.state === 'dropped' ? (
          <Badge variant="destructive">Not sent</Badge>
        ) : (
          item.cut && (
            <Badge variant="outline" className="border-warning/50 text-warning">
              Cut
            </Badge>
          )
        )}
        {(item.reason || item.cut) && (
          <span className="text-muted-foreground">
            {item.reason || item.cut}
          </span>
        )}
      </div>
      <div className="grid grid-cols-1 gap-2 md:grid-cols-2">
        <div className="min-w-0 rounded-lg border border-border/70 bg-background p-2.5">
          <div className="mb-1 flex items-center justify-between text-[11px] font-medium text-muted-foreground">
            <span>Raw Input</span>
            <span>{formatBytesShort(item.bytesBefore)}</span>
          </div>
          <pre className="m-0 max-h-56 overflow-auto whitespace-pre-wrap break-words font-mono text-[11px] leading-relaxed">
            {item.raw}
          </pre>
        </div>
        <div className="min-w-0 rounded-lg border border-border/70 bg-background p-2.5">
          <div className="mb-1 flex items-center justify-between text-[11px] font-medium text-muted-foreground">
            <span>After Policy ({viewMode})</span>
            <span>{formatBytesShort(item.bytesAfter)}</span>
          </div>
          <pre className="m-0 max-h-56 overflow-auto whitespace-pre-wrap break-words font-mono text-[11px] leading-relaxed">
            {item.sent}
          </pre>
        </div>
      </div>
      {item.curl && (
        <Button
          type="button"
          variant="ghost"
          size="touch"
          className="self-end"
          onClick={copyCurl}
        >
          <Copy />
          Copy cURL
        </Button>
      )}
    </div>
  );
};

export const ResultCard = ({
  item,
  viewMode,
}: {
  item: CompareItem;
  viewMode: ViewMode;
}) => {
  const [all, setAll] = useState(false);
  const result =
    viewMode === 'draft' ? item.draft : item.published || item.draft;
  const items = all ? result.items : result.items.slice(0, FIRST_ITEMS);
  const saved = result.bytesBefore - result.bytesAfter;

  return (
    <Card className="gap-3 p-4 border border-border/40 ring-0">
      <div className="flex flex-wrap items-start justify-between gap-2">
        <div className="min-w-0">
          <div className="flex flex-wrap items-center gap-1.5">
            <h3 className="m-0 text-sm font-semibold">{result.title}</h3>
            <Badge variant="outline" className="uppercase">
              {result.category}
            </Badge>
            <Badge variant="outline" className="border-success/50 text-success">
              {result.sent} sent
            </Badge>
            {result.dropped > 0 && (
              <Badge variant="destructive">{result.dropped} not sent</Badge>
            )}
            {result.cut > 0 && (
              <Badge
                variant="outline"
                className="border-warning/50 text-warning"
              >
                {result.cut} cut
              </Badge>
            )}
            {viewMode === 'draft' && item.changed && (
              <Badge variant="secondary">Diff vs Published</Badge>
            )}
          </div>
          <p className="m-0 mt-1 text-xs text-muted-foreground">
            {result.description}
          </p>
        </div>
        <div className="flex flex-wrap items-center gap-2 text-xs text-muted-foreground">
          <span>{result.redactions} redactions</span>
          {saved > 0 && <span>· saved {formatBytesShort(saved)}</span>}
        </div>
      </div>

      {result.secrets.length > 0 && (
        <div className="flex flex-wrap gap-1.5">
          {result.secrets.map((s) => (
            <Badge
              key={s.id}
              variant="outline"
              className={SECRET_BADGE[s.status]}
            >
              {s.label}: {s.status}
            </Badge>
          ))}
        </div>
      )}

      {result.notes.map((note) => (
        <Alert key={note}>
          <AlertDescription className="text-xs">{note}</AlertDescription>
        </Alert>
      ))}

      {items.map((entry, i) => (
        <ItemView
          key={`${entry.title}-${i}`}
          item={entry}
          viewMode={viewMode}
        />
      ))}
      {result.items.length > FIRST_ITEMS && (
        <Button
          type="button"
          variant="outline"
          size="touch"
          onClick={() => setAll((v) => !v)}
        >
          {all ? 'Show less' : `Show all ${result.items.length} items`}
        </Button>
      )}
    </Card>
  );
};
