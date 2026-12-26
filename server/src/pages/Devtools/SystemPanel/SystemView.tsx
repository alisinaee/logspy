import { ReactNode } from 'react';
import { useTranslation } from 'react-i18next';
import type { SpySystem } from '@huolala-tech/page-spy-types';
import { PanelToolbar } from '@/components/panel';
import SystemContent from '@/components/SystemContent';

/** The system details of a live device or of a recording. */
export const SystemView = ({
  data,
  actions,
  header,
  empty,
}: {
  data: SpySystem.DataItem[];
  actions?: ReactNode;
  header?: ReactNode;
  /** Shown while there are no details. */
  empty: ReactNode;
}) => {
  const { t } = useTranslation();

  return (
    <div className="flex h-full min-h-0 flex-col">
      <PanelToolbar actions={actions}>
        <span className="px-1 text-sm font-medium">
          {t('system.title', { defaultValue: 'System' })}
        </span>
      </PanelToolbar>
      <div className="min-h-0 flex-1 overflow-auto">
        {header}
        {data.length === 0 ? empty : <SystemContent data={data} />}
      </div>
    </div>
  );
};
