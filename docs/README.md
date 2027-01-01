# LOGSPY documentation

These pages go deeper than the [main README](../README.md). Start with Getting started, then read the pages you need.

![LOGSPY end-to-end architecture: Flutter SDK hooks, redaction, and buffers connect to the self-hosted server, feeding the web panel, CLI, and AI agents](assets/architecture.svg)

- [Features at a glance](features.md): every main feature with a short clip.
- [Getting started](getting-started.md): run a server, add the package, run the app, open the panel.
- [Platforms](platforms.md): what `logspy:setup` changes on each platform and how to do it by hand.
- [Integrations](integrations.md): Dio, http, Talker, Sentry, Crashlytics, routers, and how LOGSPY stays out of their way.
- [Configuration](configuration.md): build flags, `LogSpyConfig`, `LogSpyCapture`, time zones, theme and the runtime API.
- [On-device viewer](viewer.md): the floating button, the sheets and the six viewer tabs.
- [Track, record and act from the panel](remote-control.md): switch tracking on per device, record a bug, run the app's actions.
- [Customize the UI](customization.md): colours, light or dark, texts and languages, the button, tabs and menu items.
- [Admin Panel](admin-panel.md): the pages of the web panel, and how to change what apps capture, hide and show from the server, set up with no settings in code, project overrides, history and the HTTP API.
- [Reports](reports.md): keep errors and failed requests on the server, grouped into issues.
- [LOGSPY Lab](lab.md): see what a device would send before you publish, also in CI.
- [Settings reference](settings-reference.md): every server setting with its limits and merge rule.
- [Recordings](recordings.md): upload logs from the phone, replay them in the panel, what is kept and how it is packed.
- [Command line](cli.md): read, control and wait for devices from a terminal or a script.
- [AI agents](agents.md): set up Claude Code, Codex or Cursor, what they can read, and how to let them control a device.
- [Wire protocol](protocol.md): what the device sends, for people who write another client.
- [Troubleshooting](troubleshooting.md): each problem with the `logspy:doctor` line you will see.
- [Security and privacy](security.md): what leaves the device and how to keep it contained.
- [Versioning and releases](versioning.md): beta, rc, stable, the shared version and how a release is made.

## Articles and posts

- [Article: "It crashed on my phone"](https://dev.to/alisinaee/it-crashed-on-my-phone-debugging-a-flutter-app-you-cant-plug-in-2c9): debugging a Flutter app you can't plug in, with LOGSPY.
- [LinkedIn post about LOGSPY](https://www.linkedin.com/posts/alisinaee_flutter-dart-opensource-activity-7544655782588362752-N85c): a short introduction with pictures, in Persian and English.

See also [MIGRATION.md](../MIGRATION.md) for breaking changes between versions.

## Author

Created and maintained by **Ali Sinaee** — Senior Flutter Developer & AI-agent engineering.

- **Portfolio:** [alisinaee.github.io](https://alisinaee.github.io)
- **GitHub:** [github.com/alisinaee](https://github.com/alisinaee)
- **LinkedIn:** [linkedin.com/in/alisinaee](https://www.linkedin.com/in/alisinaee/)

MIT © 2026-present [Ali Sinaee](https://alisinaee.github.io). See [LICENSE](https://github.com/alisinaee/logspy/blob/main/LICENSE).
