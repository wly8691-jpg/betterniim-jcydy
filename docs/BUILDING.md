# Building BetterNiim

## What you need

- macOS 26 or later
- Xcode 26.3, or Xcode 27 for the iOS 27 SDK
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`),
  only if you want the app rather than the libraries

There are no third-party Swift dependencies. `Package.swift` has an empty
`dependencies` array and it is meant to stay that way: everything here — the
barcodes, the SVG parser, the dithering, the borders — is implemented in the
repository and tested against a specification or a decoder rather than trusted.

## The libraries and the harness

```sh
swift build            # five libraries and two executables
swift test             # 500 tests, no simulator, no printer, ~20 seconds
```

That is the whole loop for anything below the UI. `NiimbotTransport` ships an
in-process printer simulator that speaks the real byte protocol, so a full
connect-and-print cycle runs in milliseconds with no hardware.

## The app

```sh
cd App
xcodegen generate
open BetterNiim.xcodeproj
```

`App/BetterNiim.xcodeproj` is generated and gitignored. Edit `App/project.yml`,
never the project file.

## Signing

A fresh clone builds and runs with no Apple Developer account: the app is
ad-hoc signed, which is enough for the simulator and for running the Mac app
locally, including its Bluetooth access.

To build for a device, create `Config/Local.xcconfig` — gitignored — with your
own team:

```
BN_TEAM_ID = ABCDE12345
BN_CODE_SIGN_STYLE = Automatic
BN_CODE_SIGN_IDENTITY = Apple Development
```

Then:

```sh
xcodebuild -project App/BetterNiim.xcodeproj -scheme BetterNiim \
  -destination 'generic/platform=iOS' -allowProvisioningUpdates build
```

`Config/Signing.xcconfig` defines its defaults *above* the `#include?` of the
local file, deliberately: in an xcconfig the last assignment wins, so an include
placed above the defaults is silently undone by them. That bug cost an evening.

## Installing on a device

```sh
xcrun devicectl list devices
xcrun devicectl device install app --device <UDID> path/to/BetterNiim.app
xcrun devicectl device process launch --device <UDID> place.slop.betterniim
```

If `devicectl` reports the device as `available (paired)` but the install fails
with a tunnel error, the Mac cannot reach it over the network — check that
`<device>.coredevice.local` resolves, or plug in a cable.

## The harness

`bnctl` does everything the app does to a printer, from a terminal:

```sh
swift build --product bnctl
codesign -s - -f .build/debug/bnctl     # needed once, for Bluetooth on macOS

.build/debug/bnctl scan
.build/debug/bnctl info --name B1
.build/debug/bnctl probe                 # every raw info response
.build/debug/bnctl render --text "Table 3" --qr https://slop.place --out label.png
.build/debug/bnctl print --name B1 --text "Table 3" --copies 2
.build/debug/bnctl borders --out borders.png
```

The Bluetooth permission needs an `Info.plist` embedded in the binary, which
`Package.swift` does with `-Xlinker -sectcreate`. That is why the ad-hoc
`codesign` step is required: an unsigned binary cannot carry an entitlement.

## Regenerating data

Some resources are generated. The scripts are in `Tools/`:

| Resource | Built by |
| --- | --- |
| `Sources/StencilKit/Resources/clipart-index.json` topics | `Tools/cliparttopics/classify.py` |
| `Sources/StencilKit/Resources/clipart-fr.json` | `Tools/frenchsearch/build.py` |
| `Sources/NiimbotKit/Resources/printer-models.json` | `Tools/registrygen/convert.py` |
