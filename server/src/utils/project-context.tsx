import {
  createContext,
  ReactNode,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
} from 'react';
import { useRequest } from 'ahooks';
import { useLocation, useSearchParams } from 'react-router-dom';
import { getReportSummary } from '@/apis/reports';
import { useAuth } from '@/utils/AuthContext';

const STORAGE_KEY = 'logspy.project';
const SCOPED_ROUTES = ['/overview', '/issues', '/releases'];

interface ProjectContextValue {
  projects: string[];
  project: string;
  setProject: (next: string) => void;
}

const ProjectContext = createContext<ProjectContextValue>({
  projects: [],
  project: '',
  setProject: () => undefined,
});

export const ProjectProvider = ({ children }: { children: ReactNode }) => {
  const { isAuthenticated } = useAuth();
  const { pathname } = useLocation();
  const [params, setParams] = useSearchParams();
  const [project, setProjectState] = useState<string>(() => {
    try {
      return window.localStorage.getItem(STORAGE_KEY) || '';
    } catch {
      return '';
    }
  });

  const { data: summary } = useRequest(
    () => getReportSummary({ range: '30d' }),
    {
      ready: isAuthenticated,
      pollingInterval: 30000,
      pollingWhenHidden: false,
    },
  );

  const isScoped = SCOPED_ROUTES.some(
    (route) => pathname === route || pathname.startsWith(`${route}/`),
  );

  // Keep global state synced when the URL carries ?project=.
  useEffect(() => {
    if (!isScoped) return;
    if (params.has('project')) {
      const fromUrl = params.get('project') || '';
      if (fromUrl !== project) {
        setProjectState(fromUrl);
        try {
          if (fromUrl) window.localStorage.setItem(STORAGE_KEY, fromUrl);
          else window.localStorage.removeItem(STORAGE_KEY);
        } catch {
          // Ignore storage errors.
        }
      }
    }
  }, [isScoped, params, project]);

  const setProject = useCallback(
    (next: string) => {
      const clean = next.trim();
      setProjectState(clean);
      try {
        if (clean) window.localStorage.setItem(STORAGE_KEY, clean);
        else window.localStorage.removeItem(STORAGE_KEY);
      } catch {
        // Ignore storage errors.
      }
      if (isScoped) {
        const nextParams = new URLSearchParams(params);
        nextParams.delete('offset');
        if (clean) nextParams.set('project', clean);
        else nextParams.delete('project');
        setParams(nextParams, { replace: true });
      }
    },
    [isScoped, params, setParams],
  );

  const projects = useMemo(() => {
    const list = summary?.projects || [];
    if (project && !list.includes(project)) return [...list, project].sort();
    return list;
  }, [project, summary?.projects]);

  const value = useMemo(
    () => ({ projects, project, setProject }),
    [projects, project, setProject],
  );

  return (
    <ProjectContext.Provider value={value}>{children}</ProjectContext.Provider>
  );
};

export const useProject = () => useContext(ProjectContext);
