import { ReactNode } from 'react';
import { cn } from '@/lib/utils';

/**
 * The header of every page: title, one short sentence where needed, and the
 * page's filters and actions on the right. `children` is a second row (tabs,
 * filter chips) under it.
 */
export const PageHeader = ({
  title,
  description,
  badge,
  actions,
  children,
  className,
}: {
  title: ReactNode;
  description?: ReactNode;
  badge?: ReactNode;
  actions?: ReactNode;
  children?: ReactNode;
  className?: string;
}) => (
  <header
    className={cn(
      'shrink-0 border-b border-border/40 bg-background px-4 py-3',
      className,
    )}
  >
    <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
      <div className="min-w-0 flex-1 basis-48">
        <div className="flex min-w-0 flex-wrap items-center gap-2">
          <h1 className="min-w-0 text-base font-semibold break-words">
            {title}
          </h1>
          {badge}
        </div>
        {description && (
          <p className="mt-0.5 text-sm text-muted-foreground">{description}</p>
        )}
      </div>
      {actions && (
        <div className="flex max-w-full flex-wrap items-center gap-2">
          {actions}
        </div>
      )}
    </div>
    {children && <div className="mt-3">{children}</div>}
  </header>
);
