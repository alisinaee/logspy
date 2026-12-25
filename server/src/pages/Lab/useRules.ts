import { useEffect, useState } from 'react';
import { findRule } from './secrets-model';
import type { CustomSample } from './types';

export interface Rule {
  list: 'patterns' | 'headers' | 'keys';
  name: string;
}

export interface Runs {
  scenario: (id: string, settings: I.RemoteSettingsData) => unknown;
  custom: (sample: CustomSample, settings: I.RemoteSettingsData) => unknown;
}

/**
 * For each `scenario/id`, the rule that hides it or `null`; missing while it
 * is being looked for. One secret per tick, so the page stays responsive.
 */
export const useRules = (
  secrets: Array<{ scenario: string; id: string }>,
  effective: I.RemoteSettingsData,
  custom: CustomSample,
  runs: Runs,
) => {
  const ids = secrets.map((s) => `${s.scenario}/${s.id}`).join(' ');
  const key = JSON.stringify([ids, effective, custom]);
  const [state, setState] = useState<{
    key: string;
    runs: Runs;
    found: Record<string, Rule[] | null>;
  } | null>(null);

  useEffect(() => {
    const left = ids ? ids.split(' ') : [];
    const found: Record<string, Rule[] | null> = {};
    let timer = 0;
    const next = () => {
      const entry = left.shift();
      if (!entry) return;
      const [scenario, id] = entry.split('/');
      const run = (settings: I.RemoteSettingsData) =>
        scenario === 'custom'
          ? runs.custom(custom, settings)
          : runs.scenario(scenario, settings);
      found[entry] = findRule(run, effective, id) as Rule[] | null;
      setState({ key, runs, found: { ...found } });
      timer = window.setTimeout(next, 0);
    };
    timer = window.setTimeout(next, 30);
    return () => window.clearTimeout(timer);
    // `key` stands for the secrets, the settings and the sample.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key, runs]);

  return state?.key === key && state.runs === runs ? state.found : {};
};
