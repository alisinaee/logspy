import { useMemo } from 'react';
import { CircleAlert } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { FilterChip } from '@/components/panel';
import { ResolvedNetworkInfo } from '@/utils';
import { requestKind } from '../request-info';

export type RequestKind = ReturnType<typeof requestKind>;
export type NetworkType = 'All' | RequestKind;

const FILTERS: NetworkType[] = [
  'All',
  'api',
  'image',
  'media',
  'socket',
  'css',
  'js',
  'other',
];

// Only a web page has these, so they show up when the list has such rows.
const WEB_ONLY: NetworkType[] = ['css', 'js'];

export const matchesType = (row: ResolvedNetworkInfo, type: NetworkType) =>
  type === 'All' || requestKind(row) === type;

/** The word for a kind, the same in the filters and in the Type column. */
export const useKindLabel = () => {
  const { t } = useTranslation();
  return (type: NetworkType) => String(t(`network.kind-${type.toLowerCase()}`));
};

/** The filters that make sense for these rows. */
export const useTypeFilters = (
  data: ResolvedNetworkInfo[],
  value: NetworkType,
) =>
  useMemo(() => {
    const present = new Set(data.map(requestKind));
    return FILTERS.filter(
      (type) =>
        !WEB_ONLY.includes(type) ||
        type === value ||
        present.has(type as RequestKind),
    );
  }, [data, value]);

export const FailedFilter = ({
  active,
  onChange,
}: {
  active: boolean;
  onChange: (active: boolean) => void;
}) => {
  const { t } = useTranslation();
  return (
    <FilterChip
      active={active}
      onClick={() => onChange(!active)}
      icon={<CircleAlert aria-hidden />}
    >
      {t('network.filter-failed')}
    </FilterChip>
  );
};

interface Props {
  data: ResolvedNetworkInfo[];
  value?: NetworkType;
  onChange: (type: NetworkType) => void;
}

export const TypeFilter = ({ data, value = 'All', onChange }: Props) => {
  const label = useKindLabel();
  const filters = useTypeFilters(data, value);
  return (
    <>
      {filters.map((type) => (
        <FilterChip
          key={type}
          active={value === type}
          onClick={() => onChange(type)}
        >
          {label(type)}
        </FilterChip>
      ))}
    </>
  );
};
