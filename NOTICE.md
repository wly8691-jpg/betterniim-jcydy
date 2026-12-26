# Notices and attribution

BetterNiim is © Solutions Opero Inc. and licensed under the Source First
License 1.1 (see `LICENSE.md`).

BetterNiim is not affiliated with, endorsed by, or connected to NIIMBOT,
Jiangsu Chitu Technology, or any of their subsidiaries. "NIIMBOT" and the names
of individual printer models are trademarks of their respective owners, used
here only to identify the hardware this software talks to.

## Protocol documentation

The NIIMBOT printer protocol is undocumented by the vendor. BetterNiim's
implementation is original Swift, but the protocol facts it is built on —
command bytes, payload layouts, per-model print flows, and the printer model
table in `Sources/NiimbotKit/Resources/printer-models.json` — were established
by these reverse-engineering projects, and this project is indebted to them:

- **[niimbluelib](https://github.com/MultiMote/niimbluelib)** by MultiMote,
  MIT licensed. The most complete public description of the protocol, including
  the per-family print sequences and the model capability table.
- **[niimblue](https://github.com/MultiMote/niimblue)** by MultiMote, the web
  client built on it.
- **[niimprint](https://github.com/AndBondStyle/niimprint)** by AndBondStyle,
  MIT licensed.

`Tools/registrygen/convert.py` is the script that derived the model registry
from niimbluelib's table, kept in the repository so the provenance of every row
is checkable and a future refresh is a re-run rather than a hand merge.

Per-model resolutions, printable widths, default stock sizes, print alignments,
density ranges and calibration support come from NIIMBOT's own published device
list, a static resource on their CDN describing their hardware. Those are
factual specifications of physical products, and the registry records which
field came from which source. See `docs/PRINTERS.md`.

## Unicode CLDR

French names for the emoji half of the artwork catalogue come from the
[Unicode Common Locale Data Repository](https://cldr.unicode.org), used under
the Unicode License. They are Unicode's own annotations rather than a
translation made here. See `docs/ARTWORK.md`.

Where BetterNiim's behaviour differs from those projects, the difference is
documented in `docs/PROTOCOL.md` along with how it was established.

## Bundled fonts

The fonts in `Sources/LabelKit/Resources/Fonts` are redistributed under their
own licences, which travel with them in that directory. See `docs/FONTS.md` for
the list, each font's licence, and its designer.

## Bundled artwork

The clipart catalogue in `Sources/StencilKit/Resources` is assembled from
openly licensed icon sets. Every drawing carries its source and licence in the
catalogue index, and the app shows them under Settings → About → Artwork
licences. See `docs/ARTWORK.md`.

## Apple frameworks

BetterNiim uses Core Bluetooth, Core Graphics, Core Text, Core Image, Vision,
SwiftUI and SwiftData from the platform SDK. No third-party Swift packages are
vendored or fetched; `Package.swift` has no `dependencies` array, which is
deliberate — an app aimed at school devices should have a supply chain a
teacher's IT department can audit in an afternoon.
