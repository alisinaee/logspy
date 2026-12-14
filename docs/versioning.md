# Versioning and releases

LOGSPY follows [semantic versioning](https://semver.org) with pre-releases, the way Sentry and Dio do. This page explains the stages, the shared version, the changelog rule and how a release is made.

## Stages

| Version | Meaning |
| ------- | ------- |
| `1.0.0-beta.N` | Public beta. The API can change between betas. Every breaking change is listed in `MIGRATION.md` and the changelog. |
| `1.0.0-rc.N` | Release candidates. Only fixes. |
| `1.0.0` | Stable. No breaking change until `2.0.0`. |

A docs-only fix after a stable release can use a `+1` build suffix, such as `1.0.0+1`. It needs no code change.

During the beta, `flutter pub add logspy` picks the newest beta because no stable version exists. In `pubspec.yaml` write the full version, so that pub accepts the pre-release:

```yaml
logspy: ^1.0.0-beta.1
```

This takes later betas, release candidates and `1.0.0`. It never takes `2.0.0`.

## One version for all packages

`logspy`, `logspy_dio`, `logspy_talker` and `logspy_mcp` always share one version. A release bumps all four, even when one has no change. The add-on packages depend on exactly the same `logspy` version (`logspy: ^<version>`). Use the same version for all of them in your app.

The version is also in code. `packages/logspy/lib/src/core/version.dart` holds `logspyVersion`, which the device sends to the panel in its name, as in `android/14 logspy/1.0.0-beta.1`. The file is written by the tool below. Do not edit it.

## The changelog

Each package has a `CHANGELOG.md`. Put a line under `## Unreleased` in the same pull request as the change, in every package you changed. A release renames that heading to the version and date:

```markdown
# Changelog

## Unreleased

- Added `LogSpy.something`.

## 1.0.0-beta.2 - 2026-12-20

- Added the on-device viewer.
```

A change that breaks existing code gets a **Breaking** label in the changelog and a section in [MIGRATION.md](../MIGRATION.md). In `MIGRATION.md`, an upcoming breaking change goes under an `Unreleased` heading, and the release renames it. See that file for the style.

## `tool/version.dart`

```bash
dart run tool/version.dart check
dart run tool/version.dart set 1.0.0-beta.2
```

`check` fails when any of these disagree:

- the version in the four `pubspec.yaml` files;
- the `logspy: ^<version>` dependency of `logspy_dio` and `logspy_talker`;
- `version.dart`;
- a changelog that has neither a heading for the version nor `## Unreleased`.

It prints `version drift: ...` for each problem and exits with 1. CI runs it on every pull request, so a drift never gets merged.

`set <version>` writes the new version into all four pubspecs, the add-on dependencies and `version.dart`. In each changelog it turns `## Unreleased` into `## <version> - <date>`. If a changelog has no `## Unreleased` and no heading for the version, it adds a heading with the line "Version bump to match the other LOGSPY packages." Read the changelogs afterwards.

The same commands exist as melos scripts: `melos run version:check` and `melos run version:set -- 1.0.0-beta.2`.

## Make a release

1. Make sure CI is green on `main`.
2. Run `dart run tool/version.dart set <version>`, then `dart run tool/version.dart check`.
3. Read the changelogs and `MIGRATION.md`. Commit and merge.
4. Push a tag `v<version>`, for example `v1.0.0-beta.2`.

The tag starts the Release workflow. It:

1. runs `tool/version.dart check`;
2. fails if the tag does not match the `logspy` version (the tag must be `v` plus that version);
3. waits for approval in the `pub.dev` GitHub environment;
4. publishes `logspy` first, then `logspy_dio`, `logspy_talker` and `logspy_mcp`, with `dart pub publish --force`.

Nothing goes out without the owner's approval in that environment.

### Publishing without a stored token

pub.dev trusts the GitHub Actions run itself, through OpenID Connect (OIDC). The workflow has `id-token: write`. No pub.dev token is stored in the repo or in GitHub secrets.

### The first publish of each package is manual

pub.dev can only turn on automated publishing for a package that already exists. So the first upload of each package is done by hand, after the owner agrees:

```bash
cd packages/logspy
dart pub publish
```

Do it for `logspy`, then `logspy_dio`, `logspy_talker` and `logspy_mcp`. Then, on each package's **Admin** page on pub.dev:

1. Turn on **Automated publishing** from GitHub Actions.
2. Set the repository to `alisinaee/logspy`.
3. Set the tag pattern to `v{{version}}`.
4. Set the environment to `pub.dev`.

In GitHub, give the `pub.dev` environment a required reviewer. From then on, a tag is all a release needs.
