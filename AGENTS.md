# Irisin

APT package manager for custom-firmware iOS 15+ (`wiki.qaq.irisin`, default branch `main-4.0`).

## Build & Verify

- `make check` — static checks (entitlements, dependencies, UI tokens, diffable lists, floor, wording, localization, manual).
- `make harness` — macOS SwiftPM tests (`IrisinKit`, `AptRepository`, `IrisinWeb`).
- `make test` — `IrisinUnitTest` on a booted iOS simulator (`SIMULATOR=<udid>`).
- `make deb-all` — roothide and rootless Debian packages.
- `make framework` — `IrisinKit.xcframework`, Irisin inside another iOS app (`Documentation/IrisinKit.md`). `IrisinKitTest` runs in `IrisinKitExampleApp`.
- Always pass `DERIVED_DATA=~/Library/Caches/<name>`, never under `/tmp`.

## Non-Checkable Notes

- Never register Irisin's own bundle during a transaction (LaunchServices can kill the running app mid-update).
- Changing a user-facing string updates the English key, `zh-Hans` (reference locale), all locales (`Scripts/localize.py`), and manual quotes together. Run `Scripts/prune-xcstrings.py` with Xcode closed.
- `Irisin/` and `IrisinShared/` compile into the app and into `IrisinKit`. What differs is behind `HostEnvironment`, `HostActions` and `HostInterface`, one file of the same name for each (`IrisinFramework/Host/`): ask those for a directory, a bundle, a system action or `isEmbedded`, never `Bundle.main` or the daemon.
- Fixes to LaunchServices/launchd belong in `owngoal-dev/icli`; never copy GPL apt/dpkg code or tests.

## PR Review & Hygiene

- Every PR must include `## AI assistance` and `## Self Agent Review Report` covering Stage 1 (Requirement), Stage 2 (Implementation approach), and Stage 3 (Code & Verification), enforced by `.github/workflows/pr-hygiene.yml` (see `.github/pull_request_template.md`).
- `.github/workflows/pr-review.yml` runs an automated three-stage advisory review (`requirement → approach → code`) following `.github/prompts/auto-code-review.md` and manages `auto-code-review:*` verdict labels.
