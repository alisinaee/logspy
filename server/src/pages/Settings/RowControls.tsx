import { Input } from '@/components/ui/input';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';

const NOT_SET = '__default__';

/** A select whose first choice leaves the setting unset. */
export const ChoiceSelect = ({
  label,
  value,
  options,
  unset = 'App default',
  disabled,
  onChange,
}: {
  label: string;
  value: string | null;
  options: Array<{ value: string; label: string }>;
  unset?: string;
  disabled: boolean;
  onChange: (next: string | null) => void;
}) => (
  <Select
    value={value ?? NOT_SET}
    disabled={disabled}
    onValueChange={(next) =>
      onChange(!next || next === NOT_SET ? null : String(next))
    }
  >
    <SelectTrigger
      aria-label={label}
      className="min-w-40 flex-1 data-[size=default]:h-11 sm:flex-none"
    >
      <SelectValue>
        {value === null
          ? unset
          : options.find((item) => item.value === value)?.label ?? value}
      </SelectValue>
    </SelectTrigger>
    <SelectContent>
      <SelectItem value={NOT_SET}>{unset}</SelectItem>
      {options.map((item) => (
        <SelectItem key={item.value} value={item.value}>
          {item.label}
        </SelectItem>
      ))}
    </SelectContent>
  </Select>
);

export const NumberInput = ({
  value,
  onChange,
  ...props
}: Omit<React.ComponentProps<typeof Input>, 'value' | 'onChange'> & {
  value: number | null;
  onChange: (next: number | null) => void;
}) => (
  <Input
    {...props}
    type="number"
    value={value ?? ''}
    onChange={(e) => {
      const raw = e.target.value;
      onChange(raw === '' ? null : Number(raw));
    }}
    className="h-11 w-24 font-mono"
  />
);
