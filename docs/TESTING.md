# Testing

500 tests, in four layers. The point of the split is that only the last one
needs a printer.

```sh
swift test                              # everything below the UI, ~20 seconds
swift test --filter NiimbotKitTests     # one layer
Tools/coverage.sh                       # merged line coverage
```

## What is tested and how

**Unit.** The byte protocol, the renderer, the barcode encoders, the SVG parser,
the placeholder resolver, the border geometry. Pure values in, pure values out.

**Integration, against a simulated printer.** `SimulatedPrinter` is not a stub:
it parses the same frames the firmware does, answers with the same command bytes
and payload shapes, and reassembles the bitmap rows back into pages so a test
can assert on what would have been printed. It injects faults on demand —
`reportError`, `silentTo`, `unsupported`, `disconnect`,
`corruptEveryNthResponse` — and fragments its replies at a configurable MTU, so
the reassembly path is exercised the way Bluetooth exercises it.

**UI.** XCUITest against the app, with screenshots attached.

**Hardware.** `bnctl`, against a real printer. Not run in CI.

## Things worth knowing

**Barcodes are verified by decoding them.** Every symbology is rendered and then
read back through Vision's `VNDetectBarcodesRequest`. That is how the Codabar
delimiters were settled — three of the four were mislabelled in the sources
consulted, and the truth was established by encoding candidates and asking a
decoder which letter came back. Code 93 was dropped entirely because it could
not be verified this way.

**Rendering is deterministic**, on purpose, and there is a test for it. Nothing
in the renderer consults the clock, the locale or the display. Even the
hand-drawn border style derives its wobble from a hash of each point's position
rather than from a random number, so a golden-image test means something.

**Tests get their own `UserDefaults` suite** where the thing under test
persists anything. The roll-size memory is real persistence, and one test
teaching it a size must not decide what a neighbouring test sees.

**Look at the output.** Several bugs here compiled, passed a shape assertion and
were still wrong: every arc-containing icon collapsed to bare lines because the
SVG parser mis-read packed arc flags; six of seventy borders drew the wrong
thing. Both were found by rendering a contact sheet and looking at it. There is
a command for each:

```sh
.build/debug/bnctl clipart --contact-sheet
.build/debug/bnctl borders --out borders.png
.build/debug/bnctl templates --render-previews
```

## Coverage

`Tools/coverage.sh` reports the two runs separately, and deliberately so. They
are built for different platforms — one for macOS, one for the iOS simulator —
so their profiles cannot be merged: `llvm-profdata` rejects them with a counter
mismatch, because the same function has a different shape in each binary. A
merged number here would be a number that could not be produced.

It costs little, because each run measures the layer it exercises:

| Target | Lines | Covered | By |
| --- | ---: | ---: | --- |
| StencilKit | 3,324 | 98.3% | package tests |
| NiimbotKit | 1,730 | 97.4% | package tests |
| LabelKit | 4,038 | 95.9% | package tests |
| BetterNiimUI | 12,283 | 62.7% | UI tests |
| NiimbotTransport | 2,098 | 52.1% | package tests |
| **Weighted** | **23,473** | **≈75%** | |

Two of those numbers will not go much higher, and it is worth saying why rather
than chasing them.

`NiimbotTransport` is half CoreBluetooth. Those files cannot be exercised
without a radio, and mocking Apple's framework to raise the number would test
the mock. The parts that can be tested — the packet stream parser, the session,
the simulator itself — are.

`BetterNiimUI` is twelve thousand lines of SwiftUI view bodies. The UI tests
drive the real app through the real views and reach 63% of them; the rest is
branches for states a test cannot easily produce — a printer reporting a jam
mid-run, an iPad split view, a Mac window. The logic worth asserting on has
been pulled out of the views into `Models/` and into functions the package
tests walk case by case, and those sit above 90%.

## Verifying a printer

To move a model from `untested` to `verified`, the following must be done on the
physical machine and reported in the pull request:

1. `bnctl info` — identity, firmware, battery, heartbeat, RFID
2. `bnctl probe` — every raw info response, pasted verbatim
3. A print at the model's default stock size
4. `bnctl print --calibration` — and a note of the measured offsets
5. A print at the widest stock the model takes

Tier `communityReported` exists for "somebody says it works" and is not the same
claim.
