import { FormEvent, useCallback, useEffect, useState } from 'react';
import { Link } from 'react-router-dom';
import { ExternalLink, Trash2 } from 'lucide-react';
import { default as request } from '@/apis/request';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import { formatAbsolute } from '@/utils/clock';
import { message } from '@/utils/message';

export interface IssueMeta {
  assignee: string;
  labels: string[];
  recordingId: string;
}

interface IssueNote {
  id: string;
  text: string;
  time: number;
}

const useIssueMetaNotes = (issueId: string) => {
  const [meta, setMeta] = useState<IssueMeta>({
    assignee: '',
    labels: [],
    recordingId: '',
  });
  const [notes, setNotes] = useState<IssueNote[]>([]);

  const load = useCallback(async () => {
    try {
      const res = await request.get<
        I.Response<{ meta: IssueMeta; notes: IssueNote[] }>
      >(`/reports/issues/${encodeURIComponent(issueId)}/notes`);
      setMeta(res.data.meta);
      setNotes(res.data.notes || []);
    } catch {
      // Ignore on older servers.
    }
  }, [issueId]);

  useEffect(() => {
    void load();
  }, [load]);

  return { meta, setMeta, notes, load };
};

export const IssueTriageCard = ({ issueId }: { issueId: string }) => {
  const { meta, setMeta, load } = useIssueMetaNotes(issueId);
  const [labelsText, setLabelsText] = useState('');
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    setLabelsText((meta.labels || []).join(', '));
  }, [meta.labels]);

  const saveMeta = async (e: FormEvent) => {
    e.preventDefault();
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
      message.success('Updated triage');
      await load();
    } catch (err: any) {
      message.error(err?.message || 'Could not save metadata');
    } finally {
      setSaving(false);
    }
  };

  return (
    <form
      onSubmit={saveMeta}
      className="flex flex-col gap-2.5 rounded-xl border border-border/70 bg-card p-3.5"
    >
      <div className="flex items-center justify-between">
        <h2 className="m-0 text-[13px] font-semibold tracking-tight">Triage</h2>
        <Button
          type="submit"
          variant="ghost"
          size="xs"
          disabled={saving}
          className="text-primary-text hover:text-primary-text"
        >
          {saving ? 'Saving…' : 'Save'}
        </Button>
      </div>
      <label className="flex flex-col gap-1 text-[11px] text-muted-foreground">
        Assignee
        <Input
          placeholder="Unassigned"
          value={meta.assignee}
          onChange={(e) => setMeta({ ...meta, assignee: e.target.value })}
          className="h-8 bg-background/60 text-xs"
        />
      </label>
      <label className="flex flex-col gap-1 text-[11px] text-muted-foreground">
        Labels
        <Input
          placeholder="checkout, regression"
          value={labelsText}
          onChange={(e) => setLabelsText(e.target.value)}
          className="h-8 bg-background/60 text-xs"
        />
      </label>
      {meta.labels.length > 0 && (
        <div className="flex flex-wrap gap-1">
          {meta.labels.map((label) => (
            <Badge key={label} variant="secondary" className="text-[11px]">
              {label}
            </Badge>
          ))}
        </div>
      )}
      <label className="flex flex-col gap-1 text-[11px] text-muted-foreground">
        Linked recording
        <Input
          placeholder="fileId (optional)"
          value={meta.recordingId}
          onChange={(e) => setMeta({ ...meta, recordingId: e.target.value })}
          className="h-8 bg-background/60 font-mono text-xs"
        />
      </label>
      {meta.recordingId && (
        <Link
          to={`/recordings/view?url=${encodeURIComponent(
            `/api/v1/log/download?fileId=${meta.recordingId}`,
          )}`}
          className="inline-flex items-center gap-1 text-xs font-medium text-primary-text hover:underline"
        >
          Open recording
          <ExternalLink className="size-3" />
        </Link>
      )}
    </form>
  );
};

export const IssueNotesCard = ({ issueId }: { issueId: string }) => {
  const { notes, load } = useIssueMetaNotes(issueId);
  const [noteText, setNoteText] = useState('');
  const [saving, setSaving] = useState(false);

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

  return (
    <section className="flex flex-col gap-3 rounded-xl border border-border/70 bg-card p-4">
      <h2 className="m-0 text-[13px] font-semibold tracking-tight">
        Activity & notes{notes.length > 0 ? ` (${notes.length})` : ''}
      </h2>

      <form onSubmit={addNote} className="flex flex-col gap-2">
        <Textarea
          rows={2}
          placeholder="Leave a note for your team…"
          value={noteText}
          onChange={(e) => setNoteText(e.target.value)}
          className="bg-background/60 text-xs"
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
              className="flex items-start justify-between gap-2 rounded-lg border border-border/50 bg-background/50 p-3 text-xs"
            >
              <div className="min-w-0 flex-1">
                <p className="m-0 break-words whitespace-pre-wrap text-foreground">
                  {n.text}
                </p>
                <span className="mt-1 block text-[11px] text-muted-foreground">
                  {formatAbsolute(n.time)}
                </span>
              </div>
              <Button
                type="button"
                variant="ghost"
                size="icon-xs"
                aria-label="Delete note"
                className="text-muted-foreground hover:bg-destructive/10 hover:text-destructive"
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
