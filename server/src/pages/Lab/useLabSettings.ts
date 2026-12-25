import { useCallback, useEffect, useState } from 'react';
import { getRemoteSettings, saveRemoteSettings } from '@/apis';
import { RequestFailed } from '@/apis/RequestFailed';
import { message } from '@/utils/message';
import type { DraftNoticeData } from '../Settings/DraftNotice';
import { carryDraft } from '../Settings/draft-rebase';
import { clearLabDraft, loadLabDraft } from '../Settings/draft-bridge';
import {
  cloneSettings,
  normalizeProjectsMap,
  readSettingsResponse,
  validateSettings,
} from '../Settings/settings-model';

type Projects = Record<string, I.RemoteSettingsData>;

const copyOf = (settings: I.RemoteSettingsData) =>
  cloneSettings(settings) as unknown as I.RemoteSettingsData;

/** The server's settings, the draft on top of them, and publishing it. */
export const useLabSettings = () => {
  const [serverState, setServerState] =
    useState<I.RemoteSettingsResponse | null>(null);
  const [draftGlobal, setDraftGlobal] = useState<I.RemoteSettingsData | null>(
    null,
  );
  const [draftProjects, setDraftProjects] = useState<Projects>({});
  const [projectScope, setProjectScope] = useState('');
  const [loadError, setLoadError] = useState<string | null>(null);
  const [publishing, setPublishing] = useState(false);
  const [publishError, setPublishError] = useState<string | null>(null);
  const [notice, setNotice] = useState<DraftNoticeData | null>(null);

  const show = useCallback(
    (global: I.RemoteSettingsData, projects: unknown) => {
      setDraftGlobal(copyOf(global));
      setDraftProjects(normalizeProjectsMap(projects) as Projects);
    },
    [],
  );

  /** Shows a draft on top of what is published now. */
  const restore = useCallback(
    (
      pending: Parameters<typeof carryDraft>[0] | null,
      res: I.RemoteSettingsResponse,
    ) => {
      setServerState(res);
      if (!pending) {
        show(res.settings, res.projects);
        setNotice(null);
        return;
      }
      const carried = carryDraft(pending, res);
      show(
        carried.settings as unknown as I.RemoteSettingsData,
        carried.projects,
      );
      setNotice(carried.notice);
    },
    [show],
  );

  const fetchLatest = async () =>
    readSettingsResponse(await getRemoteSettings()) as I.RemoteSettingsResponse;

  const load = useCallback(async () => {
    setLoadError(null);
    setPublishError(null);
    try {
      const res = await fetchLatest();
      const pending = loadLabDraft();
      restore(pending, res);
      setProjectScope(pending?.project || '');
    } catch (err: any) {
      setLoadError(err?.message || 'Could not load settings for Lab.');
    }
  }, [restore]);

  useEffect(() => {
    load();
  }, [load]);

  const inProject = Boolean(projectScope && draftProjects[projectScope]);

  /** Writes the settings of the scope that is shown. */
  const patchScope = (next: I.RemoteSettingsData) => {
    setPublishError(null);
    if (inProject) {
      setDraftProjects((all) => ({ ...all, [projectScope]: next }));
    } else {
      setDraftGlobal(next);
    }
  };

  const check = () => {
    const result = validateSettings(draftGlobal, draftProjects);
    if (result.valid) return true;
    const [key, problem] = Object.entries(result.errors)[0];
    setPublishError(`Fix ${key}: ${problem}`);
    return false;
  };

  /** Somebody else published first: keep my changes on top of theirs. */
  const takeLatest = async () => {
    try {
      restore(
        {
          published: serverState!.settings,
          publishedProjects: serverState!.projects,
          version: serverState!.version,
          draft: draftGlobal!,
          projects: draftProjects,
        },
        await fetchLatest(),
      );
    } catch (err: any) {
      setPublishError(err?.message || 'Could not load the latest settings.');
    }
  };

  const discard = () => {
    clearLabDraft();
    restore(null, serverState!);
  };

  const publish = async () => {
    if (!serverState?.editable || publishing) return;
    setPublishing(true);
    setPublishError(null);
    try {
      const saved = readSettingsResponse(
        await saveRemoteSettings({
          version: serverState.version,
          settings: draftGlobal!,
          projects: draftProjects,
          note: 'Published from LOGSPY Lab',
        }),
      ) as I.RemoteSettingsResponse;
      setServerState(saved);
      show(saved.settings, saved.projects);
      clearLabDraft();
      setNotice(null);
      message.success(`Published v${saved.version}`);
    } catch (err: any) {
      if (err instanceof RequestFailed && err.statusCode === 409) {
        await takeLatest();
      } else {
        setPublishError(err?.message || 'Could not publish settings.');
      }
    } finally {
      setPublishing(false);
    }
  };

  return {
    serverState,
    draftGlobal,
    draftProjects,
    projectScope,
    inProject,
    loadError,
    publishing,
    publishError,
    notice,
    discard,
    load,
    patchScope,
    check,
    publish,
  };
};
