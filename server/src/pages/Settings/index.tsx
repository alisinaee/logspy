import {
  FormEvent,
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import { useNavigate, useSearchParams } from 'react-router-dom';
import copy from 'copy-to-clipboard';
import {
  ChevronDown,
  ChevronUp,
  CircleAlert,
  Copy,
  Download,
  ExternalLink,
  FlaskConical,
  Plus,
  Trash2,
  Upload,
} from 'lucide-react';
import { getRemoteSettings, saveRemoteSettings } from '@/apis';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import {
  Empty,
  EmptyContent,
  EmptyDescription,
  EmptyHeader,
  EmptyMedia,
  EmptyTitle,
} from '@/components/ui/empty';
import { Input } from '@/components/ui/input';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { Skeleton } from '@/components/ui/skeleton';
import { Spinner } from '@/components/ui/spinner';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { Textarea } from '@/components/ui/textarea';
import { isDemo } from '@/utils/constants';
import { message } from '@/utils/message';
import { DeviceAdoption } from './DeviceAdoption';
import { DraftNotice, DraftNoticeData } from './DraftNotice';
import { carryDraft } from './draft-rebase';
import { DiffList } from './DiffList';
import { ScrollRow } from './ScrollRow';
import { downloadText } from './download';
import { getSettingsReferenceUrl, RULE } from './FieldDocLink';
import { HistoryPanel } from './HistoryPanel';
import { CaptureTab, PrivacyTab } from './PrivacyCaptureTabs';
import { ThemeTab, TrackingTab, UiTab } from './TrackingUiThemeTabs';
import { clearLabDraft, loadLabDraft, saveLabDraft } from './draft-bridge';
import { describeSaveError, ServerFieldError } from './save-errors';
import {
  cloneSettings,
  createEmptySettings,
  diffAllSettings,
  normalizeProjectsMap,
  normalizeSettings,
  projectNameProblem,
  readSettingsResponse,
  settingsToCliCommand,
  validateSettings,
} from './settings-model';

const TAB_IDS = [
  'privacy',
  'capture',
  'tracking',
  'ui',
  'theme',
  'devices',
] as const;
type TabId = (typeof TAB_IDS)[number];

const TAB_LABELS: Record<TabId, string> = {
  privacy: 'Privacy',
  capture: 'Capture',
  tracking: 'Tracking',
  ui: 'UI',
  theme: 'Theme',
  devices: 'Devices',
};

interface AddProjectDialogProps {
  open: boolean;
  existing: string[];
  onClose: () => void;
  onAdd: (name: string) => void;
}

const AddProjectDialog = ({
  open,
  existing,
  onClose,
  onAdd,
}: AddProjectDialogProps) => {
  const [name, setName] = useState('');
  const [err, setErr] = useState<string | null>(null);

  const submit = (event: FormEvent) => {
    event.preventDefault();
    const trimmed = name.trim();
    const problem = projectNameProblem(trimmed, existing);
    if (problem === 'empty') {
      setErr('Enter a project name.');
      return;
    }
    if (problem === 'chars') {
      setErr('Use 1 to 64 letters, digits, _ . or - characters.');
      return;
    }
    if (problem === 'duplicate') {
      setErr('This project already has an override.');
      return;
    }
    setName('');
    setErr(null);
    onAdd(trimmed);
  };

  return (
    <Dialog open={open} onOpenChange={(next) => !next && onClose()}>
      <DialogContent>
        <form onSubmit={submit} className="flex flex-col gap-4">
          <DialogHeader>
            <DialogTitle>Add project override</DialogTitle>
            <DialogDescription>
              Create a per-project settings overlay merged with Global defaults.
            </DialogDescription>
          </DialogHeader>
          <div className="flex flex-col gap-1.5">
            <Input
              autoFocus
              placeholder="e.g. checkout-app"
              value={name}
              onChange={(e) => {
                setName(e.target.value);
                if (err) setErr(null);
              }}
              className="h-11 font-mono"
            />
            {err && (
              <p role="alert" className="m-0 text-xs text-destructive">
                {err}
              </p>
            )}
          </div>
          <DialogFooter>
            <Button
              type="button"
              variant="outline"
              size="touch"
              onClick={onClose}
            >
              Cancel
            </Button>
            <Button type="submit" size="touch">
              Add override
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  );
};

interface ImportJsonDialogProps {
  open: boolean;
  onClose: () => void;
  onImport: (
    settings: I.RemoteSettingsData,
    projects?: Record<string, I.RemoteSettingsData>,
  ) => void;
}

const ImportJsonDialog = ({
  open,
  onClose,
  onImport,
}: ImportJsonDialogProps) => {
  const [text, setText] = useState('');
  const [err, setErr] = useState<string | null>(null);
  const fileRef = useRef<HTMLInputElement | null>(null);

  const handleFile = (file?: File) => {
    if (!file) return;
    file
      .text()
      .then((content) => {
        setText(content);
        setErr(null);
      })
      .catch(() => setErr('Could not read the selected file.'));
  };

  const handleApply = () => {
    let parsed: any;
    try {
      parsed = JSON.parse(text);
    } catch {
      setErr('Invalid JSON syntax.');
      return;
    }
    const rawSettings = parsed?.settings ?? parsed;
    const rawProjects =
      parsed?.projects && typeof parsed.projects === 'object'
        ? normalizeProjectsMap(parsed.projects)
        : undefined;
    const nextSettings = normalizeSettings(rawSettings) as I.RemoteSettingsData;
    const check = validateSettings(nextSettings, rawProjects || {});
    if (!check.valid) {
      const first = Object.entries(check.errors)[0];
      setErr(`Validation failed at ${first[0]}: ${first[1]}`);
      return;
    }
    setErr(null);
    setText('');
    onImport(
      nextSettings,
      rawProjects as Record<string, I.RemoteSettingsData> | undefined,
    );
    onClose();
  };

  return (
    <Dialog open={open} onOpenChange={(next) => !next && onClose()}>
      <DialogContent className="sm:max-w-lg">
        <DialogHeader>
          <DialogTitle>Import Settings JSON</DialogTitle>
          <DialogDescription>
            Paste exported settings JSON or pick a file. Changes stay in your
            draft until you Save & Publish.
          </DialogDescription>
        </DialogHeader>
        <div className="flex flex-col gap-3">
          <div className="flex items-center gap-2">
            <input
              ref={fileRef}
              type="file"
              accept="application/json,.json"
              className="hidden"
              onChange={(e) => handleFile(e.target.files?.[0])}
            />
            <Button
              type="button"
              variant="outline"
              size="touch"
              onClick={() => fileRef.current?.click()}
            >
              <Upload />
              Choose JSON file
            </Button>
          </div>
          <Textarea
            rows={8}
            placeholder='{"privacy": {"headers": ["x-token"]}}'
            value={text}
            onChange={(e) => {
              setText(e.target.value);
              if (err) setErr(null);
            }}
            className="font-mono text-xs"
          />
          {err && (
            <p role="alert" className="m-0 text-xs text-destructive">
              {err}
            </p>
          )}
        </div>
        <DialogFooter>
          <Button
            type="button"
            variant="outline"
            size="touch"
            onClick={onClose}
          >
            Cancel
          </Button>
          <Button type="button" size="touch" onClick={handleApply}>
            Apply to draft
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
};

interface SaveBarProps {
  changes: Array<{ key: string; before: unknown; after: unknown }>;
  note: string;
  saving: boolean;
  savedVersion: number | null;
  saveError: string | null;
  invalidCount: number;
  onNoteChange: (note: string) => void;
  onTestLab: () => void;
  onDiscard: () => void;
  onSave: () => void;
}

const SaveBar = ({
  changes,
  note,
  saving,
  savedVersion,
  saveError,
  invalidCount,
  onNoteChange,
  onTestLab,
  onDiscard,
  onSave,
}: SaveBarProps) => {
  const [expanded, setExpanded] = useState(false);
  const dirty = changes.length > 0;

  return (
    <div className="shrink-0 border-t border-border bg-card pb-[env(safe-area-inset-bottom)]">
      <div className="mx-auto flex w-full max-w-4xl flex-col gap-2 p-3">
        {saveError && (
            <p role="alert" className="m-0 text-xs text-destructive">
              {saveError}
            </p>
          )}
          {invalidCount > 0 && dirty && (
            <p role="alert" className="m-0 text-xs text-destructive">
              Fix {invalidCount} validation error
              {invalidCount === 1 ? '' : 's'} before publishing.
            </p>
          )}
          {expanded && dirty && <DiffList changes={changes} />}
          <div className="flex flex-col gap-2 md:flex-row md:items-center">
            <div className="flex min-w-0 flex-1 flex-wrap items-center gap-2">
              <span role="status" className="text-sm font-medium">
                {dirty
                  ? `${changes.length} field${
                      changes.length === 1 ? '' : 's'
                    } changed`
                  : savedVersion !== null
                  ? `Published v${savedVersion}. Connected devices get it now; others when they next connect or start.`
                  : ''}
              </span>
              {dirty && (
                <Button
                  type="button"
                  variant="ghost"
                  size="touch"
                  onClick={() => setExpanded((v) => !v)}
                >
                  {expanded ? <ChevronDown /> : <ChevronUp />}
                  {expanded ? 'Hide diff' : 'Show diff'}
                </Button>
              )}
              {dirty && (
                <Input
                  placeholder="Optional change note"
                  value={note}
                  onChange={(e) => onNoteChange(e.target.value)}
                  className="h-11 min-w-44 flex-1 text-xs md:max-w-xs"
                />
              )}
            </div>
            {dirty && (
              <div className="flex flex-wrap items-center gap-2">
                <Button
                  type="button"
                  variant="outline"
                  size="touch"
                  onClick={onTestLab}
                >
                  <FlaskConical />
                  Test draft in Lab
                </Button>
                <Button
                  type="button"
                  variant="outline"
                  size="touch"
                  disabled={saving}
                  onClick={onDiscard}
                >
                  Discard
                </Button>
                <Button
                  type="button"
                  size="touch"
                  disabled={saving || invalidCount > 0}
                  onClick={onSave}
                >
                  {saving && <Spinner className="size-4" />}
                  Save & Publish
                </Button>
              </div>
            )}
          </div>
      </div>
    </div>
  );
};

const LoadState = ({
  error,
  onRetry,
}: {
  error: string | null;
  onRetry: () => void;
}) => (
  <div className="min-h-0 flex-1 overflow-y-auto">
    <div className="mx-auto flex w-full max-w-4xl flex-col gap-3 p-3 sm:p-4">
      {error === null ? (
        <div aria-busy="true" className="flex flex-col gap-3">
          <Skeleton className="h-12 w-full" />
          <Skeleton className="h-10 w-full" />
          <Skeleton className="h-44 w-full" />
          <Skeleton className="h-44 w-full" />
        </div>
      ) : (
        <Empty role="alert">
          <EmptyHeader>
            <EmptyMedia variant="icon">
              <CircleAlert className="text-destructive" />
            </EmptyMedia>
            <EmptyTitle>Could not load settings</EmptyTitle>
            <EmptyDescription>{error}</EmptyDescription>
          </EmptyHeader>
          <EmptyContent>
            <Button variant="outline" size="touch" onClick={onRetry}>
              Retry
            </Button>
          </EmptyContent>
        </Empty>
      )}
    </div>
  </div>
);

const Settings = () => {
  const navigate = useNavigate();
  const [searchParams, setSearchParams] = useSearchParams();
  const rawTab = searchParams.get('tab') || 'privacy';
  const activeTab: TabId = TAB_IDS.includes(rawTab as TabId)
    ? (rawTab as TabId)
    : 'privacy';

  const [serverState, setServerState] =
    useState<I.RemoteSettingsResponse | null>(null);
  const [draftGlobal, setDraftGlobal] = useState<I.RemoteSettingsData | null>(
    null,
  );
  const [draftProjects, setDraftProjects] = useState<
    Record<string, I.RemoteSettingsData>
  >({});
  const [activeScope, setActiveScope] = useState<string>('');
  const [loadError, setLoadError] = useState<string | null>(null);
  const [note, setNote] = useState('');
  const [saving, setSaving] = useState(false);
  const [savedVersion, setSavedVersion] = useState<number | null>(null);
  const [notice, setNotice] = useState<DraftNoticeData | null>(null);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [serverField, setServerField] = useState<ServerFieldError | null>(null);
  const [addProjectOpen, setAddProjectOpen] = useState(false);
  const [importOpen, setImportOpen] = useState(false);

  const applyServerResponse = useCallback((res: I.RemoteSettingsResponse) => {
    setServerState(res);
    setDraftGlobal(cloneSettings(res.settings) as I.RemoteSettingsData);
    setDraftProjects(
      normalizeProjectsMap(res.projects) as Record<
        string,
        I.RemoteSettingsData
      >,
    );
    setNotice(null);
    setSaveError(null);
    setServerField(null);
  }, []);

  /** Shows a draft on top of what is published now. */
  const restoreDraft = useCallback(
    (
      pending: Parameters<typeof carryDraft>[0],
      res: I.RemoteSettingsResponse,
    ) => {
      const carried = carryDraft(pending, res);
      setDraftGlobal(carried.settings as unknown as I.RemoteSettingsData);
      setDraftProjects(
        carried.projects as unknown as Record<string, I.RemoteSettingsData>,
      );
      setNotice(carried.notice);
    },
    [],
  );

  const load = useCallback(async () => {
    setLoadError(null);
    setSavedVersion(null);
    try {
      const res = readSettingsResponse(
        await getRemoteSettings(),
      ) as I.RemoteSettingsResponse;
      applyServerResponse(res);
      // Restore the draft after a visit to the Lab or a new login.
      const pending = loadLabDraft();
      if (pending && pending.source !== 'settings') {
        restoreDraft(pending, res);
        setActiveScope(pending.project);
        setNote(pending.note);
      }
    } catch (err: any) {
      setLoadError(err?.message || 'Could not load remote settings.');
    }
  }, [applyServerResponse, restoreDraft]);

  useEffect(() => {
    load();
  }, [load]);

  const changes = useMemo(() => {
    if (!serverState || !draftGlobal) return [];
    return diffAllSettings(
      serverState.settings,
      serverState.projects,
      draftGlobal,
      draftProjects,
    ) as Array<{ key: string; before: unknown; after: unknown }>;
  }, [serverState, draftGlobal, draftProjects]);

  const validation = useMemo(() => {
    if (!draftGlobal)
      return { valid: true, errors: {} as Record<string, string> };
    return validateSettings(draftGlobal, draftProjects) as {
      valid: boolean;
      errors: Record<string, string>;
    };
  }, [draftGlobal, draftProjects]);

  const dirty = changes.length > 0;

  useEffect(() => {
    if (!dirty) return;
    const warn = (event: BeforeUnloadEvent) => event.preventDefault();
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [dirty]);

  const setTab = (next: string) => {
    const params = new URLSearchParams(searchParams);
    params.set('tab', next);
    setSearchParams(params, { replace: true });
  };

  if (!serverState || !draftGlobal) {
    return <LoadState error={loadError} onRetry={load} />;
  }

  const readOnly = !serverState.editable;
  const disabled = readOnly || saving;
  const projectNames = Object.keys(draftProjects).sort();
  const isProjectScope = activeScope !== '' && activeScope in draftProjects;
  const activeSettings = isProjectScope
    ? draftProjects[activeScope]
    : draftGlobal;
  const errorPrefix = isProjectScope ? `projects.${activeScope}.` : '';

  const patchActiveSettings = (next: I.RemoteSettingsData) => {
    setSavedVersion(null);
    setSaveError(null);
    setServerField(null);
    if (isProjectScope) {
      setDraftProjects((prev) => ({ ...prev, [activeScope]: next }));
    } else {
      setDraftGlobal(next);
    }
  };

  const keepDraft = (source: string) => {
    saveLabDraft({
      draft: draftGlobal,
      published: serverState.settings,
      project: isProjectScope ? activeScope : '',
      projects: draftProjects,
      publishedProjects: serverState.projects,
      version: serverState.version,
      editable: serverState.editable,
      note,
      source,
    });
  };

  const openInLab = () => {
    keepDraft('settings');
    navigate('/lab');
  };

  /** Somebody else saved first: keep my changes on top of theirs. */
  const takeLatest = async () => {
    try {
      const res = readSettingsResponse(
        await getRemoteSettings(),
      ) as I.RemoteSettingsResponse;
      const mine = {
        published: serverState.settings,
        publishedProjects: serverState.projects,
        version: serverState.version,
        draft: draftGlobal,
        projects: draftProjects,
      };
      applyServerResponse(res);
      restoreDraft(mine, res);
    } catch (err: any) {
      setSaveError(err?.message || 'Could not load the latest settings.');
    }
  };

  const showSaveFailure = (err: unknown) => {
    const failure = describeSaveError(err, projectNames);
    if (failure.kind === 'conflict') {
      takeLatest();
      return;
    }
    if (failure.kind === 'login') keepDraft('login');
    setSaveError(failure.message);
    if (failure.field) {
      setServerField(failure.field);
      setActiveScope(failure.field.project);
      setTab(failure.field.tab);
    }
  };

  const handleSave = async () => {
    if (!validation.valid || readOnly || saving) return;
    setSaving(true);
    setSaveError(null);
    setServerField(null);
    try {
      const res = await saveRemoteSettings({
        version: serverState.version,
        settings: draftGlobal,
        projects: draftProjects,
        ...(note.trim() ? { note: note.trim() } : {}),
      });
      const saved = readSettingsResponse(res) as I.RemoteSettingsResponse;
      clearLabDraft();
      applyServerResponse(saved);
      setNote('');
      setSavedVersion(saved.version);
      if (activeScope && !(activeScope in saved.projects)) {
        setActiveScope('');
      }
      message.success(`Published settings v${saved.version}`);
    } catch (err) {
      showSaveFailure(err);
    } finally {
      setSaving(false);
    }
  };

  const handleDiscard = () => {
    setNotice(null);
    setDraftGlobal(cloneSettings(serverState.settings) as I.RemoteSettingsData);
    setDraftProjects(
      normalizeProjectsMap(serverState.projects) as Record<
        string,
        I.RemoteSettingsData
      >,
    );
    if (activeScope && !(activeScope in serverState.projects)) {
      setActiveScope('');
    }
    clearLabDraft();
    setNote('');
    setSaveError(null);
    setServerField(null);
  };

  const handleAddProject = (name: string) => {
    setDraftProjects((prev) => ({
      ...prev,
      [name]: createEmptySettings() as I.RemoteSettingsData,
    }));
    setActiveScope(name);
    setAddProjectOpen(false);
    setSavedVersion(null);
  };

  const handleRemoveProject = () => {
    if (!isProjectScope) return;
    setDraftProjects((prev) => {
      const next = { ...prev };
      delete next[activeScope];
      return next;
    });
    setActiveScope('');
    setSavedVersion(null);
  };

  const handleExportJson = () => {
    const payload = {
      schemaVersion: serverState.schemaVersion,
      version: serverState.version,
      settings: draftGlobal,
      projects: draftProjects,
    };
    downloadText(
      `logspy-settings-v${serverState.version}.json`,
      JSON.stringify(payload, null, 2),
    );
  };

  const handleCopyCli = () => {
    const cmd = settingsToCliCommand(
      activeSettings,
      isProjectScope ? activeScope : '',
    );
    copy(cmd);
    message.success('CLI command copied');
  };

  const invalidCount = Object.keys(validation.errors).length;
  const fieldErrors = serverField
    ? { ...validation.errors, [serverField.errorKey]: serverField.message }
    : validation.errors;

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <div className="min-h-0 flex-1 overflow-y-auto">
        <div className="mx-auto flex w-full max-w-4xl flex-col gap-3 p-3 sm:p-4">
          {/* Header */}
          <div className="flex flex-col gap-3 sm:flex-row sm:items-start sm:justify-between">
            <div className="min-w-0">
              <div className="flex flex-wrap items-center gap-2">
                <h1 className="m-0 text-lg font-semibold">Admin Settings</h1>
                <Badge variant="outline">v{serverState.version}</Badge>
                {isDemo && (
                  <Badge variant="secondary">Demo relay (local)</Badge>
                )}
              </div>
              <p className="m-0 text-sm text-muted-foreground">
                Change what connected devices capture, hide and show, without a
                new build.
              </p>
              <p className="m-0 text-sm">
                {RULE} A switch that is on means &quot;allowed if the app allows
                it&quot;.
              </p>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <Button
                type="button"
                variant="outline"
                size="touch"
                onClick={openInLab}
              >
                <FlaskConical />
                Test in Lab
              </Button>
              <Button
                type="button"
                variant="ghost"
                size="touch"
                nativeButton={false}
                render={
                  <a
                    href={getSettingsReferenceUrl()}
                    target="_blank"
                    rel="noreferrer"
                  />
                }
              >
                Docs Reference
                <ExternalLink />
              </Button>
            </div>
          </div>

          {/* Scope selector */}
          <Card className="flex flex-col gap-2 p-3 sm:flex-row sm:items-center sm:justify-between">
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-xs font-medium text-muted-foreground">
                Scope
              </span>
              <Select
                value={isProjectScope ? activeScope : '__global__'}
                onValueChange={(val) =>
                  setActiveScope(!val || val === '__global__' ? '' : val)
                }
              >
                <SelectTrigger className="min-w-48 data-[size=default]:h-11">
                  <SelectValue>
                    {isProjectScope
                      ? `Project: ${activeScope}`
                      : 'Global defaults'}
                  </SelectValue>
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="__global__">Global defaults</SelectItem>
                  {projectNames.map((name) => (
                    <SelectItem key={name} value={name}>
                      Project: {name}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <Button
                type="button"
                variant="outline"
                size="touch"
                disabled={disabled}
                onClick={() => setAddProjectOpen(true)}
              >
                <Plus />
                Add project override
              </Button>
              {isProjectScope && (
                <Button
                  type="button"
                  variant="destructive"
                  size="touch"
                  disabled={disabled}
                  onClick={handleRemoveProject}
                >
                  <Trash2 />
                  Remove override
                </Button>
              )}
            </div>
          </Card>

          {notice && <DraftNotice notice={notice} onDiscard={handleDiscard} />}

          {isProjectScope && (
            <Alert>
              <AlertTitle>Project override: {activeScope}</AlertTitle>
              <AlertDescription>
                What you set here replaces the Global value for this project.
                Privacy rules, ignored URLs, storage and remote control are
                joined with Global instead: the stricter value wins.
              </AlertDescription>
            </Alert>
          )}

          {readOnly && (
            <Alert>
              <AlertTitle>Read only</AlertTitle>
              <AlertDescription>
                Set <code>AUTH_PASSWORD</code> on the server to save remote
                settings changes. You can still test drafts in LOGSPY Lab.
              </AlertDescription>
            </Alert>
          )}

          {/* Tabs */}
          <Tabs value={activeTab} onValueChange={setTab} className="w-full">
            <ScrollRow>
              <TabsList
                activateOnFocus
                className="h-auto! w-max min-w-full justify-start sm:w-full"
              >
                {TAB_IDS.map((tab) => (
                  <TabsTrigger
                    key={tab}
                    value={tab}
                    className="min-h-11 px-3 sm:flex-1"
                  >
                    {TAB_LABELS[tab]}
                  </TabsTrigger>
                ))}
              </TabsList>
            </ScrollRow>

            <TabsContent value="privacy" className="mt-2">
              <PrivacyTab
                settings={activeSettings}
                disabled={disabled}
                errors={fieldErrors}
                errorPrefix={errorPrefix}
                onPatch={patchActiveSettings}
              />
            </TabsContent>

            <TabsContent value="capture" className="mt-2">
              <CaptureTab
                settings={activeSettings}
                disabled={disabled}
                errors={fieldErrors}
                errorPrefix={errorPrefix}
                onPatch={patchActiveSettings}
              />
            </TabsContent>

            <TabsContent value="tracking" className="mt-2">
              <TrackingTab
                settings={activeSettings}
                disabled={disabled}
                errors={fieldErrors}
                errorPrefix={errorPrefix}
                onPatch={patchActiveSettings}
              />
            </TabsContent>

            <TabsContent value="ui" className="mt-2">
              <UiTab
                settings={activeSettings}
                disabled={disabled}
                errors={fieldErrors}
                errorPrefix={errorPrefix}
                onPatch={patchActiveSettings}
              />
            </TabsContent>

            <TabsContent value="theme" className="mt-2">
              <ThemeTab
                settings={activeSettings}
                disabled={disabled}
                errors={fieldErrors}
                errorPrefix={errorPrefix}
                onPatch={patchActiveSettings}
              />
            </TabsContent>

            <TabsContent value="devices" className="mt-2">
              <div className="flex flex-col gap-3">
                <Card className="gap-3 p-4">
                  <h2 className="m-0 text-base font-semibold">
                    Import, Export & CLI
                  </h2>
                  <p className="m-0 text-xs text-muted-foreground">
                    Backup the full JSON config, import a file or snippet into
                    your draft, or copy a ready-to-run CLI command for the
                    current scope.
                  </p>
                  <div className="flex flex-wrap gap-2">
                    <Button
                      type="button"
                      variant="outline"
                      size="touch"
                      onClick={handleExportJson}
                    >
                      <Download />
                      Export JSON
                    </Button>
                    <Button
                      type="button"
                      variant="outline"
                      size="touch"
                      disabled={disabled}
                      onClick={() => setImportOpen(true)}
                    >
                      <Upload />
                      Import JSON
                    </Button>
                    <Button
                      type="button"
                      variant="outline"
                      size="touch"
                      onClick={handleCopyCli}
                    >
                      <Copy />
                      Copy CLI command
                    </Button>
                  </div>
                  <pre className="m-0 overflow-x-auto rounded-lg bg-muted p-3 font-mono text-xs">
                    {settingsToCliCommand(
                      activeSettings,
                      isProjectScope ? activeScope : '',
                    )}
                  </pre>
                </Card>

                <DeviceAdoption version={serverState.version} />

                <HistoryPanel
                  currentVersion={serverState.version}
                  editable={!readOnly}
                  onRolledBack={(res) => {
                    applyServerResponse(res);
                    setSavedVersion(res.version);
                    message.success(`Rolled back (now v${res.version})`);
                  }}
                  onConflict={takeLatest}
                />
              </div>
            </TabsContent>
          </Tabs>
        </div>
      </div>

      {!readOnly && (dirty || savedVersion !== null || saveError !== null) && (
        <SaveBar
          changes={changes}
          note={note}
          saving={saving}
          savedVersion={savedVersion}
          saveError={saveError}
          invalidCount={invalidCount}
          onNoteChange={setNote}
          onTestLab={openInLab}
          onDiscard={handleDiscard}
          onSave={handleSave}
        />
      )}

      <AddProjectDialog
        open={addProjectOpen}
        existing={projectNames}
        onClose={() => setAddProjectOpen(false)}
        onAdd={handleAddProject}
      />

      <ImportJsonDialog
        open={importOpen}
        onClose={() => setImportOpen(false)}
        onImport={(nextSettings, nextProjects) => {
          setDraftGlobal(nextSettings);
          if (nextProjects) setDraftProjects(nextProjects);
          setSavedVersion(null);
          message.success('Imported JSON into draft');
        }}
      />
    </div>
  );
};

export default Settings;
