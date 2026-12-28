<!--
Thank you for the pull request. An automated staged review reads this
description, and maintainers decide from it, so clear facts here save rounds.
Remove HTML comments once filled in.
-->

## Summary

<!-- The concrete problem or need, and what this PR changes. Link the issue if there is one. -->

## Verification

<!--
What you ran and what you observed (`make check`, `make harness`, `make test`,
`make deb-all`, `make framework`, or device/simulator runs). For runtime,
packaging, daemon, IrisinKit, or UI changes, state the device/simulator,
iOS/iPadOS/tvOS version, bootstrap flavor (roothide/rootless/embedded), what
you did, and what happened. State plainly what you could not test.
-->

## AI assistance

<!-- Harness and model, e.g. "Claude Code, Claude Opus ..."; "unknown" if your session does not tell you; "None" if no AI was used. -->

## Self Agent Review Report

<!--
Required for every pull request (enforced by the PR hygiene check).
Complete a staged self-review following .github/prompts/auto-code-review.md
before opening or updating the PR.
-->

### Stage 1: Requirement

<!-- Why this change is needed (fix vs addition), whether existing code already covers it, and why the scope is minimal. -->

### Stage 2: Implementation approach

<!-- Why this mechanism addresses the root cause, key invariants/contracts checked (privilege separation, iOS 15/tvOS floor, IrisinKit host boundary, UI/localization rules, packaging invariants), and what device/simulator/UI evidence is attached or still pending. -->

### Stage 3: Code & Verification

<!-- Result of reviewing the full merge-base diff: edge cases, concurrency/main-actor/error-handling checks, tests run, and known limitations or remaining risks. -->

## Screenshots

<!--
Required when the PR changes visible UI (Irisin, IrisinLaunchpad, IrisinKit UI,
PackageDepiction, or WebUI): screenshot (or recording for motion) of each new
or changed screen, before and after when altering existing UI. Delete this
section if there are no UI changes.
-->
