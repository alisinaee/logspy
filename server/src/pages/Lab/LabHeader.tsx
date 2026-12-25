import { useState } from 'react';
import { useTranslation } from 'react-i18next';
import copy from 'copy-to-clipboard';
import { ArrowLeft, Copy, ExternalLink, Save } from 'lucide-react';
import { PageHeader } from '@/components/PageHeader';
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
import { Spinner } from '@/components/ui/spinner';
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { isDemo } from '@/utils/constants';
import { message } from '@/utils/message';
import { DiffList, SettingChange } from '../Settings/DiffList';
import { getLabDocsUrl } from '../Settings/FieldDocLink';
import type { ViewMode } from './types';

interface LabHeaderProps {
  version: number;
  changes: SettingChange[];
  project: string;
  editable: boolean;
  publishing: boolean;
  viewMode: ViewMode;
  cliCommand: () => string;
  onViewMode: (mode: ViewMode) => void;
  onBack: () => void;
  /** Checks the draft; `false` when it cannot be published. */
  onCheck: () => boolean;
  onPublish: () => void;
}

const showOwnData = () => {
  const heading = document.querySelector<HTMLElement>('#test-own h2');
  heading?.scrollIntoView({ block: 'start' });
  heading?.focus({ preventScroll: true });
};

export const LabHeader = ({
  version,
  changes,
  project,
  editable,
  publishing,
  viewMode,
  cliCommand,
  onViewMode,
  onBack,
  onCheck,
  onPublish,
}: LabHeaderProps) => {
  const { t } = useTranslation();
  const [confirm, setConfirm] = useState(false);
  const count = changes.length;

  return (
    <>
      <PageHeader
        title="LOGSPY Lab"
        description="See what a device would send before you publish."
        badge={
          <>
            <Badge variant={count ? 'default' : 'secondary'}>
              {count
                ? t('lab.draft', { count })
                : t('lab.published', { version })}
            </Badge>
            {project && <Badge variant="outline">Project: {project}</Badge>}
            {isDemo && <Badge variant="secondary">Demo relay</Badge>}
          </>
        }
        actions={
          <>
            <Button
              type="button"
              variant="ghost"
              size="touch"
              className="px-2 text-sm text-muted-foreground"
              onClick={showOwnData}
            >
              {t('lab.test-own')}
            </Button>
            <Button
              type="button"
              variant="ghost"
              size="touch"
              className="px-2 text-sm text-muted-foreground"
              aria-label="Copy CLI command"
              onClick={() => {
                copy(cliCommand());
                message.success('CLI command copied');
              }}
            >
              <Copy />
              CLI
            </Button>
            <Button
              type="button"
              variant="ghost"
              size="touch"
              className="px-2 text-sm text-muted-foreground"
              nativeButton={false}
              render={
                <a href={getLabDocsUrl()} target="_blank" rel="noreferrer" />
              }
            >
              Docs
              <ExternalLink />
            </Button>
            <Button
              type="button"
              variant="outline"
              size="touch"
              onClick={onBack}
            >
              <ArrowLeft />
              Settings
            </Button>
            <Button
              type="button"
              size="touch"
              disabled={!editable || publishing || count === 0}
              onClick={() => onCheck() && setConfirm(true)}
            >
              {publishing ? <Spinner className="size-4" /> : <Save />}
              {count
                ? t('lab.publish.button', { count })
                : t('lab.publish.nothing')}
            </Button>
          </>
        }
      >
        <Tabs
          value={viewMode}
          onValueChange={(value) => onViewMode(value as ViewMode)}
          className="items-end"
        >
          <TabsList
            activateOnFocus
            aria-label="Show results for"
            className="h-auto!"
          >
            <TabsTrigger value="draft" className="min-h-11 px-3">
              Draft
            </TabsTrigger>
            <TabsTrigger value="published" className="min-h-11 px-3">
              Published
            </TabsTrigger>
          </TabsList>
        </Tabs>
      </PageHeader>

      <Dialog open={confirm} onOpenChange={setConfirm}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>{t('lab.publish.title', { count })}</DialogTitle>
            <DialogDescription>{t('lab.publish.intro')}</DialogDescription>
          </DialogHeader>
          <DiffList changes={changes} />
          <DialogFooter>
            <Button
              type="button"
              variant="outline"
              size="touch"
              onClick={() => setConfirm(false)}
            >
              {t('lab.publish.cancel')}
            </Button>
            <Button
              type="button"
              size="touch"
              onClick={() => {
                setConfirm(false);
                onPublish();
              }}
            >
              {t('lab.publish.confirm')}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
};
