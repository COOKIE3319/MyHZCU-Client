/// Build metadata surfaced in Settings → 关于 and the Developer Mode overlay.
const appVersion = '0.5.5';
const appBuildNumber = '7';
const appVersionDisplay = '$appVersion+$appBuildNumber';
const appBuildDate = String.fromEnvironment(
  'BUILD_DATE',
  defaultValue: '2026-12-29',
);
