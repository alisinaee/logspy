import { useEffect } from 'react';
import clsx from 'clsx';
import {
  ChevronLeft,
  ChevronRight,
  Pause,
  Play,
  SkipBack,
  SkipForward,
  X,
} from 'lucide-react';
import { useTranslation } from 'react-i18next';
import { formatDateTime } from '@/utils/clock';
import type { FlowPlaybackStep } from '@/utils/flow-map.js';

export type ReplaySpeed = 0.5 | 1 | 2 | 4;

const SPEEDS: ReplaySpeed[] = [0.5, 1, 2, 4];

export interface ReplayController {
  steps: FlowPlaybackStep[];
  cursorStep: number | null;
  isPlaying: boolean;
  speed: ReplaySpeed;
  ghostFuture: boolean;
  onStepChange: (nextStep: number | null) => void;
  onTogglePlay: () => void;
  onSpeedChange: (speed: ReplaySpeed) => void;
  onToggleGhost: () => void;
  onInspectStep?: (step: FlowPlaybackStep) => void;
  onExitReplay?: () => void;
}

interface FlowPlaybackBarProps extends ReplayController {
  enableKeyboard?: boolean;
}

const severityDotClass = (step: FlowPlaybackStep) => {
  if (step.severity === 'error') return 'bg-destructive';
  if (step.severity === 'warning') return 'bg-warning';
  if (step.severity === 'ok') return 'bg-success';
  return 'bg-primary';
};

export const FlowPlaybackBar = ({
  steps,
  cursorStep,
  isPlaying,
  speed,
  ghostFuture,
  onStepChange,
  onTogglePlay,
  onSpeedChange,
  onToggleGhost,
  onInspectStep,
  onExitReplay,
  enableKeyboard = true,
}: FlowPlaybackBarProps) => {
  const { t } = useTranslation();
  const total = steps.length;
  const effectiveIndex =
    cursorStep == null
      ? total - 1
      : Math.max(0, Math.min(total - 1, cursorStep));
  const current = total > 0 ? steps[effectiveIndex] : null;
  const pct = total > 1 ? (effectiveIndex / (total - 1)) * 100 : 100;

  useEffect(() => {
    if (!enableKeyboard || total === 0) return;
    const onKeyDown = (event: KeyboardEvent) => {
      const target = event.target as HTMLElement | null;
      const tag = target?.tagName || '';
      if (
        tag === 'INPUT' ||
        tag === 'TEXTAREA' ||
        tag === 'SELECT' ||
        tag === 'BUTTON' ||
        target?.isContentEditable
      ) {
        return;
      }
      if (event.code === 'Space') {
        event.preventDefault();
        onTogglePlay();
      } else if (event.code === 'ArrowLeft') {
        event.preventDefault();
        onStepChange(Math.max(0, effectiveIndex - 1));
      } else if (event.code === 'ArrowRight') {
        event.preventDefault();
        onStepChange(Math.min(total - 1, effectiveIndex + 1));
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [enableKeyboard, total, effectiveIndex, onTogglePlay, onStepChange]);

  if (total === 0) return null;

  const nextSpeed = () => {
    const idx = SPEEDS.indexOf(speed);
    onSpeedChange(SPEEDS[(idx + 1) % SPEEDS.length]);
  };

  return (
    <section
      aria-label={
        t('devtool.flowMap.replayBar', {
          defaultValue: 'Step-by-step replay controls',
        })!
      }
      className="shrink-0 border-b border-border bg-card px-3 py-2"
    >
      <div className="flex flex-col gap-2">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex flex-wrap items-center gap-1">
            <button
              type="button"
              aria-label={t('devtool.flowMap.jumpStart', { defaultValue: 'Jump to first step' })!}
              title="First step"
              onClick={() => onStepChange(0)}
              className="flex h-7 w-7 items-center justify-center rounded-md border border-border/60 bg-background text-foreground hover:bg-accent"
            >
              <SkipBack className="size-3.5" />
            </button>
            <button
              type="button"
              aria-label={t('devtool.flowMap.prevStep', { defaultValue: 'Previous step' })!}
              title="Previous step (←)"
              disabled={effectiveIndex <= 0}
              onClick={() => onStepChange(Math.max(0, effectiveIndex - 1))}
              className="flex h-7 w-7 items-center justify-center rounded-md border border-border/60 bg-background text-foreground hover:bg-accent disabled:opacity-40"
            >
              <ChevronLeft className="size-4" />
            </button>
            <button
              type="button"
              aria-label={
                isPlaying
                  ? t('devtool.flowMap.pause', { defaultValue: 'Pause replay' })!
                  : t('devtool.flowMap.play', { defaultValue: 'Play steps' })!
              }
              title="Play / Pause (Space)"
              onClick={onTogglePlay}
              className="inline-flex h-7 items-center gap-1 rounded-md bg-primary px-2.5 text-xs font-medium text-primary-foreground transition hover:bg-primary-hover"
            >
              {isPlaying ? (
                <Pause className="size-3.5" />
              ) : (
                <Play className="size-3.5" />
              )}
              <span>
                {isPlaying
                  ? t('devtool.flowMap.pauseShort', { defaultValue: 'Pause' })
                  : t('devtool.flowMap.playShort', { defaultValue: 'Play' })}
              </span>
            </button>
            <button
              type="button"
              aria-label={t('devtool.flowMap.nextStep', { defaultValue: 'Next step' })!}
              title="Next step (→)"
              disabled={effectiveIndex >= total - 1}
              onClick={() =>
                onStepChange(Math.min(total - 1, effectiveIndex + 1))
              }
              className="flex h-7 w-7 items-center justify-center rounded-md border border-border/60 bg-background text-foreground hover:bg-accent disabled:opacity-40"
            >
              <ChevronRight className="size-4" />
            </button>
            <button
              type="button"
              aria-label={t('devtool.flowMap.showAll', { defaultValue: 'Show all steps' })!}
              title="Show all steps"
              onClick={() => onStepChange(null)}
              className="flex h-7 w-7 items-center justify-center rounded-md border border-border/60 bg-background text-foreground hover:bg-accent"
            >
              <SkipForward className="size-3.5" />
            </button>
            <button
              type="button"
              title="Playback speed"
              onClick={nextSpeed}
              className="ml-1 h-7 rounded-md border border-border/60 bg-background px-2 font-mono text-xs text-muted-foreground hover:text-foreground"
            >
              {speed}×
            </button>
            <button
              type="button"
              title="Toggle dimmed future steps vs progressive reveal"
              onClick={onToggleGhost}
              className={clsx(
                'h-7 rounded-md border px-2 text-xs font-medium transition',
                ghostFuture
                  ? 'border-primary bg-primary/15 text-foreground'
                  : 'border-border/60 bg-background text-muted-foreground hover:text-foreground',
              )}
            >
              {ghostFuture
                ? t('devtool.flowMap.ghostOn', { defaultValue: 'Ghost future' })
                : t('devtool.flowMap.progressive', {
                    defaultValue: 'Progressive',
                  })}
            </button>
          </div>

          <div className="flex min-w-0 items-center gap-1.5">
            {current && (
              <div className="flex min-w-0 items-center gap-2 rounded-md border border-border/60 bg-background px-2 py-1 text-xs">
                <span
                  className={clsx(
                    'size-2 shrink-0 rounded-full',
                    severityDotClass(current),
                  )}
                  aria-hidden
                />
                <span className="shrink-0 font-mono text-muted-foreground">
                  {cursorStep == null
                    ? `${total}/${total}`
                    : `${effectiveIndex + 1}/${total}`}
                </span>
                {current.time > 0 && (
                  <span className="hidden shrink-0 font-mono text-muted-foreground sm:inline">
                    {formatDateTime(current.time).slice(11)}
                  </span>
                )}
                <span className="max-w-[200px] truncate font-medium text-foreground">
                  {current.label}
                </span>
                {onInspectStep && (
                  <button
                    type="button"
                    onClick={() => onInspectStep(current)}
                    className="shrink-0 rounded border border-border bg-card px-1.5 py-0.5 text-xs font-medium hover:bg-accent"
                  >
                    {t('devtool.flowMap.inspect', { defaultValue: 'Inspect' })}
                  </button>
                )}
              </div>
            )}
            {onExitReplay && (
              <button
                type="button"
                aria-label={t('devtool.flowMap.exitReplay', { defaultValue: 'Exit replay' })!}
                title="Exit replay"
                onClick={onExitReplay}
                className="flex h-7 w-7 shrink-0 items-center justify-center rounded-md border border-border/60 bg-background text-muted-foreground hover:text-foreground"
              >
                <X className="size-3.5" />
              </button>
            )}
          </div>
        </div>

        {/* Clickable step scrubber track */}
        <div className="relative mx-2 h-6 select-none">
          <div
            aria-hidden
            className="absolute inset-x-0 top-1/2 h-1.5 -translate-y-1/2 rounded-full bg-background ring-1 ring-border/50"
          />
          <div
            aria-hidden
            style={{ width: `${pct}%` }}
            className="absolute top-1/2 left-0 h-1.5 -translate-y-1/2 rounded-full bg-primary/60"
          />
          {steps.map((step, index) => {
            const left = total > 1 ? (index / (total - 1)) * 100 : 0;
            const isCur = index === effectiveIndex;
            // Thin out dots for huge sessions so the DOM stays lightweight.
            if (total > 120 && step.kind === 'network' && step.severity === 'ok' && !isCur) {
              return null;
            }
            return (
              <button
                key={`${step.kind}-${step.refId}-${index}`}
                type="button"
                title={`Step ${index + 1}: ${step.label}`}
                aria-label={`Jump to step ${index + 1}: ${step.label}`}
                onClick={() => onStepChange(index)}
                style={{ left: `${left}%` }}
                className={clsx(
                  'absolute top-1/2 flex h-6 w-4 -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded transition outline-none focus-visible:ring-2 focus-visible:ring-ring',
                  isCur ? 'scale-125' : 'opacity-80 hover:opacity-100',
                )}
              >
                {step.kind === 'error' ? (
                  <span className="size-2.5 rounded-full bg-destructive" />
                ) : step.kind === 'network' && step.severity === 'warning' ? (
                  <span className="size-2 rotate-45 bg-warning" />
                ) : step.kind === 'route' ? (
                  <span className="h-3 w-1 rounded-full bg-primary/85" />
                ) : (
                  <span className="size-1.5 rounded-full bg-success" />
                )}
              </button>
            );
          })}
          <div
            aria-hidden
            style={{ left: `${pct}%` }}
            className="pointer-events-none absolute top-0 h-full w-0.5 -translate-x-1/2 bg-foreground"
          />
        </div>
      </div>
    </section>
  );
};
