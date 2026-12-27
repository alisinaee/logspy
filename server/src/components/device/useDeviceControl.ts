import { useCallback, useEffect, useState } from 'react';
import { useTranslation } from 'react-i18next';
import {
  DeviceCommandError,
  DeviceReply,
  sendDeviceCommand,
} from '@/utils/device-command';
import type { DeviceTags } from '@/utils/device-tags';
import { message } from '@/utils/message';

/** Resolves with the room secret ('' for none). Rejects if the user cancels. */
export type GetSecret = () => Promise<string>;

export const useCommandError = () => {
  const { t } = useTranslation();
  return useCallback(
    (error: unknown) => {
      if (!(error instanceof DeviceCommandError)) {
        return String(t('device.error.connect'));
      }
      return error.code === 'failed'
        ? error.message
        : String(t(`device.error.${error.code}`));
    },
    [t],
  );
};

interface Args {
  address: string;
  tags: DeviceTags;
  getSecret: GetSecret;
  forgetSecret?: () => void;
  refresh: () => unknown;
}

/** How long a successful command wins over a device list that lags behind. */
const OPTIMISTIC_MS = 8000;

export const useDeviceControl = ({
  address,
  tags,
  getSecret,
  forgetSecret,
  refresh,
}: Args) => {
  const { t } = useTranslation();
  const errorText = useCommandError();
  const [busy, setBusy] = useState<'tracking' | 'record' | 'action' | ''>('');
  const [trackingNext, setTrackingNext] = useState<boolean>();
  const [recordingNext, setRecordingNext] = useState<number | null>();

  const isRecording = tags.recordingSince !== null;
  useEffect(() => {
    if (busy) return;
    if (trackingNext === tags.tracking) setTrackingNext(undefined);
    if (
      recordingNext !== undefined &&
      (recordingNext !== null) === isRecording
    ) {
      setRecordingNext(undefined);
    }
  }, [busy, isRecording, recordingNext, tags.tracking, trackingNext]);
  useEffect(() => {
    if (busy) return;
    const timer = window.setTimeout(() => {
      setTrackingNext(undefined);
      setRecordingNext(undefined);
    }, OPTIMISTIC_MS);
    return () => window.clearTimeout(timer);
  }, [busy, trackingNext, recordingNext]);

  /** Runs one command. Returns the reply, or nothing if the user cancelled. */
  const command = async (
    kind: 'tracking' | 'record' | 'action',
    text: string,
  ): Promise<DeviceReply | undefined> => {
    let secret: string;
    try {
      secret = await getSecret();
    } catch (e) {
      return undefined;
    }
    setBusy(kind);
    try {
      const reply = await sendDeviceCommand(address, text, secret);
      await refresh();
      // The new tags can arrive just after the reply.
      window.setTimeout(refresh, 700);
      return reply;
    } catch (error) {
      if (error instanceof DeviceCommandError && error.code === 'connect') {
        forgetSecret?.();
      }
      throw error;
    } finally {
      setBusy('');
    }
  };

  const fail = (key: string, error: unknown) => {
    message.error(
      String(t(key, { id: address.slice(0, 4), error: errorText(error) })),
    );
  };

  const setTracking = async (on: boolean) => {
    if (busy) return;
    setTrackingNext(on);
    try {
      const reply = await command('tracking', `/tracking ${on ? 'on' : 'off'}`);
      if (!reply) setTrackingNext(undefined);
      // "on, but the app has paused capture" needs to be read.
      else if (on && /paused/i.test(reply.text)) message.info(reply.text);
    } catch (error) {
      setTrackingNext(undefined);
      fail(
        on ? 'device.tracking-on-failed' : 'device.tracking-off-failed',
        error,
      );
    }
  };

  const startRecording = async () => {
    if (busy) return;
    try {
      if (await command('record', '/record start')) {
        setRecordingNext(Date.now());
        setTrackingNext(true);
      }
    } catch (error) {
      fail('device.record-start-failed', error);
    }
  };

  const cancelRecording = async () => {
    if (busy) return;
    try {
      if (await command('record', '/record cancel')) {
        setRecordingNext(null);
        message.info(String(t('device.record-cancelled')));
      }
    } catch (error) {
      fail('device.record-cancel-failed', error);
    }
  };

  /** Throws on failure so the dialog can keep the note and show why. */
  const saveRecording = async (note: string) => {
    const reply = await command(
      'record',
      `/record save ${note.replace(/\s+/g, ' ').trim()}`,
    );
    if (reply) setRecordingNext(null);
    return reply;
  };

  const runAction = async (name: string) => {
    if (busy) return;
    try {
      const reply = await command('action', `/run ${name}`);
      if (reply) message.success(reply.text);
    } catch (error) {
      message.error(errorText(error));
    }
  };

  const takeScreenshot = async (): Promise<string | undefined> => {
    if (busy) return undefined;
    try {
      const reply = await command('action', '/screenshot');
      if (!reply) return undefined;
      if (reply.text.startsWith('data:image/')) return reply.text;
      message.error(reply.text);
      return undefined;
    } catch (error) {
      message.error(errorText(error));
      return undefined;
    }
  };

  const sendSlash = async (text: string): Promise<string | undefined> => {
    if (busy) return undefined;
    try {
      const reply = await command('action', text);
      if (!reply) return undefined;
      return reply.text;
    } catch (error) {
      message.error(errorText(error));
      return undefined;
    }
  };

  return {
    address,
    busy,
    tracking: trackingNext ?? tags.tracking,
    recordingSince:
      recordingNext === undefined
        ? tags.recordingSince
        : recordingNext === null
        ? null
        : tags.recordingSince ?? recordingNext,
    setTracking,
    startRecording,
    cancelRecording,
    saveRecording,
    runAction,
    takeScreenshot,
    sendSlash,
  };
};

export type DeviceControl = ReturnType<typeof useDeviceControl>;
