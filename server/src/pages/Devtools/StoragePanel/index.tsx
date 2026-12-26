import { useEffect, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { Plus, RefreshCw, Trash2 } from 'lucide-react';
import type { SpyStorage } from '@huolala-tech/page-spy-types';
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
import { useSocketMessageStore } from '@/store/socket-message';
import { StorageType, useStorageTypes } from '@/store/platform-config';
import { DBTable } from '@/components/DBTable';
import { StorageDetail } from '@/components/StorageTable';
import { DetailPane, FilterChip, PanelToolbar } from '@/components/panel';
import { message } from '@/utils/message';
import { useDevice } from '../device-context';
import { StorageContent } from './StorageContent';
import { useShallow } from 'zustand/react/shallow';

export const StoragePanel = () => {
  const { t } = useTranslation();
  const device = useDevice();
  const [refresh, clearRecord] = useSocketMessageStore(
    useShallow((state) => [state.refresh, state.clearRecord]),
  );
  const storageTypes = useStorageTypes();

  const [activeTab, setActiveTab] = useState<StorageType | 'indexedDB'>(() =>
    storageTypes.length > 0 ? storageTypes[0].name : 'localStorage',
  );
  const [selected, setSelected] = useState<SpyStorage.Data | null>(null);
  const [editOpen, setEditOpen] = useState(false);
  const [editKey, setEditKey] = useState('');
  const [editVal, setEditVal] = useState('');

  useEffect(() => {
    if (
      storageTypes.length > 0 &&
      !storageTypes.some((s) => s.name === activeTab)
    ) {
      setActiveTab(storageTypes[0].name);
    }
  }, [storageTypes, activeTab]);

  useEffect(() => setSelected(null), [activeTab]);

  // A LOGSPY device only answers `refresh`, it does not push app storage.
  useEffect(() => {
    if (activeTab === 'AppStorage') refresh('AppStorage');
  }, [activeTab, refresh]);

  const canEdit = !!device && activeTab === 'AppStorage';

  const submitEdit = async (e: FormEvent) => {
    e.preventDefault();
    if (!device) return;
    const reply = await device.control.sendSlash(
      `/storage set ${editKey.trim()} ${editVal}`,
    );
    if (reply) {
      message.success(reply);
      setEditOpen(false);
      refresh('AppStorage');
    }
  };

  const deleteKey = async (key: string) => {
    if (!device) return;
    const reply = await device.control.sendSlash(`/storage del ${key}`);
    if (reply) {
      message.success(reply);
      setSelected(null);
      refresh('AppStorage');
    }
  };

  return (
    <div className="flex h-full min-h-0 flex-col bg-background">
      <PanelToolbar
        actions={
          <>
            {canEdit && (
              <Button
                variant="outline"
                size="sm"
                className="h-8 gap-1 text-xs"
                onClick={() => {
                  setEditKey(selected?.name || '');
                  setEditVal(
                    typeof selected?.value === 'string' ? selected.value : '',
                  );
                  setEditOpen(true);
                }}
              >
                <Plus className="size-3.5" />
                {selected ? 'Edit key' : 'Add key'}
              </Button>
            )}
            {canEdit && selected && (
              <Button
                variant="outline"
                size="sm"
                className="h-8 gap-1 text-xs text-destructive"
                onClick={() => void deleteKey(selected.name)}
              >
                <Trash2 className="size-3.5" />
                Delete
              </Button>
            )}
            <Button
              variant="ghost"
              size="icon-touch"
              aria-label={t('common.refresh')!}
              className="md:size-8 md:min-h-0 md:min-w-0"
              onClick={() => refresh(activeTab)}
            >
              <RefreshCw />
            </Button>
            <Button
              variant="ghost"
              size="icon-touch"
              aria-label={t('common.clear')!}
              className="md:size-8 md:min-h-0 md:min-w-0"
              onClick={() => {
                clearRecord('storage');
                setSelected(null);
              }}
            >
              <Trash2 />
            </Button>
          </>
        }
      >
        {storageTypes.map((st) => {
          const Icon = st.icon;
          return (
            <FilterChip
              key={st.name}
              active={activeTab === st.name}
              onClick={() => setActiveTab(st.name)}
              icon={Icon && <Icon />}
            >
              {st.label}
            </FilterChip>
          );
        })}
      </PanelToolbar>
      {activeTab === 'indexedDB' ? (
        <div className="min-h-0 flex-1">
          <DBTable />
        </div>
      ) : (
        <div className="flex min-h-0 flex-1">
          <div className="min-w-0 flex-1 overflow-auto">
            <StorageContent
              activeTab={activeTab}
              selected={selected}
              onSelect={setSelected}
            />
          </div>
          <DetailPane
            open={!!selected}
            onClose={() => setSelected(null)}
            title={selected?.name ?? ''}
          >
            {selected && <StorageDetail row={selected} />}
          </DetailPane>
        </div>
      )}
      <Dialog open={editOpen} onOpenChange={(o) => !o && setEditOpen(false)}>
        <DialogContent>
          <form onSubmit={submitEdit} className="flex flex-col gap-3">
            <DialogHeader>
              <DialogTitle>Edit SharedPreferences key</DialogTitle>
              <DialogDescription>
                Sends <code>/storage set</code> to this device (requires{' '}
                <code>allowStorageEdit</code>; <code>logspy.*</code> keys are
                protected).
              </DialogDescription>
            </DialogHeader>
            <Input
              required
              placeholder="Key name (e.g. theme)"
              value={editKey}
              onChange={(e) => setEditKey(e.target.value)}
            />
            <Input
              placeholder="Value"
              value={editVal}
              onChange={(e) => setEditVal(e.target.value)}
            />
            <DialogFooter>
              <Button
                type="button"
                variant="outline"
                onClick={() => setEditOpen(false)}
              >
                Cancel
              </Button>
              <Button type="submit">Save key</Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>
    </div>
  );
};
