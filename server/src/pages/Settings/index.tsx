import {
  FormEvent,
  Fragment,
  useCallback,
  useEffect,
  useMemo,
  useRef,
  useState,
} from 'react';
import { useTranslation } from 'react-i18next';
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
import { PageHeader } from '@/components/PageHeader';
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
import { Textarea } from '@/components/ui/textarea';
import { isDemo } from '@/utils/constants';
import { message } from '@/utils/message';
import { DeviceAdoption } from './DeviceAdoption';
import { ServerHealthCard } from './ServerHealthCard';
import { DraftNotice, DraftNoticeData } from './DraftNotice';
import { carryDraft } from './draft-rebase';
import { DiffList } from './DiffList';
import { ScrollRow } from './ScrollRow';
import { downloadText } from './download';
import { getSettingsReferenceUrl, SCHEMA_FIELDS } from './FieldDocLink';
import { HistoryPanel } from './HistoryPanel';
import { CaptureTab, PrivacyTab } from './PrivacyCaptureTabs';
import { ThemeTab, TrackingTab, UiTab } from './TrackingUiThemeTabs';
import { ReportsSettings, ReportsTab } from './ReportsTab';
import { WebhooksTab } from './WebhooksTab';
import { TokensAuditTab } from './TokensAuditTab';
import { searchSettings, SECTIONS } from './search-model';
import { Rows, RowState, SURFACE } from './SettingRow';
import { clearLabDraft, loadLabDraft, saveLabDraft } from './draft-bridge';
import { describeSaveError, ServerFieldError } from './save-errors';
import {
  cloneSettings,
  createEmptySettings,
  diffAllSettings,
  diffSettings,
  EMPTY_SETTINGS,
  getFieldValue,
  setFieldValue,
  normalizeProjectsMap,
  normalizeSettings,
  projectNameProblem,
  readSettingsResponse,
  settingsToCliCommand,
  validateSettings,
} from './settings-model';

const TAB_IDS = SECTIONS.map((section) => section.id);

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
      <div className="flex w-full max-w-5xl flex-col gap-2 p-3">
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
  <div className="min-h-0 flex-1 overflow-y-auto [scrollbar-gutter:stable]">
    <div className="flex w-full max-w-5xl flex-col gap-3 p-3 sm:p-4">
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
  const { t } = useTranslation();
  const rawTab = searchParams.get('tab') || TAB_IDS[0];
  const activeTab = TAB_IDS.includes(rawTab) ? rawTab : TAB_IDS[0];
  const [query, setQuery] = useState('');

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
    setQuery('');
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

  const published = isProjectScope
    ? serverState.projects[activeScope]
    : serverState.settings;
  const keysBetween = (before: unknown, after: unknown) =>
    new Set<string>(
      diffSettings(before, after).map((change: { key: string }) => change.key),
    );
  const found = searchSettings(SCHEMA_FIELDS, query) as Set<string> | null;
  const rows: RowState = {
    changed: keysBetween(EMPTY_SETTINGS, activeSettings),
    unsaved: keysBetween(published ?? EMPTY_SETTINGS, activeSettings),
    visible: found,
    disabled,
    onReset: (key) =>
      patchActiveSettings(
        setFieldValue(
          activeSettings,
          key,
          getFieldValue(createEmptySettings(), key),
        ) as I.RemoteSettingsData,
      ),
  };
  const tabProps = {
    settings: activeSettings,
    disabled,
    errorPrefix,
    onPatch: patchActiveSettings,
  };

  const invalidCount = Object.keys(validation.errors).length;
  const fieldErrors = serverField
    ? { ...validation.errors, [serverField.errorKey]: serverField.message }
    : validation.errors;

  const sectionNode = (id: string) => {
    const props = { ...tabProps, errors: fieldErrors };
    if (id === 'reports') {
      const settings = activeSettings as I.RemoteSettingsData & {
        reports: ReportsSettings;
      };
      return (
        <ReportsTab
          reports={settings.reports}
          project={isProjectScope}
          disabled={disabled}
          errors={fieldErrors}
          errorPrefix={errorPrefix}
          onChange={(reports) =>
            patchActiveSettings({
              ...settings,
              reports,
            } as I.RemoteSettingsData)
          }
        />
      );
    }
    if (id === 'privacy') return <PrivacyTab {...props} />;
    if (id === 'capture') return <CaptureTab {...props} />;
    if (id === 'tracking') return <TrackingTab {...props} />;
    if (id === 'ui') return <UiTab {...props} />;
    if (id === 'theme') return <ThemeTab {...props} />;
    if (id === 'webhooks') return <WebhooksTab disabled={disabled} />;
    if (id === 'access') return <TokensAuditTab disabled={disabled} />;
    return (
      <>
        <section className={`${SURFACE} flex flex-col gap-3 p-4`}>
          <h2 className="m-0 text-sm font-semibold">Import, Export & CLI</h2>
          <p className="m-0 text-xs text-muted-foreground">
            Backup the full JSON config, import a file or snippet into your
            draft, or copy a ready-to-run CLI command for the current scope.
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
        </section>

        <ServerHealthCard disabled={readOnly} />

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
      </>
    );
  };

  const shownSections = found
    ? SECTIONS.filter((section) =>
        SCHEMA_FIELDS.some(
          (field) =>
            found.has(field.key) && section.groups.includes(field.group),
        ),
      )
    : SECTIONS.filter((section) => section.id === activeTab);
  const sectionLabel = (section: { id: string; label: string }) =>
    t(`settings.section.${section.id}`, { defaultValue: section.label });
  const searchLabel = String(
    t('settings.search.label', { defaultValue: 'Search settings' }),
  );

  return (
    <div className="flex min-h-0 flex-1 flex-col">
      <PageHeader
        className="max-sm:[&_p]:hidden"
        title={t('settings.title', { defaultValue: 'Settings' })}
        description="Change what connected devices capture, hide and show, without a new build."
        badge={
          <>
            <Badge variant="outline">v{serverState.version}</Badge>
            {isDemo && <Badge variant="secondary">Demo relay (local)</Badge>}
          </>
        }
        actions={
          <>
            <Select
              value={isProjectScope ? activeScope : '__global__'}
              onValueChange={(val) => {
                if (val === '__add__') setAddProjectOpen(true);
                else setActiveScope(!val || val === '__global__' ? '' : val);
              }}
            >
              <SelectTrigger
                aria-label="Scope"
                className="min-w-48 data-[size=default]:h-11"
              >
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
                <SelectItem value="__add__" disabled={disabled}>
                  {t('settings.scope.add', { defaultValue: 'Add project…' })}
                </SelectItem>
              </SelectContent>
            </Select>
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
              className="text-muted-foreground"
              nativeButton={false}
              render={
                <a
                  href={getSettingsReferenceUrl()}
                  target="_blank"
                  rel="noreferrer"
                />
              }
            >
              Docs
              <ExternalLink />
            </Button>
          </>
        }
      />
      <div className="min-h-0 flex-1 overflow-y-auto [scrollbar-gutter:stable]">
        <div className="flex w-full max-w-5xl flex-col gap-4 p-3 sm:p-4">
          {notice && <DraftNotice notice={notice} onDiscard={handleDiscard} />}

          {!dirty && savedVersion !== null && (
            <p role="status" className="m-0 text-sm text-success">
              Published v{savedVersion}. Connected devices get it now; others
              when they next connect or start.
            </p>
          )}

          {isProjectScope && (
            <Alert>
              <AlertTitle>Project override: {activeScope}</AlertTitle>
              <AlertDescription>
                What you set here replaces the Global value for this project.
                Privacy rules, ignored URLs, storage and remote control are
                joined with Global instead: the stricter value wins.
              </AlertDescription>
              <Button
                type="button"
                variant="destructive"
                size="touch"
                className="mt-2 justify-self-start"
                disabled={disabled}
                onClick={handleRemoveProject}
              >
                <Trash2 />
                Remove override
              </Button>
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

          <div className="flex flex-col gap-4 lg:grid lg:grid-cols-[13.5rem_minmax(0,1fr)] lg:grid-rows-[auto_1fr] lg:items-start lg:gap-x-6">
            <Input
              type="search"
              aria-label={searchLabel}
              placeholder={searchLabel}
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              className="h-11 w-full bg-card/60 lg:col-start-2 lg:row-start-1 lg:h-9"
            />
            <nav
              aria-label={String(
                t('settings.section.nav', {
                  defaultValue: 'Settings sections',
                }),
              )}
              className="min-w-0 lg:sticky lg:top-4 lg:col-start-1 lg:row-span-2 lg:row-start-1 lg:border-r lg:border-border/50 lg:pr-4"
            >
              <ScrollRow>
                <div className="flex w-max gap-1 lg:w-full lg:flex-col lg:gap-4">
                  {[
                    { heading: 'Monitoring', ids: ['reports', 'webhooks'] },
                    {
                      heading: 'App Runtime',
                      ids: ['privacy', 'capture', 'tracking', 'ui', 'theme'],
                    },
                    { heading: 'Administration', ids: ['access', 'devices'] },
                  ].map((group) => (
                    <div key={group.heading} className="flex lg:flex-col">
                      <div className="hidden px-2.5 pb-1 text-[10px] font-medium uppercase tracking-wider text-muted-foreground/65 lg:block">
                        {group.heading}
                      </div>
                      <ul className="m-0 flex list-none gap-1 p-0 lg:flex-col lg:gap-0.5">
                        {group.ids
                          .map((id) => SECTIONS.find((s) => s.id === id))
                          .filter(Boolean)
                          .map((section) => {
                            const sec = section!;
                            const active = !found && sec.id === activeTab;
                            return (
                              <li key={sec.id}>
                                <button
                                  type="button"
                                  aria-current={active ? 'page' : undefined}
                                  onClick={() => setTab(sec.id)}
                                  className={`flex min-h-10 w-full items-center whitespace-nowrap rounded-md px-2.5 text-left text-[13px] transition-colors lg:min-h-8 ${
                                    active
                                      ? 'bg-foreground/[0.07] font-medium text-foreground shadow-[inset_2px_0_0_0_var(--primary)]'
                                      : 'text-muted-foreground hover:bg-foreground/[0.04] hover:text-foreground'
                                  }`}
                                >
                                  {sectionLabel(sec)}
                                </button>
                              </li>
                            );
                          })}
                      </ul>
                    </div>
                  ))}
                </div>
              </ScrollRow>
            </nav>

            <Rows state={rows}>
              <div className="flex min-w-0 flex-col gap-4 lg:col-start-2 lg:row-start-2">
                <p role="status" className="sr-only">
                  {found
                    ? t('settings.search.count', {
                        count: found.size,
                        defaultValue: '{{count}} settings found',
                      })
                    : ''}
                </p>
                {found && !shownSections.length && (
                  <div className={`${SURFACE} flex flex-col items-start p-4`}>
                    <p className="m-0 text-sm">
                      {t('settings.search.none', {
                        defaultValue: 'No setting matches.',
                      })}
                    </p>
                    <Button
                      type="button"
                      variant="link"
                      size="touch"
                      className="px-0"
                      onClick={() => setQuery('')}
                    >
                      {t('settings.search.clear', {
                        defaultValue: 'Clear search',
                      })}
                    </Button>
                  </div>
                )}
                {shownSections.map((section) => (
                  <Fragment key={section.id}>
                    {sectionNode(section.id)}
                  </Fragment>
                ))}
              </div>
            </Rows>
          </div>
        </div>
      </div>

      {!readOnly && (dirty || saveError !== null) && (
        <SaveBar
          changes={changes}
          note={note}
          saving={saving}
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
