import { useCallback, useEffect, useState } from 'react';
import { RefreshCw, Trash2 } from 'lucide-react';
import { default as request } from '@/apis/request';
import { Button } from '@/components/ui/button';
import { message } from '@/utils/message';
import { SURFACE } from './SettingRow';

interface SystemHealth {
  uptimeSec: number;
  reportsDbBytes: number;
  recordingsBytes: number;
  recordingsCount: number;
  activeRooms: number;
  recordingsKeepDays: number;
  recordingsMaxMb: number;
}

const fmtBytes = (bytes: number) => {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
};

const fmtUptime = (sec: number) => {
  const h = Math.floor(sec / 3600);
  const m = Math.floor((sec % 3600) / 60);
  return h > 0 ? `${h}h ${m}m` : `${m}m ${sec % 60}s`;
};

export const ServerHealthCard = ({ disabled }: { disabled: boolean }) => {
  const [data, setData] = useState<SystemHealth | null>(null);
  const [pruning, setPruning] = useState(false);

  const load = useCallback(async () => {
    try {
      const res = await request.get<I.Response<SystemHealth>>('/system/health');
      setData(res.data);
    } catch {
      // Older server without /system/health: stay hidden cleanly.
    }
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  if (!data) return null;

  const prune = async () => {
    setPruning(true);
    try {
      const res = await request.post<
        I.Response<{ deleted: number; freedBytes: number }>
      >('/recordings/prune');
      message.success(
        `Pruned ${res.data.deleted} recording(s), freed ${fmtBytes(
          res.data.freedBytes,
        )}`,
      );
      await load();
    } catch (e: any) {
      message.error(e?.message || 'Could not prune recordings');
    } finally {
      setPruning(false);
    }
  };

  return (
    <section className={`${SURFACE} flex flex-col gap-3 p-4`}>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h2 className="m-0 text-sm font-semibold">Server & storage</h2>
          <p className="m-0 mt-0.5 text-xs text-muted-foreground">
            Disk usage, active connections and recording retention policy.
          </p>
        </div>
        <div className="flex items-center gap-2">
          <Button variant="outline" size="sm" onClick={() => void load()}>
            <RefreshCw />
            Refresh
          </Button>
          <Button
            variant="outline"
            size="sm"
            disabled={disabled || pruning}
            onClick={() => void prune()}
          >
            <Trash2 />
            {pruning ? 'Pruning…' : 'Prune recordings'}
          </Button>
        </div>
      </div>

      <dl className="m-0 grid grid-cols-2 gap-3 text-sm sm:grid-cols-4">
        <div className="rounded-md border border-border/50 p-2.5">
          <dt className="text-xs text-muted-foreground">Uptime</dt>
          <dd className="m-0 mt-0.5 font-mono font-medium">
            {fmtUptime(data.uptimeSec)}
          </dd>
        </div>
        <div className="rounded-md border border-border/50 p-2.5">
          <dt className="text-xs text-muted-foreground">Active rooms</dt>
          <dd className="m-0 mt-0.5 font-mono font-medium">
            {data.activeRooms}
          </dd>
        </div>
        <div className="rounded-md border border-border/50 p-2.5">
          <dt className="text-xs text-muted-foreground">reports.db</dt>
          <dd className="m-0 mt-0.5 font-mono font-medium">
            {fmtBytes(data.reportsDbBytes)}
          </dd>
        </div>
        <div className="rounded-md border border-border/50 p-2.5">
          <dt className="text-xs text-muted-foreground">
            Recordings ({data.recordingsCount})
          </dt>
          <dd className="m-0 mt-0.5 font-mono font-medium">
            {fmtBytes(data.recordingsBytes)}
          </dd>
        </div>
      </dl>
    </section>
  );
};
