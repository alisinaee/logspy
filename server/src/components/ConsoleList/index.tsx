import { SpyConsole } from '@huolala-tech/page-spy-types';
import {
  forwardRef,
  useCallback,
  useLayoutEffect,
  useRef,
  useMemo,
  useState,
} from 'react';
import { useMiscStore } from '@/store/misc';
import { VariableSizeList, ListProps, ListOnScrollProps } from 'react-window';
import { ConsoleItem } from './components/ConsoleItem';
import { readableRouteLine } from '@/utils/route-trace.js';

export type GroupedConsoleItem = SpyConsole.DataItem & {
  isGroup?: boolean;
  groupItems?: SpyConsole.DataItem[];
  groupTitle?: string;
};

export function groupConsoleItems(
  items: SpyConsole.DataItem[],
): GroupedConsoleItem[] {
  if (!items?.length) return [];
  const result: GroupedConsoleItem[] = [];
  let currentGroup: SpyConsole.DataItem[] | null = null;

  const partText = (value: unknown) => {
    if (typeof value === 'string') return value;
    if (typeof value === 'number' || typeof value === 'boolean')
      return String(value);
    return '';
  };

  const extractCleanText = (item: SpyConsole.DataItem): string => {
    const fromLogs = item.logs?.map((l) => partText(l.value)).join(' ') || '';
    const message = (item as { message?: unknown }).message;
    const raw = fromLogs.trim()
      ? fromLogs
      : typeof message === 'string'
      ? message
      : '';
    return raw.replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '').trim();
  };

  // Talker wraps each line in a box. The top and bottom rules are only
  // decoration, so they never become a row.
  const isBoxSeparator = (value: string) => {
    const stripped = value.replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '').trim();
    if (!stripped) return false;
    return (
      /^[┌┐└┘│├┤┬┴┼─\s_\-]+$/.test(stripped) && /[┌┐└┘│├┤┬┴┼─]/.test(stripped)
    );
  };

  const presentItem = (item: SpyConsole.DataItem): SpyConsole.DataItem => {
    if (!item.logs?.length) return item;
    let changed = false;
    const logs = item.logs.map((log) => {
      if (typeof log.value !== 'string') return log;
      const value = readableRouteLine(log.value)
        .replace(/\u001b\[[0-9;]*[a-zA-Z]/g, '')
        .replace(/^[ \t]*│ ?/, '')
        .replace(/ ?│[ \t]*$/, '');
      if (value === log.value) return log;
      changed = true;
      return { ...log, value };
    });
    return changed ? { ...item, logs } : item;
  };

  const flushGroup = () => {
    if (!currentGroup || currentGroup.length === 0) {
      currentGroup = null;
      return;
    }
    if (currentGroup.length === 1) {
      result.push(presentItem(currentGroup[0]));
      currentGroup = null;
      return;
    }

    const contentOf = (it: SpyConsole.DataItem) =>
      extractCleanText(it)
        .replace(/^[┌┐└┘│├┤┬┴┼─\s]+/, '')
        .replace(/[┌┐└┘│├┤┬┴┼─\s]+$/, '')
        .trim();
    let titleLine = '';
    for (const it of currentGroup) {
      const clean = contentOf(it);
      if (!clean || /^[─\-]+$/.test(clean)) continue;
      if (!titleLine) titleLine = clean;
      // Talker puts the tag on the first content line: [http-response] | ...
      if (/^\[[^\]]+\]/.test(clean)) {
        titleLine = clean;
        break;
      }
    }
    if (!titleLine) {
      titleLine = extractCleanText(currentGroup[0]) || 'Log group';
    }

    let worstType: SpyConsole.DataItem['logType'] = 'log';
    for (const it of currentGroup) {
      if (it.logType === 'error') {
        worstType = 'error';
        break;
      }
      if (it.logType === 'warn') {
        worstType = 'warn';
      }
    }

    const first = currentGroup[0];
    const groupedItem: GroupedConsoleItem = {
      ...first,
      id: `group-${first.id}`,
      logType: worstType,
      isGroup: true,
      groupItems: currentGroup,
      groupTitle: titleLine,
    };
    result.push(groupedItem);
    currentGroup = null;
  };

  for (const item of items) {
    const text = extractCleanText(item);
    const hasValue = Boolean(
      item.logs?.some(
        (l) => l.value !== null && l.value !== undefined && l.value !== '',
      ),
    );
    const legacyMessage =
      typeof (item as { message?: unknown }).message === 'string' &&
      String((item as { message?: unknown }).message).trim() !== '';
    if (!text && !hasValue && !legacyMessage) continue;
    if (isBoxSeparator(text)) {
      if (text.includes('┌')) {
        if (currentGroup) flushGroup();
        currentGroup = [];
      }
      if (text.includes('└')) flushGroup();
      continue;
    }

    const isBoxLine = /[┌│├└]/.test(text);
    const isBoxStart = text.includes('┌');

    if (isBoxLine) {
      if (isBoxStart && currentGroup) flushGroup();
      if (!currentGroup) currentGroup = [];
      currentGroup.push(presentItem(item));
      // One Talker box stays one group. A 150-line cut split the JSON body.
      if (text.includes('└')) flushGroup();
    } else {
      if (currentGroup) flushGroup();
      result.push(presentItem(item));
    }
  }

  if (currentGroup) flushGroup();
  return result;
}

const ROW_HEIGHT = 44;

const rowKey = (item: GroupedConsoleItem, index: number) =>
  item.id || String(index);

/** Measures synchronously on mount so the list never starts at 0x0. */
const useBoxSize = (ref: React.RefObject<HTMLElement>) => {
  const [size, setSize] = useState({ width: 0, height: 0 });
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;
    const update = () => {
      const { clientWidth: width, clientHeight: height } = el;
      setSize((prev) =>
        prev.width === width && prev.height === height
          ? prev
          : { width, height },
      );
    };
    update();
    const observer = new ResizeObserver(update);
    observer.observe(el);
    window.addEventListener('resize', update);
    return () => {
      observer.disconnect();
      window.removeEventListener('resize', update);
    };
  }, [ref]);
  return size;
};

interface Props {
  data: SpyConsole.DataItem[];
  onScroll: (props: ListOnScrollProps) => void;
  onActivate?: (item: SpyConsole.DataItem) => void;
  activeIndex?: number;
  /** `true` stays at the newest row, `false` holds the text still. */
  follow?: boolean;
}

export const ConsoleList = forwardRef<VariableSizeList, Props>(
  ({ data, onScroll, onActivate, activeIndex, follow }, ref) => {
    const innerRef = useRef<VariableSizeList>(null);
    const listRef = ref ?? innerRef;
    const outerRef = useRef<HTMLDivElement>(null);
    // By row, not by place: old rows leave the top while new ones arrive.
    const heights = useRef<Map<string, number>>(new Map());
    const keys = useRef<string[]>([]);
    const followRef = useRef(follow);
    followRef.current = follow;
    const [measured, setMeasured] = useState(0);

    const groupedData = useMemo(() => groupConsoleItems(data), [data]);
    const rows = useRef(groupedData);
    rows.current = groupedData;

    // react-window remembers sizes by place, so drop those that have moved.
    useLayoutEffect(() => {
      const before = keys.current;
      keys.current = groupedData.map(rowKey);
      const moved = before.findIndex((key, i) => key !== keys.current[i]);
      if (moved >= 0) Object(listRef).current?.resetAfterIndex(moved, true);
    }, [groupedData, listRef]);

    const onHeightChange = useCallback(
      (index: number, height: number) => {
        const item = rows.current[index];
        if (!item) return;
        const key = rowKey(item, index);
        const known = heights.current.get(key);
        if (known === height) return;
        heights.current.set(key, height);
        // A row above the reader turns out taller than guessed: move with it.
        const outer = outerRef.current;
        if (outer && followRef.current === false && known === undefined) {
          const row = outer.querySelector<HTMLElement>(
            `[data-index="${index}"]`,
          );
          if (row && row.offsetTop < outer.scrollTop) {
            outer.scrollTop += height - ROW_HEIGHT;
          }
        }
        Object(listRef).current?.resetAfterIndex(index, true);
        if (followRef.current) setMeasured((count) => count + 1);
      },
      [listRef],
    );

    const getItemSize = useCallback((index: number) => {
      const item = rows.current[index];
      return (item && heights.current.get(rowKey(item, index))) || ROW_HEIGHT;
    }, []);

    const [openIds, setOpenIds] = useState<ReadonlySet<string>>(
      () => new Set(),
    );
    const toggleOpen = useCallback((id: string) => {
      setOpenIds((prev) => {
        const next = new Set(prev);
        if (next.has(id)) next.delete(id);
        else next.add(id);
        return next;
      });
      // Reading a row means stop following the tail.
      useMiscStore.getState().setIsAutoScroll(false);
    }, []);

    const itemRenderer: ListProps<GroupedConsoleItem[]>['children'] =
      useCallback(
        ({ index, style, data }) => {
          const item = data[index];
          return (
            <div
              style={style}
              data-index={index}
              className={index === activeIndex ? 'bg-muted' : undefined}
              onClick={() => onActivate?.(item)}
            >
              <ConsoleItem
                data={item}
                expanded={openIds.has(item.id || String(index))}
                onToggle={() => toggleOpen(item.id || String(index))}
                onHeightChange={(height) => onHeightChange(index, height)}
              />
            </div>
          );
        },
        [activeIndex, openIds, toggleOpen, onActivate, onHeightChange],
      );

    const wrapperRef = useRef<HTMLDivElement>(null);
    const size = useBoxSize(wrapperRef);

    useLayoutEffect(() => {
      if (!follow || !groupedData.length) return;
      Object(listRef).current?.scrollToItem(groupedData.length - 1, 'end');
    }, [follow, groupedData, listRef, measured, size]);

    return (
      <div ref={wrapperRef} className="h-full w-full overflow-hidden">
        {size.height > 0 && size.width > 0 && (
          <VariableSizeList
            ref={listRef}
            outerRef={outerRef}
            // The browser must not move the text on top of the above.
            style={{ overflowAnchor: 'none' }}
            width={size.width}
            height={size.height}
            itemSize={getItemSize}
            itemData={groupedData}
            itemCount={groupedData.length}
            itemKey={(index, rowData) => rowData[index].id || String(index)}
            onScroll={onScroll}
          >
            {itemRenderer}
          </VariableSizeList>
        )}
      </div>
    );
  },
);
