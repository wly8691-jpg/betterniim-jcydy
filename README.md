# BetterNiim

> **Modified copy (2026-12-26).** This fork adds a JCYDY (精臣云打印) template
> importer — `Sources/BetterNiimUI/Models/JcydyTemplate.swift`, a picker entry in
> `Sources/BetterNiimUI/Views/LibraryView.swift`, and an unsigned-IPA CI workflow
> (`.github/workflows/ios-unsigned-ipa.yml`). Installing the unsigned IPA on an
> iPhone: see [docs/INSTALL-IOS.md](docs/INSTALL-IOS.md). Personal, non-commercial
> use only, under the original Source First License 1.1 (see `LICENSE.md`).

A native SwiftUI app for designing and printing labels on NIIMBOT printers,
from iPhone, iPad and Mac.

Built for teachers. Everything in it is free — every stencil, every font, every
feature. There is no in-app purchase, no account, no subscription, and nothing
is held back for a paid tier, because a teacher labelling thirty trays on a
Sunday evening should not be asked for a credit card.

> **Status:** in active development, and printing labels. The protocol layer,
> renderer and print pipeline are verified end to end against a physical B1.
> One of 77 models is `verified`; see [Which printers work](#which-printers-work)
> for what that word is doing.

<p align="center">
  <img src="docs/screenshots/03-templates.png" width="24%" alt="Templates, with live previews">
  <img src="docs/screenshots/32-border-library.png" width="24%" alt="The border library, grouped into families">
  <img src="docs/screenshots/11-artwork.png" width="24%" alt="The artwork catalogue">
  <img src="docs/screenshots/14-supported-printers.png" width="24%" alt="Supported printers and their tiers">
</p>
<p align="center">
  <img src="docs/screenshots/24-inspector-text.png" width="24%" alt="The text inspector, with merge fields">
  <img src="docs/screenshots/15-batch.png" width="24%" alt="Printing a class list">
  <img src="docs/screenshots/10-printer.png" width="24%" alt="The connected printer">
  <img src="docs/screenshots/40-french-library.png" width="24%" alt="The app in French">
</p>
<p align="center"><em>Every screenshot here is taken by the UI tests, on every run.</em></p>

## Why

The vendor app is bad, and it is bad in ways that specifically hurt the people
who use these printers most. It gates templates behind a subscription, it wants
an account before it will print, and its editor is a poor place to lay out
anything more complicated than a single line of text.

BetterNiim is the opposite of all three.

## What it does

- **Design** labels with text, shapes, lines, tables, clipart, photographs,
  barcodes and QR codes, on a canvas measured in millimetres, with alignment
  guides that snap to the label and to everything else on it.
- **Print** to any NIIMBOT printer over Bluetooth, with live progress and
  honest error reporting.
- **Batch** from a class list: lay a name tag out once with `{{name}}` on it,
  paste thirty names, print thirty labels in one run.
- **Stencils** — a library of classroom-ready layouts, and 19,148 drawings in
  seventeen topics, searchable in English and French, all working with no
  network.
- **Borders** — seventy of them, drawn as geometry rather than shipped as
  artwork, so a scalloped edge stays round on a 12 mm tape and on a 75 mm badge.
- **Fonts** — twelve, chosen for the job: Andika's single-storey `a` for a
  class learning to write, OpenDyslexic's weighted letterforms, Atkinson
  Hyperlegible for low vision.
- **Sync** designs across devices through your own iCloud account, or not at
  all. Local-only is a first-class choice, not a degraded one.

## Which printers work

Every model in the registry prints through the same code path. The tier says
how much of that has been proven, not how much of it exists:

| Tier | Meaning |
|---|---|
| **Verified** | Driven against the physical device by this repository's hardware tests. |
| **Community reported** | A user has reported it working. Not exercised here. |
| **Untested** | Implemented from the protocol; never run against the device. |
| **Unrecognised** | Not in the registry. Falls back to a generic profile and still prints. |

```
$ bnctl models --tier verified
MODEL         DPI   HEAD  WIDTH    FAMILY    SUPPORT
B1            203   384   48.0 mm  b1        verified
```

77 models are in the registry. Adding one is a single entry in
[`printer-models.json`](Sources/NiimbotKit/Resources/printer-models.json) — no
Swift required. If you have a printer that is untested and it works, say so in
an issue and it moves a tier.

## Layout

```
Sources/
  NiimbotKit        Byte-level protocol. Foundation only, no I/O, no graphics.
  NiimbotTransport  Core Bluetooth, and an in-process printer simulator.
  LabelKit          The label document, its renderer, barcodes, dithering.
  StencilKit        The template and clipart catalogue.
  BetterNiimUI      SwiftUI views and view models.
Tools/
  bnctl             Command-line harness; how hardware verification is run.
App/                The iOS, iPadOS and macOS app target.
docs/               Protocol notes, testing procedure, contributor guides.
```

| | |
| --- | --- |
| [PROTOCOL.md](docs/PROTOCOL.md) | What the wire actually carries, read off a real B1 |
| [PRINTERS.md](docs/PRINTERS.md) | The registry, its three sources, and what a tier means |
| [BUILDING.md](docs/BUILDING.md) | Building, signing, and the `bnctl` harness |
| [INSTALL-IOS.md](docs/INSTALL-IOS.md) | Installing the unsigned IPA on an iPhone with a free Apple ID |
| [TESTING.md](docs/TESTING.md) | The four layers, and how to qualify a printer |
| [ARTWORK.md](docs/ARTWORK.md) | 19,148 drawings, their licences, and French search |
| [FONTS.md](docs/FONTS.md) | The twelve faces and why each is there |
| [CONTRIBUTING.md](docs/CONTRIBUTING.md) | Start here — printer reports most of all |

The layering is what makes the thing testable: everything below `BetterNiimUI`
runs in a unit test with no simulator, no display and no printer. Give
`PrinterSession` a `SimulatedPrinterTransport` and a whole print job executes
in milliseconds, byte for byte identical to the real one.

## Building

Requires Xcode 26 or newer.

```sh
swift build                      # libraries and bnctl
swift test                       # 500 tests, no simulator, no printer, ~20s
cd App && xcodegen generate      # then open BetterNiim.xcodeproj
```

Nothing needs an Apple Developer account: the simulator and a locally run Mac
build work from a fresh clone. To build for a device, put your Team ID in
`Config/Local.xcconfig` — see [docs/BUILDING.md](docs/BUILDING.md).

There are no third-party dependencies, and `Package.swift` has no
`dependencies` array at all.

## Licence

Source First License 1.1. Free to use, modify and share for any non-commercial
purpose; see [`LICENSE.md`](LICENSE.md) for the terms and
[`NOTICE.md`](NOTICE.md) for attribution.

This is source-available rather than OSI open source: the licence permits
non-commercial use and distribution but not commercial use. If that distinction
matters for what you intend to do, read the licence rather than this paragraph.

BetterNiim is not affiliated with NIIMBOT.
