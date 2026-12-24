import { FilterChip } from '@/components/panel';

export type NetworkType =
  | 'All'
  | 'Fetch/XHR'
  | 'CSS'
  | 'JS'
  | 'Img'
  | 'Socket'
  | 'Other';

/** Takes the kind from `resourceKind`, which is the requestType for most rows. */
export const RESOURCE_TYPE: Map<NetworkType, (kind: string) => boolean> =
  new Map([
    ['All', () => true],
    [
      'Fetch/XHR',
      (kind: string) =>
        /(fetch|xhr|mp-request|mp-upload|eventsource)/.test(kind),
    ],
    ['Socket', (kind: string) => /(websocket)/.test(kind)],
    ['CSS', (kind: string) => /css/.test(kind)],
    ['JS', (kind: string) => /script/.test(kind)],
    ['Img', (kind: string) => /img/.test(kind)],
    [
      'Other',
      (kind: string) =>
        !/(fetch|xhr|mp-request|mp-upload|eventsource|css|script|img|audio|video)/.test(
          kind,
        ),
    ],
  ]);

interface Props {
  value?: NetworkType;
  onChange: (type: NetworkType) => void;
}

export const TypeFilter = ({ value = 'All', onChange }: Props) => (
  <>
    {[...RESOURCE_TYPE.keys()].map((key) => (
      <FilterChip
        key={key}
        active={value === key}
        onClick={() => onChange(key)}
      >
        {key}
      </FilterChip>
    ))}
  </>
);
