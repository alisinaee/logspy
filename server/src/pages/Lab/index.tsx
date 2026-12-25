import { useDeferredValue, useMemo, useState } from 'react';
import { useTranslation } from 'react-i18next';
import { useNavigate } from 'react-router-dom';
import { CircleAlert, Play } from 'lucide-react';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Skeleton } from '@/components/ui/skeleton';
import { DraftNotice } from '../Settings/DraftNotice';
import { saveLabDraft } from '../Settings/draft-bridge';
import {
  createEmptySettings,
  diffAllSettings,
  formatBytesShort,
  mergeProjectSettings,
  settingsToCliCommand,
} from '../Settings/settings-model';
import { AppLimits, AppLimitValues } from './AppLimits';
import { NO_APP_LIMITS, appRuns } from './app-limits-model';
import { CustomTester } from './CustomTester';
import { LabHeader } from './LabHeader';
import { PhonePreview } from './PhonePreview';
import { QuickTweaks } from './QuickTweaks';
import { ResultCard } from './ResultCard';
import { SecretsCard } from './SecretsCard';
import { TryOnDevice } from './TryOnDevice';
import { SCENARIOS, compareSimulations } from './simulator';
import { CompareItem, DEFAULT_CUSTOM, SimResult, ViewMode } from './types';
import { useLabSettings } from './useLabSettings';

interface Comparison {
  dropped: number;
  cut: number;
  redactions: number;
  bytesBefore: number;
  bytesAfter: number;
  changedCount: number;
  items: CompareItem[];
}

const merged = (
  global: I.RemoteSettingsData | null | undefined,
  project: I.RemoteSettingsData | null,
) => {
  if (!global) return createEmptySettings() as I.RemoteSettingsData;
  return project
    ? (mergeProjectSettings(global, project) as I.RemoteSettingsData)
    : global;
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
          <Skeleton className="h-24 w-full" />
          <Skeleton className="h-64 w-full" />
        </div>
      ) : (
        <Alert variant="destructive">
          <CircleAlert className="size-4" />
          <AlertTitle>Could not load Lab</AlertTitle>
          <AlertDescription className="flex flex-wrap items-center justify-between gap-2">
            <span>{error}</span>
            <Button variant="outline" size="touch" onClick={onRetry}>
              Retry
            </Button>
          </AlertDescription>
        </Alert>
      )}
    </div>
  </div>
);

const Kpis = ({ comparison }: { comparison: Comparison }) => (
  <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 md:grid-cols-5">
    {[
      { label: 'Redactions', value: String(comparison.redactions) },
      { label: 'Not sent', value: String(comparison.dropped) },
      { label: 'Cut', value: String(comparison.cut) },
      {
        label: 'Bytes saved',
        value: formatBytesShort(
          Math.max(0, comparison.bytesBefore - comparison.bytesAfter),
        ),
      },
      { label: 'Changed scenarios', value: String(comparison.changedCount) },
    ].map((kpi) => (
      <Card
        key={kpi.label}
        size="sm"
        className="gap-0.5 p-3 border border-border/40 ring-0"
      >
        <span className="text-[11px] text-muted-foreground">{kpi.label}</span>
        <span className="font-mono text-base font-semibold">{kpi.value}</span>
      </Card>
    ))}
  </div>
);

const Scenarios = ({
  items,
  viewMode,
}: {
  items: CompareItem[];
  viewMode: ViewMode;
}) => {
  const { t } = useTranslation();
  const [selected, setSelected] = useState('all');
  const shown =
    selected === 'all' ? items : items.filter((item) => item.id === selected);

  return (
    <>
      <Card className="gap-3 p-4 border border-border/40 ring-0">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <h2 className="m-0 text-sm font-semibold">Simulation Scenarios</h2>
          <Button
            type="button"
            variant={selected === 'all' ? 'default' : 'outline'}
            size="touch"
            className="text-sm"
            aria-pressed={selected === 'all'}
            onClick={() => setSelected('all')}
          >
            <Play />
            {t('lab.run-all', { count: SCENARIOS.length })}
          </Button>
        </div>
        <div className="flex flex-wrap gap-1.5">
          {SCENARIOS.map((s) => (
            <Button
              key={s.id}
              type="button"
              size="touch"
              variant={selected === s.id ? 'default' : 'outline'}
              className="text-xs"
              aria-pressed={selected === s.id}
              onClick={() => setSelected(s.id)}
            >
              {s.title}
            </Button>
          ))}
        </div>
      </Card>

      <div className="flex flex-col gap-3">
        {shown.map((item) => (
          <ResultCard key={item.id} item={item} viewMode={viewMode} />
        ))}
      </div>
    </>
  );
};

const Lab = () => {
  const navigate = useNavigate();
  const lab = useLabSettings();
  const { serverState, draftGlobal, draftProjects, projectScope, inProject } =
    lab;
  const [viewMode, setViewMode] = useState<ViewMode>('draft');
  const [custom, setCustom] = useState(DEFAULT_CUSTOM);
  const [customActive, setCustomActive] = useState(false);

  const [appLimits, setAppLimits] = useState<AppLimitValues>(NO_APP_LIMITS);
  const runs = useMemo(() => appRuns(appLimits), [appLimits]);

  const scope = inProject ? draftProjects[projectScope] : draftGlobal;
  const effectiveDraft = useMemo(
    () => merged(draftGlobal, inProject ? draftProjects[projectScope] : null),
    [draftGlobal, draftProjects, projectScope, inProject],
  );
  const effectivePublished = useMemo(
    () =>
      merged(
        serverState?.settings,
        serverState?.projects[projectScope] ?? null,
      ),
    [serverState, projectScope],
  );

  // Typing stays responsive while the scenarios run again.
  const slowDraft = useDeferredValue(effectiveDraft);
  const slowRuns = useDeferredValue(runs);

  const comparison = useMemo(
    () =>
      compareSimulations(
        slowRuns.all(slowDraft) as SimResult[],
        slowRuns.all(effectivePublished) as SimResult[],
      ) as Comparison,
    [slowRuns, slowDraft, effectivePublished],
  );

  const customComparison = useMemo(() => {
    if (!customActive) return null;
    try {
      const draft = runs.custom(custom, effectiveDraft) as SimResult;
      const published = runs.custom(custom, effectivePublished) as SimResult;
      return {
        item: compareSimulations([draft], [published]).items[0] as CompareItem,
      };
    } catch (err: any) {
      return { error: String(err?.message || err) };
    }
  }, [runs, custom, customActive, effectiveDraft, effectivePublished]);

  const changes = useMemo(() => {
    if (!serverState || !draftGlobal) return [];
    return diffAllSettings(
      serverState.settings,
      serverState.projects,
      draftGlobal,
      draftProjects,
    );
  }, [serverState, draftGlobal, draftProjects]);

  if (!serverState || !draftGlobal || !scope) {
    return <LoadState error={lab.loadError} onRetry={lab.load} />;
  }

  const backToSettings = () => {
    saveLabDraft({
      draft: draftGlobal,
      published: serverState.settings,
      project: projectScope,
      projects: draftProjects,
      publishedProjects: serverState.projects,
      version: serverState.version,
      editable: serverState.editable,
      source: 'lab',
    });
    navigate('/settings');
  };

  const published = viewMode === 'published';
  const sideOf = (item: CompareItem) =>
    (published && item.published) || item.draft;
  const own = customComparison?.item ? sideOf(customComparison.item) : null;

  return (
    <div className="min-h-0 flex-1 overflow-y-auto [scrollbar-gutter:stable]">
      <LabHeader
        version={serverState.version}
        changes={changes}
        project={projectScope}
        editable={serverState.editable}
        publishing={lab.publishing}
        viewMode={viewMode}
        cliCommand={() => settingsToCliCommand(draftGlobal, projectScope)}
        onViewMode={setViewMode}
        onBack={backToSettings}
        onCheck={lab.check}
        onPublish={lab.publish}
      />
      <div className="flex w-full max-w-5xl flex-col gap-4 p-3 sm:p-4">
        {lab.notice && (
          <DraftNotice notice={lab.notice} onDiscard={lab.discard} />
        )}

        {lab.publishError && (
          <Alert variant="destructive">
            <AlertDescription>{lab.publishError}</AlertDescription>
          </Alert>
        )}

        <SecretsCard
          results={comparison.items.map(sideOf)}
          own={own}
          custom={custom}
          runs={runs}
          effective={effectiveDraft}
          scope={scope}
          scopeName={inProject ? projectScope : ''}
          canHide={!published}
          onChange={lab.patchScope}
        />

        <QuickTweaks
          scope={scope}
          effective={effectiveDraft}
          global={inProject ? draftGlobal : null}
          onChange={lab.patchScope}
        />

        <AppLimits limits={appLimits} onChange={setAppLimits} />

        <Kpis comparison={comparison} />

        <PhonePreview
          settings={published ? effectivePublished : effectiveDraft}
        />

        <TryOnDevice draft={effectiveDraft} />

        <Scenarios items={comparison.items} viewMode={viewMode} />

        <CustomTester
          custom={custom}
          comparison={customComparison}
          viewMode={viewMode}
          onChange={setCustom}
          onRun={() => setCustomActive(true)}
        />
      </div>
    </div>
  );
};

export default Lab;
