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
import { Slider } from '@/components/ui/slider';
import { FieldDocLink } from './FieldDocLink';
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
  const { tracking } = settings;
  const updateTracking = (change: Partial<I.RemoteSettingsData['tracking']>) =>
    onPatch({ ...settings, tracking: { ...tracking, ...change } });

  return (
    <div className="flex flex-col gap-3">
      <Card className="gap-4 p-4">
        <div className="flex flex-col gap-2">
          <FieldDocLink
            settingKey="tracking.mode"
            error={getErr(errors, errorPrefix, 'tracking.mode')}
          />
          <Select
            value={tracking.mode ?? '__default__'}
            disabled={disabled}
            onValueChange={(val) =>
              updateTracking({
                mode: val === 'always' || val === 'on-demand' ? val : null,
              })
            }
          >
            <SelectTrigger className="w-full data-[size=default]:h-11 sm:w-64">
              <SelectValue>{tracking.mode ?? 'App default'}</SelectValue>
            </SelectTrigger>
            <SelectContent>
              <SelectItem value="__default__">App default</SelectItem>
              <SelectItem value="always">
                always (capture immediately)
              </SelectItem>
              <SelectItem value="on-demand">
                on-demand (wait for tester)
              </SelectItem>
            </SelectContent>
          </Select>
        </div>

        <div className="border-t border-border pt-3">
          <TriStateToggle
            settingKey="tracking.keepLastRun"
            value={tracking.keepLastRun}
            disabled={disabled}
            error={getErr(errors, errorPrefix, 'tracking.keepLastRun')}
            onChange={(keepLastRun) => updateTracking({ keepLastRun })}
          />
        </div>

        <div className="border-t border-border pt-3">
          <TriStateToggle
            settingKey="tracking.remoteControl"
            value={tracking.remoteControl}
            disabled={disabled}
            error={getErr(errors, errorPrefix, 'tracking.remoteControl')}
            onChange={(remoteControl) => updateTracking({ remoteControl })}
          />
        </div>
      </Card>

      <Card className="gap-3 p-4">
        <FieldDocLink
          settingKey="tracking.title"
          htmlFor="tracking-title"
          error={getErr(errors, errorPrefix, 'tracking.title')}
        />
        <Input
          id="tracking-title"
          dir="auto"
          maxLength={MAX_DEVICE_TITLE_LENGTH}
          placeholder="Checkout test phones"
          disabled={disabled}
          value={tracking.title ?? ''}
          onChange={(e) => updateTracking({ title: e.target.value || null })}
          className="h-11 max-w-sm"
        />
      </Card>

      <Card className="gap-3 p-4">
        <FieldDocLink
          settingKey="tracking.timeZone"
          htmlFor="tracking-timezone"
          error={getErr(errors, errorPrefix, 'tracking.timeZone')}
        />
        <div className="flex flex-wrap gap-2">
          <Button
            type="button"
            size="touch"
            variant={tracking.timeZone === null ? 'default' : 'outline'}
            disabled={disabled}
            onClick={() => updateTracking({ timeZone: null })}
          >
            App default
          </Button>
          {TIMEZONE_PRESETS.map((preset) => (
            <Button
              key={preset.value}
              type="button"
              size="touch"
              variant={
                tracking.timeZone === preset.value ? 'default' : 'outline'
              }
              disabled={disabled}
              onClick={() => updateTracking({ timeZone: preset.value })}
            >
              {preset.label}
            </Button>
          ))}
        </div>
        <Input
          id="tracking-timezone"
          placeholder="UTC+03:30"
          disabled={disabled}
          value={tracking.timeZone ?? ''}
          onChange={(e) =>
            updateTracking({ timeZone: e.target.value.trim() || null })
          }
          className="h-11 max-w-60 font-mono"
        />
      </Card>
    </div>
  );
};

export const UiTab = ({
  settings,
  disabled,
  errors,
  errorPrefix,
  onPatch,
}: TabProps) => {
  const { ui } = settings;
  const updateUi = (change: Partial<I.RemoteSettingsData['ui']>) =>
    onPatch({ ...settings, ui: { ...ui, ...change } });
  const updateButton = (
    change: Partial<I.RemoteSettingsData['ui']['button']>,
  ) => updateUi({ button: { ...ui.button, ...change } });

  return (
    <div className="flex flex-col gap-3">
      <Card className="gap-3 p-4">
        <TriStateToggle
          settingKey="ui.showButton"
          value={ui.showButton}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'ui.showButton')}
          onChange={(showButton) => updateUi({ showButton })}
        />
        <TriStateToggle
          settingKey="ui.followAppTheme"
          value={ui.followAppTheme}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'ui.followAppTheme')}
          onChange={(followAppTheme) => updateUi({ followAppTheme })}
        />
        <TriStateToggle
          settingKey="ui.openWithTwoFingerHold"
          value={ui.openWithTwoFingerHold}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'ui.openWithTwoFingerHold')}
          onChange={(openWithTwoFingerHold) =>
            updateUi({ openWithTwoFingerHold })
          }
        />
        <div className="flex flex-col gap-2 border-t border-border pt-3">
          <FieldDocLink
            settingKey="ui.title"
            htmlFor="ui-title-input"
            error={getErr(errors, errorPrefix, 'ui.title')}
          />
          <Input
            id="ui-title-input"
            placeholder="LOGSPY (default)"
            disabled={disabled}
            value={ui.title ?? ''}
            onChange={(e) => updateUi({ title: e.target.value || null })}
            className="h-11 max-w-sm"
          />
        </div>
      </Card>

      <Card className="gap-4 p-4">
        <h2 className="m-0 text-sm font-semibold">Floating Button</h2>

        <div className="flex flex-col gap-2">
          <FieldDocLink
            settingKey="ui.button.label"
            htmlFor="ui-button-label"
            error={getErr(errors, errorPrefix, 'ui.button.label')}
          />
          <Input
            id="ui-button-label"
            placeholder="LS"
            maxLength={6}
            disabled={disabled}
            value={ui.button.label ?? ''}
            onChange={(e) => updateButton({ label: e.target.value || null })}
            className="h-11 max-w-32 font-mono"
          />
        </div>

        <div className="flex flex-col gap-2 border-t border-border pt-3">
          <FieldDocLink
            settingKey="ui.button.size"
            htmlFor="ui-button-size"
            error={getErr(errors, errorPrefix, 'ui.button.size')}
          />
          <div className="flex flex-wrap items-center gap-3">
            <Slider
              min={36}
              max={80}
              step={1}
              disabled={disabled}
              value={[ui.button.size ?? 52]}
              onValueChange={(val) => {
                const n = Array.isArray(val) ? val[0] : val;
                if (typeof n === 'number') updateButton({ size: n });
              }}
              className="min-w-40 flex-1 *:min-h-11"
            />
            <Input
              id="ui-button-size"
              type="number"
              min={36}
              max={80}
              disabled={disabled}
              value={ui.button.size ?? ''}
              placeholder="52"
              onChange={(e) => {
                const raw = e.target.value;
                updateButton({ size: raw === '' ? null : Number(raw) });
              }}
              className="h-11 w-24 font-mono"
            />
            <Button
              type="button"
              variant="ghost"
              size="touch"
              disabled={disabled || ui.button.size === null}
              onClick={() => updateButton({ size: null })}
            >
              Reset
            </Button>
          </div>
        </div>

        <div className="flex flex-col gap-2 border-t border-border pt-3">
          <FieldDocLink
            settingKey="ui.button.idleOpacity"
            htmlFor="ui-button-opacity"
            error={getErr(errors, errorPrefix, 'ui.button.idleOpacity')}
          />
          <div className="flex flex-wrap items-center gap-3">
            <Slider
              min={0.1}
              max={1}
              step={0.05}
              disabled={disabled}
              value={[ui.button.idleOpacity ?? 1]}
              onValueChange={(val) => {
                const n = Array.isArray(val) ? val[0] : val;
                if (typeof n === 'number') {
                  updateButton({ idleOpacity: Number(n.toFixed(2)) });
                }
              }}
              className="min-w-40 flex-1 *:min-h-11"
            />
            <Input
              id="ui-button-opacity"
              type="number"
              min={0.1}
              max={1}
              step={0.05}
              disabled={disabled}
              value={ui.button.idleOpacity ?? ''}
              placeholder="1.0"
              onChange={(e) => {
                const raw = e.target.value;
                updateButton({
                  idleOpacity: raw === '' ? null : Number(raw),
                });
              }}
              className="h-11 w-24 font-mono"
            />
            <Button
              type="button"
              variant="ghost"
              size="touch"
              disabled={disabled || ui.button.idleOpacity === null}
              onClick={() => updateButton({ idleOpacity: null })}
            >
              Reset
            </Button>
          </div>
        </div>

        <div className="flex flex-col gap-2 border-t border-border pt-3">
          <FieldDocLink
            settingKey="ui.button.alignment"
            error={getErr(errors, errorPrefix, 'ui.button.alignment')}
          />
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
            <Button
              type="button"
              size="touch"
              variant={ui.button.alignment === null ? 'default' : 'outline'}
              disabled={disabled}
              className="col-span-2 sm:col-span-3"
              onClick={() => updateButton({ alignment: null })}
            >
              App default
            </Button>
            {(BUTTON_ALIGNMENTS as I.ButtonAlignment[]).map((pos) => (
              <Button
                key={pos}
                type="button"
                size="touch"
                variant={ui.button.alignment === pos ? 'default' : 'outline'}
                disabled={disabled}
                onClick={() => updateButton({ alignment: pos })}
              >
                {ALIGNMENT_LABELS[pos] || pos}
              </Button>
            ))}
          </div>
        </div>
      </Card>

      <Card className="gap-4 p-4">
        <TabsOrderEditor
          tabs={ui.tabs}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'ui.tabs')}
          onChange={(tabs) => updateUi({ tabs })}
        />
      </Card>

      <Card className="gap-4 p-4">
        <HiddenMenuEditor
          hidden={ui.hiddenMenuItems}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'ui.hiddenMenuItems')}
          onChange={(hiddenMenuItems) => updateUi({ hiddenMenuItems })}
        />
      </Card>
    </div>
  );
};

export const ThemeTab = ({
  settings,
  disabled,
  errors,
  errorPrefix,
  onPatch,
}: TabProps) => {
  const { theme, strings } = settings;
  const updateTheme = (change: Partial<I.RemoteSettingsData['theme']>) =>
    onPatch({ ...settings, theme: { ...theme, ...change } });
  const updateStrings = (change: Partial<I.RemoteSettingsData['strings']>) =>
    onPatch({ ...settings, strings: { ...strings, ...change } });

  const colorValue =
    theme.accent && /^#[0-9A-Fa-f]{6}$/.test(theme.accent)
      ? theme.accent
      : '#7c3aed';

  return (
    <div className="flex flex-col gap-3">
      <Card className="gap-4 p-4">
        <div className="flex flex-col gap-2">
          <FieldDocLink
            settingKey="theme.preset"
            error={getErr(errors, errorPrefix, 'theme.preset')}
          />
          <div className="flex flex-wrap gap-2">
            <Button
              type="button"
              size="touch"
              variant={theme.preset === null ? 'default' : 'outline'}
              disabled={disabled}
              onClick={() => updateTheme({ preset: null })}
            >
              App default
            </Button>
            {THEME_PRESETS.map((preset) => (
              <Button
                key={preset}
                type="button"
                size="touch"
                variant={theme.preset === preset ? 'default' : 'outline'}
                disabled={disabled}
                className="capitalize"
                onClick={() =>
                  updateTheme({
                    preset: preset as I.RemoteSettingsData['theme']['preset'],
                  })
                }
              >
                {preset}
              </Button>
            ))}
          </div>
        </div>

        <div className="flex flex-col gap-2 border-t border-border pt-3">
          <FieldDocLink
            settingKey="theme.accent"
            htmlFor="theme-accent-hex"
            error={getErr(errors, errorPrefix, 'theme.accent')}
          />
          <div className="flex flex-wrap items-center gap-2">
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
              className="h-11 max-w-36 font-mono"
            />
            <Button
              type="button"
              variant="outline"
              size="touch"
              disabled={disabled || theme.accent === null}
              onClick={() => updateTheme({ accent: null })}
            >
              Clear
            </Button>
          </div>
        </div>

        <div className="flex flex-col gap-2 border-t border-border pt-3">
          <FieldDocLink
            settingKey="theme.radius"
            htmlFor="theme-radius-input"
            error={getErr(errors, errorPrefix, 'theme.radius')}
          />
          <div className="flex flex-wrap items-center gap-3">
            <Slider
              min={0}
              max={24}
              step={1}
              disabled={disabled}
              value={[theme.radius ?? 8]}
              onValueChange={(val) => {
                const n = Array.isArray(val) ? val[0] : val;
                if (typeof n === 'number') updateTheme({ radius: n });
              }}
              className="min-w-40 flex-1 *:min-h-11"
            />
            <Input
              id="theme-radius-input"
              type="number"
              min={0}
              max={24}
              disabled={disabled}
              value={theme.radius ?? ''}
              placeholder="8"
              onChange={(e) => {
                const raw = e.target.value;
                updateTheme({ radius: raw === '' ? null : Number(raw) });
              }}
              className="h-11 w-24 font-mono"
            />
            <Button
              type="button"
              variant="ghost"
              size="touch"
              disabled={disabled || theme.radius === null}
              onClick={() => updateTheme({ radius: null })}
            >
              Reset
            </Button>
          </div>
        </div>

        <div className="grid grid-cols-1 gap-4 border-t border-border pt-3 sm:grid-cols-2">
          <div className="flex flex-col gap-2">
            <FieldDocLink
              settingKey="theme.fontFamily"
              htmlFor="theme-font-ui"
              error={getErr(errors, errorPrefix, 'theme.fontFamily')}
            />
            <Input
              id="theme-font-ui"
              placeholder="e.g. Inter"
              disabled={disabled}
              value={theme.fontFamily ?? ''}
              onChange={(e) =>
                updateTheme({ fontFamily: e.target.value.trim() || null })
              }
              className="h-11"
            />
          </div>
          <div className="flex flex-col gap-2">
            <FieldDocLink
              settingKey="theme.monoFontFamily"
              htmlFor="theme-font-mono"
              error={getErr(errors, errorPrefix, 'theme.monoFontFamily')}
            />
            <Input
              id="theme-font-mono"
              placeholder="e.g. JetBrainsMono"
              disabled={disabled}
              value={theme.monoFontFamily ?? ''}
              onChange={(e) =>
                updateTheme({ monoFontFamily: e.target.value.trim() || null })
              }
              className="h-11 font-mono"
            />
          </div>
        </div>
      </Card>

      <Card className="gap-4 p-4">
        <ThemeColors
          theme={theme}
          disabled={disabled}
          error={getErr(errors, errorPrefix, 'theme.colors')}
          onChange={(colors) => updateTheme({ colors })}
        />
      </Card>

      <Card className="gap-4 p-4">
        <h2 className="m-0 text-sm font-semibold">Texts and language</h2>

        <div className="flex flex-col gap-2">
          <FieldDocLink
            settingKey="strings.textDirection"
            error={getErr(errors, errorPrefix, 'strings.textDirection')}
          />
          <div className="flex flex-wrap gap-2">
            <Button
              type="button"
              size="touch"
              variant={strings.textDirection === null ? 'default' : 'outline'}
              disabled={disabled}
              onClick={() => updateStrings({ textDirection: null })}
            >
              App default
            </Button>
            {TEXT_DIRECTIONS.map((dir) => (
              <Button
                key={dir}
                type="button"
                size="touch"
                variant={strings.textDirection === dir ? 'default' : 'outline'}
                disabled={disabled}
                className="uppercase"
                onClick={() =>
                  updateStrings({
                    textDirection:
                      dir as I.RemoteSettingsData['strings']['textDirection'],
                  })
                }
              >
                {dir}
              </Button>
            ))}
          </div>
        </div>

        <div className="border-t border-border pt-3">
          <TextsEditor
            key={errorPrefix}
            overrides={strings.overrides}
            disabled={disabled}
            error={getErr(errors, errorPrefix, 'strings.overrides')}
            onChange={(overrides) => updateStrings({ overrides })}
            onPersian={() => updateStrings(applyPersian(strings))}
          />
        </div>

        <div className="border-t border-border pt-3">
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
        </div>
      </Card>
    </div>
  );
};
