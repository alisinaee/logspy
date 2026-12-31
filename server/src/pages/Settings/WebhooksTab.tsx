import { FormEvent, useCallback, useEffect, useState } from 'react';
import { Pencil, Plus, Send, Trash2 } from 'lucide-react';
import {
  createWebhook,
  deleteWebhook,
  getWebhookDeliveries,
  getWebhooks,
  testWebhook,
  updateWebhook,
  WebhookConfig,
  WebhookDelivery,
  WebhookEvent,
  WebhookInput,
  WebhookProvider,
} from '@/apis/webhooks';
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
import { Input } from '@/components/ui/input';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { Switch } from '@/components/ui/switch';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { message } from '@/utils/message';
import { formatAbsolute } from '@/utils/clock';
import { SURFACE } from './SettingRow';

const EVENT_OPTIONS: Array<{ value: WebhookEvent; label: string }> = [
  { value: 'issue.new', label: 'New issue' },
  { value: 'issue.regressed', label: 'Issue came back' },
  { value: 'issue.threshold', label: 'Event spike threshold' },
  { value: 'recording.uploaded', label: 'Recording uploaded' },
];

const PROVIDER_LABELS: Record<WebhookProvider, string> = {
  generic: 'Generic JSON',
  slack: 'Slack',
  discord: 'Discord',
  telegram: 'Telegram',
};

interface FormState {
  name: string;
  enabled: boolean;
  provider: WebhookProvider;
  url: string;
  telegramChatId: string;
  secret: string;
  clearSecret: boolean;
  events: WebhookEvent[];
  projectsText: string;
  cooldownSec: string;
  thresholdCount: string;
  thresholdWindowMin: string;
}

const emptyForm = (): FormState => ({
  name: '',
  enabled: true,
  provider: 'slack',
  url: '',
  telegramChatId: '',
  secret: '',
  clearSecret: false,
  events: ['issue.new', 'issue.regressed'],
  projectsText: '',
  cooldownSec: '60',
  thresholdCount: '10',
  thresholdWindowMin: '5',
});

const fromWebhook = (hook: WebhookConfig): FormState => ({
  name: hook.name,
  enabled: hook.enabled,
  provider: hook.provider,
  url: hook.url,
  telegramChatId: hook.telegramChatId || '',
  secret: '',
  clearSecret: false,
  events: [...hook.events],
  projectsText: hook.projects.join(', '),
  cooldownSec: String(hook.cooldownSec),
  thresholdCount: String(hook.thresholdCount || 10),
  thresholdWindowMin: String(hook.thresholdWindowMin || 5),
});

export const WebhooksTab = ({ disabled }: { disabled: boolean }) => {
  const [hooks, setHooks] = useState<WebhookConfig[]>([]);
  const [deliveries, setDeliveries] = useState<WebhookDelivery[]>([]);
  const [editable, setEditable] = useState(true);
  const [loading, setLoading] = useState(true);
  const [dialogOpen, setDialogOpen] = useState(false);
  const [editing, setEditing] = useState<WebhookConfig | null>(null);
  const [form, setForm] = useState<FormState>(emptyForm);
  const [saving, setSaving] = useState(false);
  const [testingId, setTestingId] = useState<string | null>(null);
  const [formError, setFormError] = useState<string | null>(null);

  const load = useCallback(async () => {
    try {
      const [h, d] = await Promise.all([getWebhooks(), getWebhookDeliveries()]);
      setHooks(h.webhooks || []);
      setEditable(h.editable);
      setDeliveries(d.deliveries || []);
    } catch (e: any) {
      message.error(e?.message || 'Could not load webhooks');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  const locked = disabled || !editable;

  const openCreate = () => {
    setEditing(null);
    setForm(emptyForm());
    setFormError(null);
    setDialogOpen(true);
  };

  const openEdit = (hook: WebhookConfig) => {
    setEditing(hook);
    setForm(fromWebhook(hook));
    setFormError(null);
    setDialogOpen(true);
  };

  const toggleEvent = (ev: WebhookEvent) => {
    setForm((prev) => ({
      ...prev,
      events: prev.events.includes(ev)
        ? prev.events.filter((x) => x !== ev)
        : [...prev.events, ev],
    }));
  };

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    setFormError(null);
    const payload: WebhookInput = {
      name: form.name.trim(),
      enabled: form.enabled,
      provider: form.provider,
      url: form.url.trim(),
      telegramChatId: form.telegramChatId.trim() || undefined,
      secret: form.secret.trim() || undefined,
      clearSecret: form.clearSecret,
      events: form.events,
      projects: form.projectsText
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean),
      cooldownSec: Math.max(0, Number.parseInt(form.cooldownSec, 10) || 0),
      ...(form.events.includes('issue.threshold')
        ? {
            thresholdCount: Math.max(
              1,
              Number.parseInt(form.thresholdCount, 10) || 10,
            ),
            thresholdWindowMin: Math.max(
              1,
              Number.parseInt(form.thresholdWindowMin, 10) || 5,
            ),
          }
        : {}),
    };
    setSaving(true);
    try {
      if (editing) {
        await updateWebhook(editing.id, payload);
        message.success('Webhook updated');
      } else {
        await createWebhook(payload);
        message.success('Webhook created');
      }
      setDialogOpen(false);
      await load();
    } catch (e: any) {
      setFormError(e?.message || 'Could not save webhook');
    } finally {
      setSaving(false);
    }
  };

  const handleToggle = async (hook: WebhookConfig, enabled: boolean) => {
    try {
      await updateWebhook(hook.id, {
        name: hook.name,
        enabled,
        provider: hook.provider,
        url: hook.url,
        telegramChatId: hook.telegramChatId,
        events: hook.events,
        projects: hook.projects,
        cooldownSec: hook.cooldownSec,
        thresholdCount: hook.thresholdCount,
        thresholdWindowMin: hook.thresholdWindowMin,
      });
      await load();
    } catch (e: any) {
      message.error(e?.message || 'Could not update webhook');
    }
  };

  const handleDelete = async (hook: WebhookConfig) => {
    try {
      await deleteWebhook(hook.id);
      message.success('Webhook deleted');
      await load();
    } catch (e: any) {
      message.error(e?.message || 'Could not delete webhook');
    }
  };

  const handleTest = async (hook: WebhookConfig) => {
    setTestingId(hook.id);
    try {
      const res = await testWebhook(hook.id);
      if (res.ok) {
        message.success(`Test sent (HTTP ${res.status})`);
      } else {
        message.error(res.error || 'Test delivery failed');
      }
      await load();
    } catch (e: any) {
      message.error(e?.message || 'Test delivery failed');
    } finally {
      setTestingId(null);
    }
  };

  return (
    <div className="flex flex-col gap-4">
      <section className={`${SURFACE} flex flex-col gap-3 p-4`}>
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h2 className="m-0 text-sm font-semibold">Webhooks & Alerts</h2>
            <p className="m-0 mt-0.5 text-xs text-muted-foreground">
              Send notifications to Slack, Discord, Telegram, or any HTTP
              endpoint when issues appear, come back, or recordings are
              uploaded.
            </p>
          </div>
          <Button
            type="button"
            size="sm"
            disabled={locked}
            onClick={openCreate}
          >
            <Plus />
            Add webhook
          </Button>
        </div>

        {loading ? (
          <p className="m-0 text-xs text-muted-foreground">Loading…</p>
        ) : hooks.length === 0 ? (
          <p className="m-0 text-xs text-muted-foreground">
            No webhooks configured yet.
          </p>
        ) : (
          <div className="overflow-x-auto">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>Provider</TableHead>
                  <TableHead>Events</TableHead>
                  <TableHead>Projects</TableHead>
                  <TableHead>On</TableHead>
                  <TableHead className="text-right">Actions</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {hooks.map((hook) => (
                  <TableRow key={hook.id}>
                    <TableCell className="font-medium">{hook.name}</TableCell>
                    <TableCell>
                      <Badge variant="outline">
                        {PROVIDER_LABELS[hook.provider]}
                      </Badge>
                    </TableCell>
                    <TableCell className="text-xs text-muted-foreground">
                      <div className="flex flex-wrap items-center gap-1">
                        <span>{hook.events.join(', ')}</span>
                        {hook.events.includes('issue.threshold') && (
                          <Badge variant="secondary" className="text-[10px] tabular-nums">
                            ≥{hook.thresholdCount || 10} / {hook.thresholdWindowMin || 5}m
                          </Badge>
                        )}
                      </div>
                    </TableCell>
                    <TableCell className="text-xs text-muted-foreground">
                      {hook.projects.length ? hook.projects.join(', ') : 'All'}
                    </TableCell>
                    <TableCell>
                      <Switch
                        checked={hook.enabled}
                        disabled={locked}
                        onCheckedChange={(v) => handleToggle(hook, v)}
                      />
                    </TableCell>
                    <TableCell className="text-right">
                      <div className="inline-flex items-center gap-1">
                        <Button
                          type="button"
                          variant="outline"
                          size="icon-sm"
                          disabled={locked || testingId === hook.id}
                          aria-label={`Test ${hook.name}`}
                          onClick={() => handleTest(hook)}
                        >
                          <Send />
                        </Button>
                        <Button
                          type="button"
                          variant="outline"
                          size="icon-sm"
                          disabled={locked}
                          aria-label={`Edit ${hook.name}`}
                          onClick={() => openEdit(hook)}
                        >
                          <Pencil />
                        </Button>
                        <Button
                          type="button"
                          variant="destructive"
                          size="icon-sm"
                          disabled={locked}
                          aria-label={`Delete ${hook.name}`}
                          onClick={() => handleDelete(hook)}
                        >
                          <Trash2 />
                        </Button>
                      </div>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        )}
      </section>

      <section className={`${SURFACE} flex flex-col gap-3 p-4`}>
        <h3 className="m-0 text-sm font-semibold">Recent deliveries</h3>
        {deliveries.length === 0 ? (
          <p className="m-0 text-xs text-muted-foreground">
            No deliveries recorded since the server started.
          </p>
        ) : (
          <div className="overflow-x-auto">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Time</TableHead>
                  <TableHead>Webhook</TableHead>
                  <TableHead>Event</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Duration</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {deliveries.slice(0, 15).map((d) => (
                  <TableRow key={d.id}>
                    <TableCell className="text-xs whitespace-nowrap">
                      {formatAbsolute(d.time)}
                    </TableCell>
                    <TableCell className="text-xs">{d.webhookName}</TableCell>
                    <TableCell className="font-mono text-xs">
                      {d.event}
                    </TableCell>
                    <TableCell>
                      <Badge variant={d.ok ? 'outline' : 'destructive'}>
                        {d.ok ? `HTTP ${d.status}` : d.error || 'Failed'}
                      </Badge>
                    </TableCell>
                    <TableCell className="text-xs tabular-nums">
                      {d.durationMs} ms
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        )}
      </section>

      <Dialog open={dialogOpen} onOpenChange={(next) => !next && setDialogOpen(false)}>
        <DialogContent>
          <form onSubmit={submit} className="flex flex-col gap-3">
            <DialogHeader>
              <DialogTitle>
                {editing ? 'Edit webhook' : 'Add webhook'}
              </DialogTitle>
              <DialogDescription>
                Notifications are sent asynchronously without blocking apps.
              </DialogDescription>
            </DialogHeader>

            <Input
              required
              placeholder="Name (e.g. #mobile-alerts)"
              value={form.name}
              onChange={(e) => setForm({ ...form, name: e.target.value })}
            />

            <Select
              value={form.provider}
              onValueChange={(value) =>
                setForm({ ...form, provider: value as WebhookProvider })
              }
            >
              <SelectTrigger>
                <SelectValue placeholder="Provider" />
              </SelectTrigger>
              <SelectContent>
                {Object.entries(PROVIDER_LABELS).map(([k, label]) => (
                  <SelectItem key={k} value={k}>
                    {label}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>

            <Input
              required
              type="url"
              placeholder={
                form.provider === 'telegram'
                  ? 'https://api.telegram.org/bot<token>/sendMessage'
                  : 'https://...'
              }
              value={form.url}
              onChange={(e) => setForm({ ...form, url: e.target.value })}
            />

            {form.provider === 'telegram' && (
              <Input
                required
                placeholder="Telegram chat ID"
                value={form.telegramChatId}
                onChange={(e) =>
                  setForm({ ...form, telegramChatId: e.target.value })
                }
              />
            )}

            {form.provider === 'generic' && (
              <Input
                type="password"
                placeholder={
                  editing?.hasSecret
                    ? 'Leave blank to keep existing HMAC secret'
                    : 'Optional HMAC-SHA256 signing secret'
                }
                value={form.secret}
                onChange={(e) =>
                  setForm({
                    ...form,
                    secret: e.target.value,
                    clearSecret: false,
                  })
                }
              />
            )}

            <div className="flex flex-col gap-1.5">
              <span className="text-xs font-medium">Events</span>
              <div className="flex flex-wrap gap-2">
                {EVENT_OPTIONS.map((opt) => {
                  const checked = form.events.includes(opt.value);
                  return (
                    <Button
                      key={opt.value}
                      type="button"
                      size="sm"
                      variant={checked ? 'secondary' : 'outline'}
                      onClick={() => toggleEvent(opt.value)}
                    >
                      {opt.label}
                    </Button>
                  );
                })}
              </div>
            </div>

            {form.events.includes('issue.threshold') && (
              <div className="grid grid-cols-2 gap-2">
                <label className="flex flex-col gap-1 text-xs text-muted-foreground">
                  Threshold events
                  <Input
                    type="number"
                    min={1}
                    max={100000}
                    value={form.thresholdCount}
                    onChange={(e) =>
                      setForm({ ...form, thresholdCount: e.target.value })
                    }
                  />
                </label>
                <label className="flex flex-col gap-1 text-xs text-muted-foreground">
                  Window (minutes)
                  <Input
                    type="number"
                    min={1}
                    max={1440}
                    value={form.thresholdWindowMin}
                    onChange={(e) =>
                      setForm({ ...form, thresholdWindowMin: e.target.value })
                    }
                  />
                </label>
              </div>
            )}

            <Input
              placeholder="Projects (comma-separated, blank = all)"
              value={form.projectsText}
              onChange={(e) =>
                setForm({ ...form, projectsText: e.target.value })
              }
            />

            <Input
              type="number"
              min={0}
              max={86400}
              placeholder="Cooldown seconds (default 60)"
              value={form.cooldownSec}
              onChange={(e) =>
                setForm({ ...form, cooldownSec: e.target.value })
              }
            />

            {formError && (
              <p role="alert" className="m-0 text-xs text-destructive">
                {formError}
              </p>
            )}

            <DialogFooter>
              <Button
                type="button"
                variant="outline"
                onClick={() => setDialogOpen(false)}
              >
                Cancel
              </Button>
              <Button type="submit" disabled={saving}>
                {saving ? 'Saving…' : 'Save'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>
    </div>
  );
};
