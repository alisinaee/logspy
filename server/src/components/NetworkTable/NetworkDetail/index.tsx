import { SpyStorage } from '@huolala-tech/page-spy-types';
import copy from 'copy-to-clipboard';
import { Braces, Copy, FlaskConical, Terminal } from 'lucide-react';
import { memo, useState, type FormEvent } from 'react';
import { useTranslation } from 'react-i18next';
import { Button } from '@/components/ui/button';
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog';
import { Input } from '@/components/ui/input';
import { Textarea } from '@/components/ui/textarea';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { useDevice } from '@/pages/Devtools/device-context';
import { ResolvedNetworkInfo } from '@/utils';
import { message } from '@/utils/message';
import { StatusCode } from '../StatusCode';
import { getTime, validEntries } from '../utils';
import { durationOf, methodLabel } from '../request-info';
import { formatDateTime } from '@/utils/clock';
import { buildCurlCommand, cutText, responseLogText } from '../body-codec';
import { QueryParamsBlock } from '../QueryParamsBlock';
import { RequestPayloadBlock } from '../RequestPayloadBlock';
import { ResponseBody } from '../ResponseBody';
import { DetailSection, KeyValueList } from '../DetailParts';

interface Props {
  data: ResolvedNetworkInfo;
  cookie?: SpyStorage.GetTypeDataItem['data'];
}

const EmptyHint = ({ text }: { text: string }) => (
  <div className="py-2 text-xs text-muted-foreground">{text}</div>
);

const GeneralRow = ({ label, value }: { label: string; value: string }) => (
  <div>
    <span className="font-semibold text-foreground">{label}: </span>
    <span className="text-muted-foreground">{value}</span>
  </div>
);

const HeadersTab = ({ data }: { data: ResolvedNetworkInfo }) => {
  const { t } = useTranslation();
  const { requestHeader, responseHeader } = data;
  const started = Number(data.startTime);
  const duration = durationOf(data);
  return (
    <>
      <DetailSection label="General">
        <div className="space-y-1 font-mono text-xs break-all md:text-sm">
          <div>
            <span className="font-semibold text-foreground">URL: </span>
            <span className="text-muted-foreground">{data.url}</span>
          </div>
          <GeneralRow label="Method" value={methodLabel(data)} />
          <div className="flex items-center gap-1">
            <span className="font-semibold text-foreground">Status: </span>
            <span className="text-muted-foreground">
              <StatusCode data={data} />
            </span>
          </div>
          <GeneralRow
            label={t('network.started')}
            value={started ? formatDateTime(started) : '-'}
          />
          <GeneralRow
            label={t('network.duration')}
            value={duration === null ? '-' : getTime(duration)}
          />
        </div>
      </DetailSection>
      {[
        { label: 'Request Headers', list: requestHeader },
        { label: 'Response Headers', list: responseHeader },
      ].map(({ label, list }) => (
        <DetailSection key={label} label={label}>
          {validEntries(list) ? (
            <KeyValueList data={list} />
          ) : (
            <EmptyHint text="(empty)" />
          )}
        </DetailSection>
      ))}
    </>
  );
};

const PayloadTab = ({ data }: { data: ResolvedNetworkInfo }) => {
  const { getData, requestPayload, requestHeader } = data;
  const urlencoded = requestHeader?.some(
    ([name, value]) =>
      name.toLowerCase() === 'content-type' &&
      value.includes('application/x-www-form-urlencoded'),
  );
  const cut = cutText(data.requestTruncated);
  return (
    <>
      {(!!requestPayload?.length || !!cut) && (
        <RequestPayloadBlock
          data={requestPayload || ''}
          urlencoded={urlencoded}
          cut={cut}
        />
      )}
      {validEntries(getData) && <QueryParamsBlock data={getData} />}
    </>
  );
};

export const NetworkDetail = memo(({ data, cookie }: Props) => {
  const { t } = useTranslation();
  const device = useDevice();
  const [tab, setTab] = useState('headers');
  const [mockOpen, setMockOpen] = useState(false);
  const [mockPattern, setMockPattern] = useState('');
  const [mockStatus, setMockStatus] = useState('503');
  const [mockDelay, setMockDelay] = useState('0');
  const [mockBody, setMockBody] = useState('{"error":"mocked"}');

  const openMock = () => {
    try {
      const u = new URL(data.url);
      setMockPattern(u.pathname);
    } catch {
      setMockPattern(data.url);
    }
    setMockOpen(true);
  };

  const submitMock = async (e: FormEvent) => {
    e.preventDefault();
    if (!device) return;
    const rule = {
      urlContains: mockPattern.trim(),
      statusCode: Number.parseInt(mockStatus, 10) || 503,
      delayMs: Math.max(0, Number.parseInt(mockDelay, 10) || 0),
      body: mockBody,
    };
    const reply = await device.control.sendSlash(
      `/mock add ${JSON.stringify(rule)}`,
    );
    if (reply) {
      message.success(reply);
      setMockOpen(false);
    }
  };

  const isStream =
    data.requestType === 'websocket' || data.requestType === 'eventsource';
  const hasPayload =
    !!data.requestPayload?.length ||
    !!cutText(data.requestTruncated) ||
    validEntries(data.getData);
  const visible = [
    'headers',
    ...(hasPayload ? ['payload'] : []),
    isStream ? 'messages' : 'response',
  ];
  const current = visible.includes(tab) ? tab : 'headers';

  const labels: Record<string, string> = {
    headers: t('network.tab-headers', { defaultValue: 'Headers' }),
    payload: t('network.tab-payload', { defaultValue: 'Payload' }),
    response: t('network.tab-response', { defaultValue: 'Response' }),
    messages: t('network.tab-messages', { defaultValue: 'Messages' }),
  };

  const responseText = [
    '# Response',
    `status: ${data.status ?? ''}`,
    ...(data.responseHeader || []).map(([key, value]) => `${key}: ${value}`),
    responseLogText(data.response, data.responseReason, data.responseTruncated),
  ]
    .filter(Boolean)
    .join('\n');
  const fullText = [buildCurlCommand(data, cookie), '', responseText].join(
    '\n',
  );

  const onCopy = (text: string) => {
    copy(text);
    message.success(t('network.copied', { defaultValue: 'Copied' }));
  };

  return (
    <Tabs value={current} onValueChange={setTab} className="gap-0">
      <div className="flex flex-wrap gap-2 border-b border-border px-3 py-2">
        <Button
          variant="outline"
          size="touch"
          className="md:h-8 md:min-h-0 md:text-sm"
          onClick={() => onCopy(data.url)}
        >
          <Copy />
          {t('network.copy-url', { defaultValue: 'Copy URL' })}
        </Button>
        <Button
          variant="outline"
          size="touch"
          className="md:h-8 md:min-h-0 md:text-sm"
          onClick={() => onCopy(buildCurlCommand(data, cookie))}
        >
          <Terminal />
          {t('network.copy-as-curl', { defaultValue: 'Copy as cURL' })}
        </Button>
        <Button
          variant="outline"
          size="touch"
          className="md:h-8 md:min-h-0 md:text-sm"
          onClick={() => onCopy(responseText)}
        >
          <Braces />
          {t('network.copy-response', { defaultValue: 'Copy response' })}
        </Button>
        <Button
          variant="outline"
          size="touch"
          className="md:h-8 md:min-h-0 md:text-sm"
          onClick={() => onCopy(fullText)}
        >
          <Copy />
          {t('network.copy-full', { defaultValue: 'Copy full' })}
        </Button>
        {device && (
          <Button
            variant="outline"
            size="touch"
            className="md:h-8 md:min-h-0 md:text-sm"
            onClick={openMock}
          >
            <FlaskConical />
            Mock URL
          </Button>
        )}
      </div>
      <TabsList
        variant="line"
        // As high as its tabs, with the line under them inside: a row that
        // scrolls sideways would otherwise scroll up and down too.
        className="w-full justify-start overflow-x-auto overflow-y-hidden rounded-none border-b border-border px-1 py-0 group-data-horizontal/tabs:h-auto"
      >
        {visible.map((key) => (
          <TabsTrigger
            key={key}
            value={key}
            className="h-11 flex-none px-3 text-sm group-data-horizontal/tabs:after:bottom-0 md:h-9 md:min-h-0"
          >
            {labels[key]}
          </TabsTrigger>
        ))}
      </TabsList>
      <TabsContent value="headers">
        <HeadersTab data={data} />
      </TabsContent>
      <TabsContent value="payload">
        <PayloadTab data={data} />
      </TabsContent>
      <TabsContent value="response">
        <ResponseBody data={data} />
      </TabsContent>
      <TabsContent value="messages">
        <ResponseBody data={data} />
      </TabsContent>
      <Dialog open={mockOpen} onOpenChange={(o) => !o && setMockOpen(false)}>
        <DialogContent>
          <form onSubmit={submitMock} className="flex flex-col gap-3">
            <DialogHeader>
              <DialogTitle>Mock URL rule</DialogTitle>
              <DialogDescription>
                Push an opt-in mock/fault rule to this device via{' '}
                <code>/mock add</code> (requires <code>allowNetworkMock</code>).
              </DialogDescription>
            </DialogHeader>
            <Input
              required
              placeholder="URL contains (e.g. /v1/checkout)"
              value={mockPattern}
              onChange={(e) => setMockPattern(e.target.value)}
            />
            <div className="grid grid-cols-2 gap-2">
              <Input
                type="number"
                placeholder="Status (e.g. 503)"
                value={mockStatus}
                onChange={(e) => setMockStatus(e.target.value)}
              />
              <Input
                type="number"
                min={0}
                max={30000}
                placeholder="Delay ms"
                value={mockDelay}
                onChange={(e) => setMockDelay(e.target.value)}
              />
            </div>
            <Textarea
              rows={3}
              className="font-mono text-xs"
              value={mockBody}
              onChange={(e) => setMockBody(e.target.value)}
            />
            <DialogFooter>
              <Button
                type="button"
                variant="outline"
                onClick={() => setMockOpen(false)}
              >
                Cancel
              </Button>
              <Button type="submit">Push mock rule</Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>
    </Tabs>
  );
});
