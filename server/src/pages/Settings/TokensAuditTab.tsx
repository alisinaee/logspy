import { FormEvent, useCallback, useEffect, useState } from 'react';
import { Copy, Plus, Trash2 } from 'lucide-react';
import copy from 'copy-to-clipboard';
import {
  ApiRole,
  ApiScope,
  ApiTokenMeta,
  AuditEntry,
  createToken,
  getAuditEntries,
  getTokens,
  revokeToken,
} from '@/apis/tokens';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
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
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { formatAbsolute } from '@/utils/clock';
import { message } from '@/utils/message';
import { SURFACE } from './SettingRow';

const ALL_SCOPES: ApiScope[] = ['read', 'control', 'symbols', 'admin'];

export const TokensAuditTab = ({ disabled }: { disabled: boolean }) => {
  const [tokens, setTokens] = useState<ApiTokenMeta[]>([]);
  const [audit, setAudit] = useState<AuditEntry[]>([]);
  const [editable, setEditable] = useState(true);
  const [dialogOpen, setDialogOpen] = useState(false);
  const [name, setName] = useState('');
  const [role, setRole] = useState<ApiRole>('developer');
  const [scopes, setScopes] = useState<ApiScope[]>(['read']);
  const [createdToken, setCreatedToken] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  const load = useCallback(async () => {
    try {
      const [t, a] = await Promise.all([getTokens(), getAuditEntries()]);
      setTokens(t.tokens || []);
      setEditable(t.editable);
      setAudit(a.entries || []);
    } catch {
      // Ignore on older servers.
    }
  }, []);

  useEffect(() => {
    load();
  }, [load]);

  const locked = disabled || !editable;

  const toggleScope = (scope: ApiScope) => {
    setScopes((prev) =>
      prev.includes(scope) ? prev.filter((s) => s !== scope) : [...prev, scope],
    );
  };

  const handleCreate = async (e: FormEvent) => {
    e.preventDefault();
    setSaving(true);
    try {
      const res = await createToken({ name: name.trim(), role, scopes });
      setCreatedToken(res.token);
      setName('');
      setDialogOpen(false);
      await load();
    } catch (err: any) {
      message.error(err?.message || 'Could not create token');
    } finally {
      setSaving(false);
    }
  };

  const handleRevoke = async (id: string) => {
    try {
      await revokeToken(id);
      message.success('Token revoked');
      await load();
    } catch (err: any) {
      message.error(err?.message || 'Could not revoke token');
    }
  };

  return (
    <div className="flex flex-col gap-4">
      {createdToken && (
        <Alert>
          <AlertTitle>Copy your new API token</AlertTitle>
          <AlertDescription className="flex flex-wrap items-center gap-2">
            <code className="break-all rounded bg-muted px-2 py-1 text-xs">
              {createdToken}
            </code>
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() => {
                if (copy(createdToken)) message.success('Token copied');
              }}
            >
              <Copy />
              Copy
            </Button>
          </AlertDescription>
        </Alert>
      )}

      <section className={`${SURFACE} flex flex-col gap-3 p-4`}>
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div>
            <h2 className="m-0 text-sm font-semibold">Scoped API tokens</h2>
            <p className="m-0 mt-0.5 text-xs text-muted-foreground">
              Create least-privilege tokens for scripts and CI, such as symbol
              uploads, instead of sharing AUTH_PASSWORD. The CLI and the MCP
              server still use the password.
            </p>
          </div>
          <Button
            type="button"
            size="sm"
            disabled={locked}
            onClick={() => setDialogOpen(true)}
          >
            <Plus />
            New token
          </Button>
        </div>

        {tokens.length === 0 ? (
          <p className="m-0 text-xs text-muted-foreground">No tokens yet.</p>
        ) : (
          <div className="overflow-x-auto">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>Prefix</TableHead>
                  <TableHead>Role</TableHead>
                  <TableHead>Scopes</TableHead>
                  <TableHead className="text-right">Action</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {tokens.map((tok) => (
                  <TableRow key={tok.id}>
                    <TableCell className="font-medium">{tok.name}</TableCell>
                    <TableCell className="font-mono text-xs">
                      {tok.prefix}…
                    </TableCell>
                    <TableCell>
                      <Badge variant="outline">{tok.role}</Badge>
                    </TableCell>
                    <TableCell className="text-xs text-muted-foreground">
                      {tok.scopes.join(', ')}
                    </TableCell>
                    <TableCell className="text-right">
                      <Button
                        type="button"
                        size="icon-sm"
                        variant="destructive"
                        disabled={locked}
                        aria-label={`Revoke ${tok.name}`}
                        onClick={() => void handleRevoke(tok.id)}
                      >
                        <Trash2 />
                      </Button>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        )}
      </section>

      <section className={`${SURFACE} flex flex-col gap-3 p-4`}>
        <h3 className="m-0 text-sm font-semibold">Audit log</h3>
        {audit.length === 0 ? (
          <p className="m-0 text-xs text-muted-foreground">
            No audit events recorded yet.
          </p>
        ) : (
          <div className="overflow-x-auto">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Time</TableHead>
                  <TableHead>Actor</TableHead>
                  <TableHead>Action</TableHead>
                  <TableHead>Detail</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {audit.slice(0, 25).map((entry) => (
                  <TableRow key={entry.id}>
                    <TableCell className="text-xs whitespace-nowrap">
                      {formatAbsolute(entry.time)}
                    </TableCell>
                    <TableCell className="text-xs">
                      {entry.actor} ({entry.role})
                    </TableCell>
                    <TableCell className="font-mono text-xs">
                      {entry.action}
                    </TableCell>
                    <TableCell className="text-xs text-muted-foreground">
                      {entry.detail || entry.target || '–'}
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          </div>
        )}
      </section>

      <Dialog open={dialogOpen} onOpenChange={(o) => !o && setDialogOpen(false)}>
        <DialogContent>
          <form onSubmit={handleCreate} className="flex flex-col gap-3">
            <DialogHeader>
              <DialogTitle>Create API token</DialogTitle>
              <DialogDescription>
                The raw token is shown once after creation.
              </DialogDescription>
            </DialogHeader>
            <Input
              required
              placeholder="Token name (e.g. CI symbols)"
              value={name}
              onChange={(e) => setName(e.target.value)}
            />
            <Select value={role} onValueChange={(v) => setRole(v as ApiRole)}>
              <SelectTrigger>
                <SelectValue placeholder="Role" />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="admin">admin</SelectItem>
                <SelectItem value="developer">developer</SelectItem>
                <SelectItem value="viewer">viewer</SelectItem>
              </SelectContent>
            </Select>
            <div className="flex flex-wrap gap-2">
              {ALL_SCOPES.map((sc) => (
                <Button
                  key={sc}
                  type="button"
                  size="sm"
                  variant={scopes.includes(sc) ? 'secondary' : 'outline'}
                  onClick={() => toggleScope(sc)}
                >
                  {sc}
                </Button>
              ))}
            </div>
            <DialogFooter>
              <Button
                type="button"
                variant="outline"
                onClick={() => setDialogOpen(false)}
              >
                Cancel
              </Button>
              <Button type="submit" disabled={saving || scopes.length === 0}>
                {saving ? 'Creating…' : 'Create'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>
    </div>
  );
};
