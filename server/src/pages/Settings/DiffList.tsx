import { formatDiffValue } from './diff-text';

export interface SettingChange {
  key: string;
  before: unknown;
  after: unknown;
}

export const DiffList = ({ changes }: { changes: SettingChange[] }) => (
  <ul className="m-0 max-h-40 list-none space-y-1 overflow-y-auto rounded-lg border border-border bg-background p-2 text-xs">
    {changes.map((item) => (
      <li key={item.key} className="break-all font-mono">
        <span className="text-primary-text">{item.key}</span>:{' '}
        <span className="text-muted-foreground">
          {formatDiffValue(item.before)}
        </span>{' '}
        → <span className="text-foreground">{formatDiffValue(item.after)}</span>
      </li>
    ))}
  </ul>
);
