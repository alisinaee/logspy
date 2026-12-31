import { Outlet, useLocation } from 'react-router-dom';
import { Suspense, useState } from 'react';
import { useTitle } from 'ahooks';
import { LoadingFallback } from '@/components/LoadingFallback';
import { CommandPalette } from '@/components/CommandPalette';
import { ProjectProvider } from '@/utils/project-context';
import { BRAND_NAME } from '@/utils/brand';
import { BottomBar, Sidebar, TopBar, useNavCounts } from './nav';

const Page = () => (
  <Suspense fallback={<LoadingFallback />}>
    <Outlet />
  </Suspense>
);

const Shell = () => {
  const counts = useNavCounts();
  const [paletteOpen, setPaletteOpen] = useState(false);
  return (
    <div className="flex h-dvh overflow-hidden bg-background text-foreground">
      <Sidebar counts={counts} onOpenSearch={() => setPaletteOpen(true)} />
      <div className="flex min-w-0 flex-1 flex-col">
        <TopBar onOpenSearch={() => setPaletteOpen(true)} />
        <main className="flex min-h-0 flex-1 flex-col">
          <Page />
        </main>
        <BottomBar counts={counts} />
      </div>
      <CommandPalette open={paletteOpen} onOpenChange={setPaletteOpen} />
    </div>
  );
};

export const Layouts = () => {
  useTitle(BRAND_NAME);
  const { pathname } = useLocation();

  // Devtools keeps the whole screen.
  if (pathname.startsWith('/devtools')) {
    return (
      <div className="flex h-dvh flex-col overflow-hidden bg-background text-foreground">
        <main className="flex min-h-0 flex-1 flex-col">
          <Page />
        </main>
      </div>
    );
  }
  return (
    <ProjectProvider>
      <Shell />
    </ProjectProvider>
  );
};
