import { useTranslation } from 'react-i18next';
import { PanelEmpty } from '@/components/panel';
import { useEffect, useMemo, useState } from 'react';
import { PCFrame } from '../BrowserFrame';
import { useSocketMessageStore } from '@/store/socket-message';
import { useShallow } from 'zustand/react/shallow';
import { FileQuestion, RotateCw } from 'lucide-react';
import { Button } from '@/components/ui/button';

// The preview shows how the page looks, so its styles, images and fonts load.
// Nothing in it runs.
const PREVIEW_CSP = [
  "default-src 'none'",
  "style-src 'unsafe-inline' http: https:",
  'img-src data: blob: http: https:',
  'font-src data: http: https:',
].join('; ');

const PREVIEW_STYLE = `
  a {
    pointer-events: none;
  }
  ::-webkit-scrollbar {
    width: 10px;
    height: 10px;
  }
  ::-webkit-scrollbar-thumb {
    background: rgba(255, 255, 255, 0.15);
  }
  ::-webkit-scrollbar-thumb:active {
    background: rgba(255, 255, 255, 0.25);
  }
`;

/** The document for the frame. Its rules come first, before anything loads. */
function previewDocument(html: string) {
  const doc = new DOMParser().parseFromString(html, 'text/html');
  doc
    .querySelectorAll(
      'script, iframe, object, embed, meta[http-equiv="refresh" i], meta[http-equiv="content-security-policy" i]',
    )
    .forEach((node) => node.remove());
  const csp = doc.createElement('meta');
  csp.setAttribute('http-equiv', 'Content-Security-Policy');
  csp.setAttribute('content', PREVIEW_CSP);
  doc.head.prepend(csp);
  const style = doc.createElement('style');
  style.textContent = PREVIEW_STYLE;
  doc.head.append(style);
  return `<!doctype html>${doc.documentElement.outerHTML}`;
}

const PagePanel = () => {
  const [html, refresh] = useSocketMessageStore(
    useShallow((state) => [state.pageMsg.html, state.refresh]),
  );
  const { t } = useTranslation();
  const [loading, setLoading] = useState(false);
  const preview = useMemo(
    () => (html ? previewDocument(html.toString()) : ''),
    [html],
  );

  useEffect(() => {
    if (html) setLoading(false);
  }, [html]);

  return (
    <div className="flex h-full min-h-0 w-full flex-col">
      {!html ? (
        <PanelEmpty
          icon={<FileQuestion />}
          title={t('page.empty', { defaultValue: 'No page snapshot' })}
          action={
            <Button
              variant="outline"
              size="touch"
              className="md:h-9 md:min-h-0 md:text-sm"
              onClick={() => {
                setLoading(true);
                refresh('page');
              }}
            >
              <RotateCw />
              {t('common.refresh')}
            </Button>
          }
        />
      ) : (
        <PCFrame
          loading={loading}
          onRefresh={() => {
            setLoading(true);
            refresh('page');
          }}
        >
          <iframe
            className="client-iframe block border-0"
            title={t('devtool.menu.Page') ?? 'Page'}
            srcDoc={preview}
            width="100%"
            height="100%"
            sandbox="allow-same-origin"
            referrerPolicy="strict-origin-when-cross-origin"
          />
        </PCFrame>
      )}
    </div>
  );
};

export default PagePanel;
