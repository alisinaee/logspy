import { FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { Plus, X } from 'lucide-react';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Input } from '@/components/ui/input';

interface Props {
  id: 'headers' | 'keys';
  names: string[];
  /** The text in the add field, kept by the page so that Save can see it. */
  value: string;
  problem: string | null;
  disabled: boolean;
  onChange: (value: string) => void;
  onAdd: () => void;
  onRemove: (name: string) => void;
}

export const NameList = ({
  id,
  names,
  value,
  problem,
  disabled,
  onChange,
  onAdd,
  onRemove,
}: Props) => {
  const { t } = useTranslation('translation', { keyPrefix: 'privacy' });
  const submit = (event: FormEvent) => {
    event.preventDefault();
    onAdd();
  };

  return (
    <Card className="gap-3 p-4">
      <div>
        <h2 className="m-0 text-base font-semibold">{t(id)}</h2>
        <p className="m-0 text-sm text-muted-foreground">{t(`${id}-hint`)}</p>
      </div>
      {names.length ? (
        <ul className="m-0 flex list-none flex-wrap gap-2 p-0">
          {names.map((name) => (
            <li
              key={name}
              className="flex max-w-full items-center rounded-lg bg-muted pl-3"
            >
              <code className="min-w-0 break-all font-mono text-sm">
                {name}
              </code>
              <Button
                type="button"
                variant="ghost"
                size="icon-touch"
                disabled={disabled}
                aria-label={t('remove', { name })!}
                onClick={() => onRemove(name)}
              >
                <X />
              </Button>
            </li>
          ))}
        </ul>
      ) : (
        <p className="m-0 text-sm text-muted-foreground">{t('none')}</p>
      )}
      <form onSubmit={submit} className="flex gap-2">
        <Input
          aria-label={t(`${id}-input`)!}
          aria-invalid={!!problem}
          aria-describedby={problem ? `${id}-error` : undefined}
          placeholder={t(`${id}-input`)!}
          autoCapitalize="none"
          autoCorrect="off"
          spellCheck={false}
          disabled={disabled}
          value={value}
          onChange={(event) => onChange(event.target.value)}
          className="h-11 font-mono md:text-base"
        />
        <Button
          type="submit"
          variant="outline"
          size="touch"
          disabled={disabled}
        >
          <Plus />
          {t('add')}
        </Button>
      </form>
      {problem && (
        <p
          id={`${id}-error`}
          role="alert"
          className="m-0 text-sm text-destructive"
        >
          {t(`name-${problem}`)}
        </p>
      )}
    </Card>
  );
};
