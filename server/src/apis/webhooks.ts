import { default as request } from './request';

export type WebhookProvider = 'generic' | 'slack' | 'discord' | 'telegram';
export type WebhookEvent =
  | 'issue.new'
  | 'issue.regressed'
  | 'issue.threshold'
  | 'recording.uploaded';

export interface WebhookConfig {
  id: string;
  name: string;
  enabled: boolean;
  provider: WebhookProvider;
  url: string;
  telegramChatId?: string;
  hasSecret: boolean;
  events: WebhookEvent[];
  projects: string[];
  cooldownSec: number;
  thresholdCount?: number;
  thresholdWindowMin?: number;
  createdAt: number;
  updatedAt: number;
}

export interface WebhookInput {
  name: string;
  enabled: boolean;
  provider: WebhookProvider;
  url: string;
  telegramChatId?: string;
  secret?: string;
  clearSecret?: boolean;
  events: WebhookEvent[];
  projects: string[];
  cooldownSec: number;
  thresholdCount?: number;
  thresholdWindowMin?: number;
}

export interface WebhookDelivery {
  id: string;
  webhookId: string;
  webhookName: string;
  event: string;
  project?: string;
  status: number;
  ok: boolean;
  error?: string;
  durationMs: number;
  time: number;
}

export const getWebhooks = async () =>
  (
    await request.get<
      I.Response<{ webhooks: WebhookConfig[]; editable: boolean }>
    >('/webhooks')
  ).data;

export const getWebhookDeliveries = async () =>
  (
    await request.get<I.Response<{ deliveries: WebhookDelivery[] }>>(
      '/webhooks/deliveries',
    )
  ).data;

export const createWebhook = async (data: WebhookInput) =>
  (await request.post<I.Response<WebhookConfig>>('/webhooks', { data })).data;

export const updateWebhook = async (id: string, data: WebhookInput) =>
  (
    await request.put<I.Response<WebhookConfig>>(
      `/webhooks/${encodeURIComponent(id)}`,
      { data },
    )
  ).data;

export const deleteWebhook = async (id: string) =>
  (
    await request.delete<I.Response<{ deleted: boolean }>>(
      `/webhooks/${encodeURIComponent(id)}`,
    )
  ).data;

export const testWebhook = async (id: string) =>
  (
    await request.post<I.Response<WebhookDelivery>>(
      `/webhooks/${encodeURIComponent(id)}/test`,
    )
  ).data;
