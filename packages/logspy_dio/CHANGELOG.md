# Changelog

## 1.5.3 - 2026-12-31

- Version bump to match the other LOGSPY packages.

## 1.5.2 - 2026-12-30

- Version bump to match the other LOGSPY packages.

## 1.5.1 - 2026-12-27

- Version bump to match the other LOGSPY packages.

## 1.5.0 - 2026-12-27

- Fixed: widened `dio` constraint to `>=5.2.0 <6.0.0` ([#88](https://github.com/alisinaee/logspy/issues/88)).

## 1.4.0 - 2026-12-26

- Version bump to match the other LOGSPY packages.

## 1.3.0 - 2026-12-25

- Version bump to match the other LOGSPY packages.

## 1.2.0 - 2026-12-25

- Updated pub.dev metadata (`homepage`, `documentation`, `description`, `topics`), added screenshots, and expanded the README with badges, a live preview, quick start, and package family links.
- Fixed: parts of secret fields in multipart forms could be recorded in plain text, when the value had several lines or when the app sets a JSON content type ([#6](https://github.com/alisinaee/logspy/issues/6)).
- Added author branding, portfolio, GitHub, and LinkedIn links to the README.

## 1.1.2 - 2026-12-25

- Added integrations and request-claim architecture diagram to the README.

## 1.1.1 - 2026-12-23

- Version bump to match the other LOGSPY packages.

## 1.1.0 - 2026-12-22

- Version bump to match the other LOGSPY packages.

## 1.0.0 - 2026-12-22

- First stable release. No breaking change until `2.0.0`.
- When a retry interceptor sends the same request again, the first attempt is marked as failed instead of staying pending.
- WASM-ready.

## 1.0.0-beta.1

- First public beta. Dio interceptor that shows every request in LOGSPY, read-only.
