# IrisinKit

Irisin as a framework for another iOS app: repositories, downloads,
dependencies, installing and removing, with Irisin's own interface, inside
the app's process and its sandbox. No daemon, no other process, no private
entitlement. iOS 15 and later, arm64.

It installs packages. It never loads one: the app reads which tweaks are
installed and does the rest.

`IrisinKitExampleApp/` is a whole app that does everything below.

## Add it

The `Package.swift` at the root of this repository names the built framework:

```swift
.package(url: "https://github.com/Lakr233/Irisin", from: "5.2.0")
```

Link the product `IrisinKit`. Xcode embeds `IrisinKit.framework` and the
`WCDBSwift.framework` it needs.

| Info.plist key | When |
| --- | --- |
| `NSFaceIDUsageDescription` | To ask for the owner's Face ID, Touch ID or passcode before packages change. Without it Irisin does not ask. |
| `NSAppTransportSecurity` | To use repositories served over plain HTTP. |

## Start and present

```swift
var configuration = IrisinConfiguration(
    documentsDirectory: support.appendingPathComponent("Irisin/Documents"),
    archivesDirectory: caches.appendingPathComponent("Irisin"),
    libraryDirectory: support.appendingPathComponent("Irisin/Library")
)
let session = try await IrisinSession.start(configuration, hooks: hooks)
session.present(from: controller)
```

| Directory | Holds |
| --- | --- |
| `documentsDirectory` | Repositories, the catalogue, settings, logs |
| `archivesDirectory` | Downloaded packages, and downloads under way |
| `libraryDirectory` | Installed packages: their `/` |

Any directory the app can write, none inside another, and nothing else kept
in them. One process has one session (`IrisinSession.current`).

`start` finishes what an interrupted change left undone and records this
device's iOS version as the `firmware` package, so it belongs before anything
that loads tweaks. It also refreshes repositories that are out of date; after
that they are refreshed only while the interface is open. `present` covers the screen; the close button is Irisin's
own. `open(package:from:)` shows the page of a `.deb` file.

## Packages

- `Architecture` is `iphoneos-arm64e-lite` (`IrisinConfiguration.architecture`)
  or `all`. Packages for anything else are not listed. A repository carries
  them in `binary-iphoneos-arm64e-lite`, or in a flat `Packages`.
- `Depends: firmware (>= 16.0)` is compared with this device's iOS.
- Tweaks go to `/usr/lib/TweakInject`. `/Library/MobileSubstrate/DynamicLibraries`
  is a link to it.
- Absolute links are written relative, since iOS moves an app's container.
- Maintainer scripts do not run. The user is told before the install, which
  packages have them, and again after it. Apps are not registered and launch
  daemons are not loaded; both are reported the same way.

## Read what is installed

`session.injection`, and the same as JSON in `libraryDirectory/injection.json`
for a process that does not link the framework:

```json
{
  "version": 1,
  "generation": 2,
  "architecture": "iphoneos-arm64e-lite",
  "directory": "usr/lib/TweakInject",
  "plugins": [
    {
      "library": "Example.dylib",
      "package": "com.example.tweak",
      "packageVersion": "2.0",
      "filter": {
        "bundles": ["com.apple.springboard"],
        "executables": [],
        "classes": [],
        "matchesAny": false,
        "coreFoundationVersion": []
      }
    }
  ]
}
```

- `directory` is relative to the file's own directory.
- `generation` goes up by one when anything else changes, and the file is
  replaced in one step: read it again when the number is new.
- `filter` is the tweak's own property list. It is absent when there is none.
  With `matchesAny` one of the three lists is enough; without it each list
  that is not empty has to match.
- `package` is absent for a library no package owns.

## Hooks

All optional, all on the main actor. An action left nil is not offered in the
interface.

| Hook | Called |
| --- | --- |
| `willBeginTransaction` | Before packages change. Throw to stop it; the error is shown. |
| `didEndTransaction` | After, with what changed, whether it succeeded, and the tweaks as they are now. |
| `reloadHomeScreen` | From the button after tweaks changed, and from Settings. |
| `rebuildIconCache` | From the button after an operation, and from Settings. |
| `restartProcesses` | From the button after tweaks changed, with the executables their filters name. |

## Build and release it

`make framework` builds `build/Framework/IrisinKit.xcframework` and its zip.
CI does the same for every commit.

A Swift package names its binary by checksum, so the zip is published before
the commit that is tagged:

1. The version is on the branch and CI has passed.
2. `Scripts/publish-framework.sh <CI run>` puts that run's zip in the release
   `storage.X.Y.Z` and writes `Package.swift`.
3. Commit `Package.swift`, then tag `vX.Y.Z`. The release workflow refuses a
   tag whose `Package.swift` names another version or another file.
