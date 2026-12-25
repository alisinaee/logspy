import { useTranslation } from 'react-i18next';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { Button } from '@/components/ui/button';

export interface DraftNoticeData {
  version: number;
  count: number;
  conflicts: string[];
}

export const DraftNotice = ({
  notice,
  onDiscard,
}: {
  notice: DraftNoticeData;
  onDiscard: () => void;
}) => {
  const { t } = useTranslation();
  return (
    <Alert>
      <AlertTitle>
        {t('settings.draft.published', { version: notice.version })}
      </AlertTitle>
      <AlertDescription className="flex flex-col items-start gap-2">
        <span>{t('settings.draft.kept', { count: notice.count })}</span>
        {notice.conflicts.length > 0 && (
          <span className="break-all text-warning">
            {t('settings.draft.both', { fields: notice.conflicts.join(', ') })}
          </span>
        )}
        <Button
          type="button"
          variant="outline"
          size="touch"
          onClick={onDiscard}
        >
          {t('settings.draft.discard')}
        </Button>
      </AlertDescription>
    </Alert>
  );
};
