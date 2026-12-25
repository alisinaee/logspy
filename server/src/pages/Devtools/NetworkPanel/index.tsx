import { memo, useRef, useState } from 'react';
import { useShallow } from 'zustand/react/shallow';
import { useTranslation } from 'react-i18next';
import { useSocketMessageStore } from '@/store/socket-message';
import { NetworkTable } from '@/components/NetworkTable';
import {
  FailedFilter,
  TypeFilter,
  useKindLabel,
  useTypeFilters,
} from '@/components/NetworkTable/TypeFilter';
import { useFailedFilter } from '@/components/NetworkTable/useFailedFilter';
import { PanelToolbar, SearchField } from '@/components/panel';
import { SectionLogActions } from '../SectionLogActions';
import { useTrackingOffEmpty } from '../device-context';
import { MoreVertical } from 'lucide-react';
import {
  DropdownMenu,
  DropdownMenuCheckboxItem,
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu';

const NetworkPanel = memo(() => {
  const { t } = useTranslation();
  const searchStepRef = useRef<(delta: number) => void>(() => undefined);
  const [match, setMatch] = useState({ index: 0, count: 0 });
  const trackingOff = useTrackingOffEmpty();

  const [networkKeyword, setNetworkKeyword, networkType, setNetworkType] =
    useSocketMessageStore(
      useShallow((state) => [
        state.networkKeyword,
        state.setNetworkKeyword,
        state.networkType,
        state.setNetworkType,
      ]),
    );

  const [networkMsg, storageMsg] = useSocketMessageStore(
    useShallow((state) => [state.networkMsg, state.storageMsg]),
  );

  const kindLabel = useKindLabel();
  const { failedOnly, setFailedOnly } = useFailedFilter();
  const typeFilters = useTypeFilters(networkMsg, networkType);

  return (
    <div className="network-panel flex h-full min-h-0 flex-col">
      <PanelToolbar
        actions={<SectionLogActions section="network" />}
        menu={
          <DropdownMenu>
            <DropdownMenuTrigger
              aria-label="Filters"
              className="inline-flex size-11 items-center justify-center rounded-lg border border-border text-foreground"
            >
              <MoreVertical className="size-4" />
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end" className="min-w-40">
              <DropdownMenuItem
                className="min-h-11"
                onClick={() => {
                  setNetworkType('All');
                  setFailedOnly(false);
                }}
              >
                Select all
              </DropdownMenuItem>
              {typeFilters.map((key) => (
                <DropdownMenuCheckboxItem
                  key={key}
                  className="min-h-11"
                  checked={networkType === key}
                  onCheckedChange={() => setNetworkType(key)}
                >
                  {kindLabel(key)}
                </DropdownMenuCheckboxItem>
              ))}
              <DropdownMenuCheckboxItem
                className="min-h-11"
                checked={failedOnly}
                onCheckedChange={setFailedOnly}
              >
                {t('network.filter-failed')}
              </DropdownMenuCheckboxItem>
            </DropdownMenuContent>
          </DropdownMenu>
        }
        search={
          <SearchField
            value={networkKeyword}
            onChange={setNetworkKeyword}
            label={t('network.filter-url', { defaultValue: 'Filter by URL' })}
            resultIndex={match.index}
            resultCount={networkKeyword.trim() ? match.count : undefined}
            onPrev={() => searchStepRef.current(-1)}
            onNext={() => searchStepRef.current(1)}
          />
        }
      >
        <TypeFilter
          data={networkMsg}
          value={networkType}
          onChange={setNetworkType}
        />
        <FailedFilter active={failedOnly} onChange={setFailedOnly} />
      </PanelToolbar>
      <NetworkTable
        data={networkMsg}
        empty={trackingOff}
        filterKeyword={networkKeyword}
        filterType={networkType}
        failedOnly={failedOnly}
        cookie={storageMsg.cookie}
        onMatchState={setMatch}
        searchStepRef={searchStepRef}
      />
    </div>
  );
});

export default NetworkPanel;
