import { FormEvent, useCallback, useEffect, useState } from 'react';
import { Trash2 } from 'lucide-react';
import { default as request } from '@/apis/request';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import { formatAbsolute } from '@/utils/clock';
import { message } from '@/utils/message';

interface IssueMeta {
  assignee: string;
  labels: string[];
  recordingId: string;
}

interface IssueNote {
  id: string;
  text: string;
  time: number;
}

export const IssueNotesCard = ({ issueId }: { issueId: string }) => {
  const [meta, setMeta] = useState<IssueMeta>({
    assignee: '',
    labels: [],
    recordingId: '',
  });
  const [notes, setNotes] = useState<IssueNote[]>([]);
  const [noteText, setNoteText] = useState('');
  const [labelsText, setLabelsText] = useState('');
  const [saving, setSaving] = useState(false);

  const load = useCallback(async () => {
    try {
      const res = await request.get<
        I.Response<{ meta: IssueMeta; notes: IssueNote[] }>
      >(`/reports/issues/${encodeURIComponent(issueId)}/notes`);
      setMeta(res.data.meta);
      setLabelsText((res.data.meta.labels || []).join(', '));
      setNotes(res.data.notes || []);
    } catch {
      // Ignore on older servers.
    }
  }, [issueId]);

  useEffect(() => {
    load();
  }, [load]);

  const addNote = async (e: FormEvent) => {
    e.preventDefault();
    const text = noteText.trim();
    if (!text) return;
    setSaving(true);
    try {
      await request.post(
        `/reports/issues/${encodeURIComponent(issueId)}/notes`,
        { data: { text } },
      );
      setNoteText('');
      await load();
    } catch (err: any) {
      message.error(err?.message || 'Could not add note');
    } finally {
      setSaving(false);
    }
  };

  const removeNote = async (noteId: string) => {
    try {
      await request.delete(
        `/reports/issues/${encodeURIComponent(
          issueId,
        )}/notes/${encodeURIComponent(noteId)}`,
      );
      await load();
    } catch (err: any) {
      message.error(err?.message || 'Could not delete note');
    }
  };

  const saveMeta = async () => {
    setSaving(true);
    try {
      const labels = labelsText
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean);
      const res = await request.put<I.Response<IssueMeta>>(
        `/reports/issues/${encodeURIComponent(issueId)}/meta`,
        { data: { ...meta, labels } },
      );
      setMeta(res.data);
      message.success('Updated metadata');
    } catch (err: any) {
      message.error(err?.message || 'Could not save metadata');
    } finally {
      setSaving(false);
    }
  };

  return (
    <section className="flex flex-col gap-3 rounded-lg border border-border/50 bg-card p-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="m-0 text-sm font-semibold">Notes & triage</h2>
        {meta.labels.length > 0 && (
          <div className="flex flex-wrap gap-1">
            {meta.labels.map((label) => (
              <Badge key={label} variant="outline">
                {label}
              </Badge>
            ))}
          </div>
        )}
      </div>

      <div className="grid gap-2 sm:grid-cols-3">
        <Input
          placeholder="Assignee"
          value={meta.assignee}
          onChange={(e) => setMeta({ ...meta, assignee: e.target.value })}
        />
        <Input
          placeholder="Labels (comma-separated)"
          value={labelsText}
          onChange={(e) => setLabelsText(e.target.value)}
        />
        <div className="flex gap-2">
          <Input
            placeholder="Recording fileId (optional)"
            value={meta.recordingId}
            onChange={(e) => setMeta({ ...meta, recordingId: e.target.value })}
          />
          <Button
            type="button"
            variant="outline"
            disabled={saving}
            onClick={() => void saveMeta()}
          >
            Save
          </Button>
        </div>
      </div>

      <form onSubmit={addNote} className="flex flex-col gap-2">
        <Textarea
          rows={2}
          placeholder="Add a triage note…"
          value={noteText}
          onChange={(e) => setNoteText(e.target.value)}
        />
        <div className="flex justify-end">
          <Button type="submit" size="sm" disabled={saving || !noteText.trim()}>
            Add note
          </Button>
        </div>
      </form>

      {notes.length > 0 && (
        <ul className="m-0 flex list-none flex-col gap-2 p-0">
          {notes.map((n) => (
            <li
              key={n.id}
              className="flex items-start justify-between gap-2 rounded-md border border-border/40 bg-background p-2.5 text-sm"
            >
              <div className="min-w-0 flex-1">
                <p className="m-0 break-words whitespace-pre-wrap">{n.text}</p>
                <span className="text-xs text-muted-foreground">
                  {formatAbsolute(n.time)}
                </span>
              </div>
              <Button
                type="button"
                variant="ghost"
                size="icon-sm"
                aria-label="Delete note"
                onClick={() => void removeNote(n.id)}
              >
                <Trash2 />
              </Button>
            </li>
          ))}
        </ul>
      )}
    </section>
  );
};
