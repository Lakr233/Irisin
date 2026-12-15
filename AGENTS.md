# Irisin

APT package manager for custom-firmware iOS 15+ (`wiki.qaq.irisin`, default branch `main-4.0`).

## Build & Verify

- `make check` — static checks (entitlements, dependencies, UI tokens, diffable lists, floor, wording, localization, manual).
- `make harness` — macOS SwiftPM tests (`IrisinKit`, `AptRepository`, `IrisinWeb`).
- `make test` — `IrisinUnitTest` on a booted iOS simulator (`SIMULATOR=<udid>`).
- `make deb-all` — roothide and rootless Debian packages.
- Always pass `DERIVED_DATA=~/Library/Caches/<name>`, never under `/tmp`.

## Non-Checkable Notes

- Never register Irisin's own bundle during a transaction (LaunchServices can kill the running app mid-update).
- Changing a user-facing string updates the English key, `zh-Hans` (reference locale), all locales (`Scripts/localize.py`), and manual quotes together. Run `Scripts/prune-xcstrings.py` with Xcode closed.
- Fixes to LaunchServices/launchd belong in `owngoal-dev/icli`; never copy GPL apt/dpkg code or tests.
