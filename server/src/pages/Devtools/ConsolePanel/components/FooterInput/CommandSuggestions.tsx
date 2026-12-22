import { useEffect, useRef } from 'react';
import { useTranslation } from 'react-i18next';
import { cn } from '@/lib/utils';

const COMMANDS = [
  '/help',
  '/status',
  '/tracking on',
  '/tracking off',
  '/record start',
  '/record save <note>',
  '/record cancel',
  '/actions',
];

export interface Suggestion {
  label: string;
  /** What the input gets; `/record save ` waits for the note. */
  value: string;
}

/** Commands that start with what is typed. None once one is typed in full. */
export const suggestCommands = (
  code: string,
  actions: string[],
): Suggestion[] => {
  if (!code.startsWith('/') || code.includes('\n')) return [];
  const typed = code.toLowerCase();
  const all = [...COMMANDS, ...actions.map((name) => `/run ${name}`)].map(
    (label) => ({ label, value: label.replace('<note>', '') }),
  );
  if (all.some((s) => s.value.toLowerCase() === typed)) return [];
  return all.filter((s) => s.value.toLowerCase().startsWith(typed));
};

export const CommandSuggestions = ({
  id,
  items,
  active,
  onPick,
}: {
  id: string;
  items: Suggestion[];
  active: number;
  onPick: (item: Suggestion) => void;
}) => {
  const { t } = useTranslation();
  const listRef = useRef<HTMLUListElement>(null);
  useEffect(() => {
    listRef.current?.children[active]?.scrollIntoView({ block: 'nearest' });
  }, [active]);

  return (
    <ul
      ref={listRef}
      id={id}
      role="listbox"
      aria-label={t('console.suggestions') as string}
      className="absolute inset-x-0 bottom-full m-0 max-h-60 list-none overflow-y-auto border-t border-border bg-popover p-1 shadow-md"
    >
      {items.map((item, index) => (
        <li
          key={item.label}
          id={`${id}-${index}`}
          role="option"
          aria-selected={index === active}
          // Keeps the focus, and the phone keyboard, on the input.
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => onPick(item)}
          className={cn(
            'flex min-h-11 cursor-pointer items-center border-l-2 px-3 font-mono text-sm break-all md:min-h-8',
            index === active
              ? 'border-primary bg-accent text-accent-foreground'
              : 'border-transparent text-muted-foreground',
          )}
        >
          {item.label}
        </li>
      ))}
    </ul>
  );
};
