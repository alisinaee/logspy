import { useTranslation } from 'react-i18next';
import { Input } from '@/components/ui/input';
import { ChoiceSelect, NumberInput } from './RowControls';
import { SettingGroup, SettingRow } from './SettingRow';
import { KeyValueMapEditor, TriStateToggle } from './ListEditors';
import { HiddenMenuEditor, TabsOrderEditor } from './TabOrderEditor';
import { applyPersian, TextsEditor } from './TextsEditor';
import { ThemeColors } from './ThemeColors';
import {
  BUTTON_ALIGNMENTS,
  MAX_DEVICE_TITLE_LENGTH,
  MAX_STRING_TERMS,
  MAX_STRING_TERM_LENGTH,
  SUPPORTED_TERM_KEYS,
  TEXT_DIRECTIONS,
  THEME_PRESETS,
  TIMEZONE_PRESETS,
} from './settings-model';

interface TabProps {
  settings: I.RemoteSettingsData;
  disabled: boolean;
  errors: Record<string, string>;
  errorPrefix: string;
  onPatch: (next: I.RemoteSettingsData) => void;
}

const getErr = (errors: Record<string, string>, prefix: string, key: string) =>
  errors[`${prefix}${key}`];

const ALIGNMENT_LABELS: Record<string, string> = {
  'right-top': 'Right · Top',
  'right-center': 'Right · Center',
  'right-bottom': 'Right · Bottom',
  'left-top': 'Left · Top',
  'left-center': 'Left · Center',
  'left-bottom': 'Left · Bottom',
};

export const TrackingTab = ({
  settings,
  disabled,
  errors,
  errorPrefix,
  onPatch,
}: TabProps) => {
  const { t } = useTranslation();
  const { tracking } = settings;
  const updateTracking = (change: Partial<I.RemoteSettingsData['tracking']>) =>
    onPatch({ ...settings, tracking: { ...tracking, ...change } });
  const zone = tracking.timeZone;
  const preset = TIMEZONE_PRESETS.some((item) => item.value === zone);

  return (
    <>
      <SettingGroup
        title={t('settings.group.recording', { defaultValue: 'Recording' })}
        keys={[
          'tracking.mode',
          'tracking.keepLastRun',
          'tracking.remoteControl',
        ]}
      >
        <SettingRow
          settingKey="tracking.mode"
          error={getErr(errors, errorPrefix, 'tracking.mode')}
          control={
            <ChoiceSelect
              label="Tracking mode"
              value={tracking.mode}
              options={[
                { value: 'always', label: 'always (capture immediately)' },
                { value: 'on-demand', label: 'on-demand (wait for tester)' },
              ]}
              disabled={disabled}
              onChange={(mode) =>
                updateTracking({
                  mode: mode as I.RemoteSettingsData['tracking']['mode'],
                })
              }
            />
          }
        />
        <TriStateToggle
          settingKey="tracking.keepLastRun"
          value={tracking.keepLastRun}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'tracking.keepLastRun')}
          onChange={(keepLastRun) => updateTracking({ keepLastRun })}
        />
        <TriStateToggle
          settingKey="tracking.remoteControl"
          value={tracking.remoteControl}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'tracking.remoteControl')}
          onChange={(remoteControl) => updateTracking({ remoteControl })}
        />
      </SettingGroup>

      <SettingGroup
        title={t('settings.group.device', { defaultValue: 'Name and clock' })}
        keys={['tracking.title', 'tracking.timeZone']}
      >
        <SettingRow
          settingKey="tracking.title"
          htmlFor="tracking-title"
          error={getErr(errors, errorPrefix, 'tracking.title')}
          control={
            <Input
              id="tracking-title"
              dir="auto"
              maxLength={MAX_DEVICE_TITLE_LENGTH}
              placeholder="Checkout test phones"
              disabled={disabled}
              value={tracking.title ?? ''}
              onChange={(e) =>
                updateTracking({ title: e.target.value || null })
              }
              className="h-11 w-full sm:w-64"
            />
          }
        />
        <SettingRow
          settingKey="tracking.timeZone"
          htmlFor="tracking-timezone"
          error={getErr(errors, errorPrefix, 'tracking.timeZone')}
          control={
            <>
              <ChoiceSelect
                label="Time zone preset"
                value={zone === null ? null : preset ? zone : 'custom'}
                options={[
                  ...TIMEZONE_PRESETS,
                  ...(zone !== null && !preset
                    ? [{ value: 'custom', label: 'Custom' }]
                    : []),
                ]}
                disabled={disabled}
                onChange={(next) => {
                  if (next !== 'custom') updateTracking({ timeZone: next });
                }}
              />
              <Input
                id="tracking-timezone"
                placeholder="UTC+03:30"
                disabled={disabled}
                value={zone ?? ''}
                onChange={(e) =>
                  updateTracking({ timeZone: e.target.value.trim() || null })
                }
                className="h-11 w-36 font-mono"
              />
            </>
          }
        />
      </SettingGroup>
    </>
  );
};

export const UiTab = ({
  settings,
  disabled,
  errors,
  errorPrefix,
  onPatch,
}: TabProps) => {
  const { t } = useTranslation();
  const { ui } = settings;
  const updateUi = (change: Partial<I.RemoteSettingsData['ui']>) =>
    onPatch({ ...settings, ui: { ...ui, ...change } });
  const updateButton = (
    change: Partial<I.RemoteSettingsData['ui']['button']>,
  ) => updateUi({ button: { ...ui.button, ...change } });
  const toggle = (
    key: 'showButton' | 'followAppTheme' | 'openWithTwoFingerHold',
  ) => (
    <TriStateToggle
      settingKey={`ui.${key}`}
      value={ui[key]}
      disabled={disabled}
      error={getErr(errors, errorPrefix, `ui.${key}`)}
      onChange={(next) => updateUi({ [key]: next })}
    />
  );

  return (
    <>
      <SettingGroup
        title={t('settings.group.button', { defaultValue: 'Floating button' })}
        keys={[
          'ui.showButton',
          'ui.button.label',
          'ui.button.size',
          'ui.button.idleOpacity',
          'ui.button.alignment',
        ]}
      >
        {toggle('showButton')}
        <SettingRow
          settingKey="ui.button.label"
          htmlFor="ui-button-label"
          error={getErr(errors, errorPrefix, 'ui.button.label')}
          control={
            <Input
              id="ui-button-label"
              placeholder="LS"
              maxLength={6}
              disabled={disabled}
              value={ui.button.label ?? ''}
              onChange={(e) => updateButton({ label: e.target.value || null })}
              className="h-11 w-24 font-mono"
            />
          }
        />
        <SettingRow
          settingKey="ui.button.size"
          htmlFor="ui-button-size"
          error={getErr(errors, errorPrefix, 'ui.button.size')}
          control={
            <NumberInput
              id="ui-button-size"
              min={36}
              max={80}
              placeholder="52"
              disabled={disabled}
              value={ui.button.size}
              onChange={(size) => updateButton({ size })}
            />
          }
        />
        <SettingRow
          settingKey="ui.button.idleOpacity"
          htmlFor="ui-button-opacity"
          error={getErr(errors, errorPrefix, 'ui.button.idleOpacity')}
          control={
            <NumberInput
              id="ui-button-opacity"
              min={0.1}
              max={1}
              step={0.05}
              placeholder="1.0"
              disabled={disabled}
              value={ui.button.idleOpacity}
              onChange={(idleOpacity) => updateButton({ idleOpacity })}
            />
          }
        />
        <SettingRow
          settingKey="ui.button.alignment"
          error={getErr(errors, errorPrefix, 'ui.button.alignment')}
          control={
            <ChoiceSelect
              label="Button position"
              value={ui.button.alignment}
              options={(BUTTON_ALIGNMENTS as string[]).map((value) => ({
                value,
                label: ALIGNMENT_LABELS[value] || value,
              }))}
              disabled={disabled}
              onChange={(next) =>
                updateButton({ alignment: next as I.ButtonAlignment | null })
              }
            />
          }
        />
      </SettingGroup>

      <SettingGroup
        title={t('settings.group.viewer', {
          defaultValue: 'Viewer and sheet',
        })}
        keys={[
          'ui.title',
          'ui.followAppTheme',
          'ui.openWithTwoFingerHold',
          'ui.tabs',
          'ui.hiddenMenuItems',
        ]}
      >
        <SettingRow
          settingKey="ui.title"
          htmlFor="ui-title-input"
          error={getErr(errors, errorPrefix, 'ui.title')}
          control={
            <Input
              id="ui-title-input"
              placeholder="LOGSPY (default)"
              disabled={disabled}
              value={ui.title ?? ''}
              onChange={(e) => updateUi({ title: e.target.value || null })}
              className="h-11 w-full sm:w-64"
            />
          }
        />
        {toggle('followAppTheme')}
        {toggle('openWithTwoFingerHold')}
        <TabsOrderEditor
          tabs={ui.tabs}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'ui.tabs')}
          onChange={(tabs) => updateUi({ tabs })}
        />
        <HiddenMenuEditor
          hidden={ui.hiddenMenuItems}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'ui.hiddenMenuItems')}
          onChange={(hiddenMenuItems) => updateUi({ hiddenMenuItems })}
        />
      </SettingGroup>
    </>
  );
};

export const ThemeTab = ({
  settings,
  disabled,
  errors,
  errorPrefix,
  onPatch,
}: TabProps) => {
  const { t } = useTranslation();
  const { theme, strings } = settings;
  const updateTheme = (change: Partial<I.RemoteSettingsData['theme']>) =>
    onPatch({ ...settings, theme: { ...theme, ...change } });
  const updateStrings = (change: Partial<I.RemoteSettingsData['strings']>) =>
    onPatch({ ...settings, strings: { ...strings, ...change } });

  const colorValue =
    theme.accent && /^#[0-9A-Fa-f]{6}$/.test(theme.accent)
      ? theme.accent
      : '#7c3aed';

  const font = (
    key: 'fontFamily' | 'monoFontFamily',
    id: string,
    placeholder: string,
  ) => (
    <SettingRow
      settingKey={`theme.${key}`}
      htmlFor={id}
      error={getErr(errors, errorPrefix, `theme.${key}`)}
      control={
        <Input
          id={id}
          placeholder={placeholder}
          disabled={disabled}
          value={theme[key] ?? ''}
          onChange={(e) =>
            updateTheme({ [key]: e.target.value.trim() || null })
          }
          className="h-11 w-full sm:w-56"
        />
      }
    />
  );

  return (
    <>
      <SettingGroup
        title={t('settings.group.look', { defaultValue: 'Look' })}
        keys={[
          'theme.preset',
          'theme.accent',
          'theme.radius',
          'theme.fontFamily',
          'theme.monoFontFamily',
          'theme.colors',
        ]}
      >
        <SettingRow
          settingKey="theme.preset"
          error={getErr(errors, errorPrefix, 'theme.preset')}
          control={
            <ChoiceSelect
              label="Theme preset"
              value={theme.preset}
              options={(THEME_PRESETS as string[]).map((value) => ({
                value,
                label: value[0].toUpperCase() + value.slice(1),
              }))}
              disabled={disabled}
              onChange={(preset) =>
                updateTheme({
                  preset: preset as I.RemoteSettingsData['theme']['preset'],
                })
              }
            />
          }
        />
        <SettingRow
          settingKey="theme.accent"
          htmlFor="theme-accent-hex"
          error={getErr(errors, errorPrefix, 'theme.accent')}
          control={
            <>
              <input
                type="color"
                aria-label="Pick brand accent color"
                disabled={disabled}
                value={colorValue}
                onChange={(e) =>
                  updateTheme({ accent: e.target.value.toUpperCase() })
                }
                className="h-11 w-14 cursor-pointer rounded-lg border border-input bg-transparent p-1 disabled:opacity-50"
              />
              <Input
                id="theme-accent-hex"
                placeholder="#7C3AED"
                disabled={disabled}
                value={theme.accent ?? ''}
                onChange={(e) =>
                  updateTheme({ accent: e.target.value.trim() || null })
                }
                className="h-11 w-32 font-mono"
              />
            </>
          }
        />
        <SettingRow
          settingKey="theme.radius"
          htmlFor="theme-radius-input"
          error={getErr(errors, errorPrefix, 'theme.radius')}
          control={
            <NumberInput
              id="theme-radius-input"
              min={0}
              max={24}
              placeholder="8"
              disabled={disabled}
              value={theme.radius}
              onChange={(radius) => updateTheme({ radius })}
            />
          }
        />
        {font('fontFamily', 'theme-font-ui', 'e.g. Inter')}
        {font('monoFontFamily', 'theme-font-mono', 'e.g. JetBrainsMono')}
        <ThemeColors
          theme={theme}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'theme.colors')}
          onChange={(colors) => updateTheme({ colors })}
        />
      </SettingGroup>

      <SettingGroup
        title={t('settings.group.texts', {
          defaultValue: 'Texts and language',
        })}
        keys={['strings.textDirection', 'strings.overrides', 'strings.terms']}
      >
        <SettingRow
          settingKey="strings.textDirection"
          error={getErr(errors, errorPrefix, 'strings.textDirection')}
          control={
            <ChoiceSelect
              label="Text direction"
              value={strings.textDirection}
              options={(TEXT_DIRECTIONS as string[]).map((value) => ({
                value,
                label: value.toUpperCase(),
              }))}
              disabled={disabled}
              onChange={(next) =>
                updateStrings({
                  textDirection:
                    next as I.RemoteSettingsData['strings']['textDirection'],
                })
              }
            />
          }
        />
        <TextsEditor
          key={errorPrefix}
          overrides={strings.overrides}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'strings.overrides')}
          onChange={(overrides) => updateStrings({ overrides })}
          onPersian={() => updateStrings(applyPersian(strings))}
        />
        <KeyValueMapEditor
          settingKey="strings.terms"
          values={strings.terms}
          supportedKeys={SUPPORTED_TERM_KEYS}
          maxItems={MAX_STRING_TERMS}
          maxValueLength={MAX_STRING_TERM_LENGTH}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'strings.terms')}
          onChange={(terms) => updateStrings({ terms })}
        />
      </SettingGroup>
    </>
  );
};
