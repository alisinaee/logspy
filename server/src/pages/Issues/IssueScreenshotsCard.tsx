import { ChangeEvent, useCallback, useEffect, useRef, useState } from 'react';
import { Camera, Download, Trash2, Upload } from 'lucide-react';
import {
  deleteIssueScreenshot,
  getIssueScreenshots,
  IssueScreenshot,
  uploadIssueScreenshot,
} from '@/apis/reports';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { formatAbsolute } from '@/utils/clock';
import { sendDeviceCommand } from '@/utils/device-command';
import { message } from '@/utils/message';

const formatBytes = (bytes: number) => {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
};

const sourceLabel = (source: string) => {
  switch (source) {
    case 'auto':
      return 'Auto';
    case 'manual':
      return 'Mobile';
    case 'panel':
      return 'Panel';
    default:
      return source;
  }
};

export const IssueScreenshotsCard = ({
  issueId,
  room,
  onChanged,
}: {
  issueId: string;
  room?: I.SpyRoom;
  onChanged?: () => void;
}) => {
  const [items, setItems] = useState<IssueScreenshot[]>([]);
  const [busy, setBusy] = useState(false);
  const [selected, setSelected] = useState<IssueScreenshot | null>(null);
  const fileRef = useRef<HTMLInputElement>(null);

  const load = useCallback(async () => {
    try {
      const list = await getIssueScreenshots(issueId);
      setItems(Array.isArray(list) ? list : []);
    } catch {
      // Ignore on older servers.
    }
  }, [issueId]);

  useEffect(() => {
    void load();
  }, [load]);

  const handleFile = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    if (file.size > 1024 * 1024) {
      message.error('Screenshot must be 1 MB or smaller.');
      return;
    }
    setBusy(true);
    try {
      const dataUrl = await new Promise<string>((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result || ''));
        reader.onerror = () => reject(new Error('Could not read file'));
        reader.readAsDataURL(file);
      });
      await uploadIssueScreenshot(issueId, {
        dataUrl,
        source: 'panel',
        caption: file.name,
      });
      message.success('Screenshot uploaded');
      await load();
      onChanged?.();
    } catch (err: any) {
      message.error(err?.message || 'Could not upload screenshot');
    } finally {
      setBusy(false);
    }
  };

  const captureFromDevice = async () => {
    if (!room) return;
    setBusy(true);
    try {
      const reply = await sendDeviceCommand(room.address, '/screenshot');
      if (!reply.text.startsWith('data:image/')) {
        message.error(reply.text || 'Device did not return a screenshot');
        return;
      }
      await uploadIssueScreenshot(issueId, {
        dataUrl: reply.text,
        source: 'panel',
        caption: 'Captured live from device',
      });
      message.success('Screenshot captured and attached');
      await load();
      onChanged?.();
    } catch (err: any) {
      message.error(err?.message || 'Could not capture screenshot from device');
    } finally {
      setBusy(false);
    }
  };

  const remove = async (shot: IssueScreenshot) => {
    setBusy(true);
    try {
      await deleteIssueScreenshot(issueId, shot.id);
      if (selected?.id === shot.id) setSelected(null);
      message.success('Screenshot deleted');
      await load();
      onChanged?.();
    } catch (err: any) {
      message.error(err?.message || 'Could not delete screenshot');
    } finally {
      setBusy(false);
    }
  };

  const download = (shot: IssueScreenshot) => {
    if (!shot.dataUrl) return;
    const ext = shot.mimeType === 'image/jpeg' ? 'jpg' : shot.mimeType === 'image/webp' ? 'webp' : 'png';
    const a = document.createElement('a');
    a.href = shot.dataUrl;
    a.download = `issue-${issueId.slice(0, 8)}-${shot.id.slice(0, 6)}.${ext}`;
    a.click();
  };

  return (
    <section className="flex flex-col gap-3 rounded-lg border border-border/50 bg-card p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div className="flex items-center gap-2">
          <Camera className="size-4 text-muted-foreground" />
          <h2 className="m-0 text-sm font-semibold">
            Screenshots{items.length > 0 ? ` (${items.length})` : ''}
          </h2>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <input
            ref={fileRef}
            type="file"
            accept="image/png,image/jpeg,image/webp"
            className="hidden"
            onChange={(e) => void handleFile(e)}
          />
          {room && (
            <Button
              type="button"
              variant="outline"
              size="sm"
              disabled={busy}
              onClick={() => void captureFromDevice()}
            >
              <Camera />
              Capture from device
            </Button>
          )}
          <Button
            type="button"
            variant="outline"
            size="sm"
            disabled={busy}
            onClick={() => fileRef.current?.click()}
          >
            <Upload />
            Upload screenshot
          </Button>
        </div>
      </div>

      {items.length === 0 ? (
        <p className="m-0 text-xs text-muted-foreground">
          No screenshots yet. Enable Auto-screenshot on issue in Settings → Reports, upload from the mobile app, or attach one here.
        </p>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
          {items.map((shot) => (
            <button
              key={shot.id}
              type="button"
              onClick={() => setSelected(shot)}
              className="group flex flex-col overflow-hidden rounded-md border border-border/60 bg-background text-left transition-colors hover:border-primary/60"
            >
              <div className="relative flex h-44 items-center justify-center overflow-hidden bg-muted/40">
                {shot.dataUrl ? (
                  <img
                    src={shot.dataUrl}
                    alt={shot.caption || `Issue screenshot (${sourceLabel(shot.source)})`}
                    className="h-full w-full object-contain transition-transform group-hover:scale-[1.02]"
                  />
                ) : (
                  <Camera className="size-6 text-muted-foreground" />
                )}
                <Badge
                  variant="secondary"
                  className="absolute top-2 left-2 text-[11px]"
                >
                  {sourceLabel(shot.source)}
                </Badge>
              </div>
              <div className="flex flex-col gap-0.5 p-2 text-xs">
                <span className="truncate font-medium text-foreground">
                  {shot.caption || `${sourceLabel(shot.source)} capture`}
                </span>
                <span className="text-muted-foreground tabular-nums">
                  {formatAbsolute(shot.time)} · {formatBytes(shot.bytes)}
                </span>
              </div>
            </button>
          ))}
        </div>
      )}

      <Dialog open={!!selected} onOpenChange={(open) => !open && setSelected(null)}>
        <DialogContent className="max-w-3xl">
          <DialogHeader>
            <DialogTitle>
              {selected?.caption || `Issue screenshot (${selected ? sourceLabel(selected.source) : ''})`}
            </DialogTitle>
            <DialogDescription>
              {selected
                ? `${sourceLabel(selected.source)} · ${formatAbsolute(selected.time)} · ${formatBytes(selected.bytes)}`
                : ''}
            </DialogDescription>
          </DialogHeader>
          {selected?.dataUrl && (
            <div className="flex max-h-[65vh] items-center justify-center overflow-auto rounded-md bg-muted/30 p-2">
              <img
                src={selected.dataUrl}
                alt={selected.caption || 'Issue screenshot'}
                className="max-h-[62vh] w-auto rounded object-contain"
              />
            </div>
          )}
          <DialogFooter>
            {selected && (
              <Button
                type="button"
                variant="destructive"
                size="sm"
                disabled={busy}
                onClick={() => void remove(selected)}
              >
                <Trash2 />
                Delete
              </Button>
            )}
            {selected?.dataUrl && (
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => download(selected)}
              >
                <Download />
                Download
              </Button>
            )}
            <Button
              type="button"
              variant="default"
              size="sm"
              onClick={() => setSelected(null)}
            >
              Close
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </section>
  );
};
