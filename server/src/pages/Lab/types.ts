export interface SimItem {
  kind: string;
  title: string;
  state: 'sent' | 'dropped';
  reason?: string;
  cut?: string;
  count: number;
  bytesBefore: number;
  bytesAfter: number;
  raw: string;
  sent: string;
  curl?: string;
}

export interface SimResult {
  id: string;
  title: string;
  category: string;
  description: string;
  items: SimItem[];
  sent: number;
  dropped: number;
  cut: number;
  bytesBefore: number;
  bytesAfter: number;
  redactions: number;
  secrets: Array<{
    id: string;
    label: string;
    status: 'hidden' | 'visible' | 'not sent';
  }>;
  notes: string[];
}

export interface CompareItem {
  id: string;
  title: string;
  changed: boolean;
  draft: SimResult;
  published: SimResult | null;
}

export type ViewMode = 'draft' | 'published';

export const DEFAULT_CUSTOM = {
  category: 'network',
  method: 'POST',
  url: 'https://api.example.com/v1/checkout?token=secret_123',
  headers:
    '{"Authorization": "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJ1MSJ9.sig_demo_value", "x-internal-token": "int_99"}',
  body: '{\n  "card": "4532 0151 1283 0366",\n  "phone": "09121234567",\n  "national_code": "0084575948",\n  "note": "Bearer authentication failed"\n}',
  secrets: '4532 0151 1283 0366\n09121234567\nint_99',
};

export type CustomSample = typeof DEFAULT_CUSTOM;
