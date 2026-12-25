import { useTranslation } from 'react-i18next';
import { Play } from 'lucide-react';
import { Alert, AlertDescription } from '@/components/ui/alert';
import { Button } from '@/components/ui/button';
import { Card } from '@/components/ui/card';
import { Input } from '@/components/ui/input';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import { Textarea } from '@/components/ui/textarea';
import { ResultCard } from './ResultCard';
import type { CompareItem, CustomSample, ViewMode } from './types';

interface CustomTesterProps {
  custom: CustomSample;
  comparison: { item?: CompareItem; error?: string } | null;
  viewMode: ViewMode;
  onChange: (change: (current: CustomSample) => CustomSample) => void;
  onRun: () => void;
}

export const CustomTester = ({
  custom,
  comparison,
  viewMode,
  onChange,
  onRun,
}: CustomTesterProps) => {
  const { t } = useTranslation();
  return (
    <Card id="test-own" className="gap-3 p-4 border border-border/40 ring-0">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h2
            tabIndex={-1}
            className="m-0 text-sm font-semibold outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
          >
            Test your own data
          </h2>
          <p className="m-0 text-xs text-muted-foreground">
            Paste any request, console line, error, storage JSON, or route path.
          </p>
        </div>
        <Button type="button" size="touch" onClick={onRun}>
          <Play />
          Run
        </Button>
      </div>
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
        <Select
          value={custom.category}
          onValueChange={(val) =>
            val && onChange((c) => ({ ...c, category: val }))
          }
        >
          <SelectTrigger
            aria-label="Kind of data"
            className="w-full data-[size=default]:h-11"
          >
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="network">Network request</SelectItem>
            <SelectItem value="console">Console / Talker log</SelectItem>
            <SelectItem value="error">Uncaught error</SelectItem>
            <SelectItem value="storage">Stored value</SelectItem>
            <SelectItem value="route">Navigation route</SelectItem>
          </SelectContent>
        </Select>
        {custom.category === 'network' && (
          <Select
            value={custom.method}
            onValueChange={(val) =>
              val && onChange((c) => ({ ...c, method: val }))
            }
          >
            <SelectTrigger
              aria-label="HTTP method"
              className="w-full data-[size=default]:h-11"
            >
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {['GET', 'POST', 'PUT', 'PATCH', 'DELETE'].map((m) => (
                <SelectItem key={m} value={m}>
                  {m}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        )}
        {['network', 'route', 'storage'].includes(custom.category) && (
          <Input
            aria-label={
              custom.category === 'storage' ? 'Key' : 'URL or route path'
            }
            placeholder={
              custom.category === 'storage' ? 'Key' : 'URL or route path'
            }
            value={custom.url}
            onChange={(e) => onChange((c) => ({ ...c, url: e.target.value }))}
            className="h-11 font-mono text-xs sm:col-span-1"
          />
        )}
      </div>
      {custom.category === 'network' && (
        <Textarea
          aria-label="Headers"
          rows={2}
          placeholder='Headers JSON or "Name: Value" lines'
          value={custom.headers}
          onChange={(e) => onChange((c) => ({ ...c, headers: e.target.value }))}
          className="font-mono text-xs"
        />
      )}
      <Textarea
        aria-label="Body or message"
        rows={5}
        placeholder="Body, console line, error message, or stored value"
        value={custom.body}
        onChange={(e) => onChange((c) => ({ ...c, body: e.target.value }))}
        className="font-mono text-xs"
      />
      <Textarea
        rows={3}
        placeholder={String(t('lab.secrets-placeholder'))}
        aria-label={String(t('lab.secrets-placeholder'))}
        value={custom.secrets}
        onChange={(e) => onChange((c) => ({ ...c, secrets: e.target.value }))}
        className="font-mono text-xs"
      />
      {comparison?.error && (
        <Alert variant="destructive">
          <AlertDescription>{comparison.error}</AlertDescription>
        </Alert>
      )}
      {comparison?.item && (
        <ResultCard item={comparison.item} viewMode={viewMode} />
      )}
    </Card>
  );
};
