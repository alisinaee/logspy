import { useCallback, useEffect, useState } from 'react';
import { History, RotateCcw } from 'lucide-react';
import { getRemoteSettingsHistory, rollbackRemoteSettings } from '@/apis';
import { RequestFailed } from '@/apis/RequestFailed';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Skeleton } from '@/components/ui/skeleton';
import { Spinner } from '@/components/ui/spinner';
import { readHistoryResponse, readSettingsResponse } from './settings-model';

interface HistoryEntry {
  version: number;
  savedAt: string;
  note: string;
  changedKeys: string[];
  summary: string;
}

interface HistoryPanelProps {
  currentVersion: number;
  editable: boolean;
  onRolledBack: (response: I.RemoteSettingsResponse) => void;
  onConflict: () => void;
}

export const HistoryPanel = ({
  currentVersion,
  editable,
  onRolledBack,
  onConflict,
}: HistoryPanelProps) => {
  const [entries, setEntries] = useState<HistoryEntry[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [rollingVersion, setRollingVersion] = useState<number | null>(null);
  const [rollbackError, setRollbackError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setError(null);
    try {
      const res = await getRemoteSettingsHistory();
      const parsed = readHistoryResponse(res) as HistoryEntry[];
      setEntries(parsed);
    } catch (err: any) {
      setError(err?.message || 'Could not load revision history.');
    }
  }, []);

  useEffect(() => {
    load();
  }, [load, currentVersion]);

  const handleRollback = async (targetVersion: number) => {
    if (!editable || rollingVersion !== null) return;
    setRollingVersion(targetVersion);
    setRollbackError(null);
    try {
      const res = await rollbackRemoteSettings({
        version: currentVersion,
        targetVersion,
        note: `Rollback to v${targetVersion}`,
      });
      onRolledBack(readSettingsResponse(res) as I.RemoteSettingsResponse);
    } catch (err: any) {
      if (err instanceof RequestFailed && err.statusCode === 409) {
        onConflict();
      } else {
        setRollbackError(err?.message || 'Rollback failed.');
      }
    } finally {
      setRollingVersion(null);
    }
  };

  return (
    <Card className="gap-3 border border-border/40 p-4 ring-0">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center gap-2">
          <History className="size-4 text-muted-foreground" />
          <h2 className="m-0 text-sm font-semibold">Revision History</h2>
        </div>
        <Button type="button" variant="outline" size="touch" onClick={load}>
          Refresh
        </Button>
      </div>

      {rollbackError && (
        <p role="alert" className="m-0 text-xs text-destructive">
          {rollbackError}
        </p>
      )}

      {error ? (
        <p role="alert" className="m-0 text-sm text-destructive">
          {error}
        </p>
      ) : !entries ? (
        <Skeleton className="h-20 w-full" />
      ) : entries.length === 0 ? (
        <p className="m-0 text-sm text-muted-foreground">
          No saved revisions yet.
        </p>
      ) : (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {entries.map((entry) => {
            const isCurrent = entry.version === currentVersion;
            const dateText = entry.savedAt
              ? new Date(entry.savedAt).toLocaleString()
              : '';
            return (
              <li
                key={entry.version}
                className="flex flex-col gap-2 rounded-lg border border-border/70 p-3 sm:flex-row sm:items-center sm:justify-between"
              >
                <div className="flex min-w-0 flex-1 flex-col gap-1">
                  <div className="flex flex-wrap items-center gap-2">
                    <Badge variant={isCurrent ? 'default' : 'secondary'}>
                      v{entry.version}
                    </Badge>
                    {isCurrent && (
                      <Badge
                        variant="outline"
                        className="border-success/50 text-success"
                      >
                        Current
                      </Badge>
                    )}
                    {dateText && (
                      <span className="text-xs text-muted-foreground">
                        {dateText}
                      </span>
                    )}
                  </div>
                  {(entry.note || entry.summary) && (
                    <p className="m-0 break-words text-sm">
                      {entry.note || entry.summary}
                    </p>
                  )}
                  {entry.changedKeys.length > 0 && (
                    <div className="flex flex-wrap gap-1">
                      {entry.changedKeys.slice(0, 6).map((k) => (
                        <code
                          key={k}
                          className="rounded bg-muted px-1.5 py-0.5 font-mono text-[11px] text-muted-foreground"
                        >
                          {k}
                        </code>
                      ))}
                      {entry.changedKeys.length > 6 && (
                        <span className="text-[11px] text-muted-foreground">
                          +{entry.changedKeys.length - 6} more
                        </span>
                      )}
                    </div>
                  )}
                </div>
                {!isCurrent && editable && (
                  <Button
                    type="button"
                    variant="outline"
                    size="touch"
                    disabled={rollingVersion !== null}
                    onClick={() => handleRollback(entry.version)}
                  >
                    {rollingVersion === entry.version ? (
                      <Spinner className="size-4" />
                    ) : (
                      <RotateCcw />
                    )}
                    Rollback
                  </Button>
                )}
              </li>
            );
          })}
        </ul>
      )}
    </Card>
  );
};
