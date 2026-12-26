# Printers

77 models. **One is verified.** Every one of them prints through the same code
path — the tier says how much of that has been checked on real hardware, not how
much of it exists.

| Tier | Meaning | Count |
| --- | --- | ---: |
| `verified` | Run on the physical machine by this project | 1 |
| `communityReported` | Somebody says it works, unverified here | 0 |
| `untested` | Should work. Nobody has said either way. | 76 |

The single verified model is the **B1**. That number is not modesty, it is the
truth, and inflating it would make the tier useless. If your model works, or
does not, say so — see [Verifying a printer](TESTING.md#verifying-a-printer).

## Where the specifications come from

Three sources, and the registry records which field came from which:

- **Printhead pixels, print direction, print task families** — the
  [niimbluelib](https://github.com/MultiMote/niimbluelib) community table.
- **Printable and stock widths, maximum length, default stock size, print
  alignment, density range, calibration support** — NIIMBOT's own published
  device list, a static resource on their CDN describing their hardware. Their
  model codes are the same identifiers the protocol reports, so all 77 entries
  matched exactly.
- **Support tiers** — this project's own, and only ever raised by running the
  printer.

The vendor list corrected two real errors. **D11 and D110** have a 15 mm head
but the vendor caps labels at 12 mm, so the app was offering three millimetres
that would never appear. And printable width is now the conservative of the two
sources everywhere, because a registry that over-promises is worse than one that
under-promises.

One vendor field is deliberately **not** imported. `maxPrintWidth` means the
paper width on most models, something else on the cable printers, and disagrees
with `widthSetEnd` on 21 of their 80. An unexplained number is worse than an
absent one.

## Things that vary more than you would expect

- **Resolution.** 54 models at 203 dpi, 23 at 300.
- **Print alignment.** The head's window is centred on the stock for 61 models,
  flush leading for 9, flush trailing for 7. It is not safe to assume.
- **Stock is wider than the head.** A B1 is sold with 50 mm labels for a 48 mm
  head. See [the printable window](PROTOCOL.md#the-printable-window).
- **The design axis.** The tape printers feed sideways: a D11 design is 30 mm
  long and 12 mm tall, and it is the *height* that has to fit inside the head.
  `PrinterModelInfo.headSpansDesignWidth` carries this.

## Adding a model

Registry entries live in `Sources/NiimbotKit/Resources/printer-models.json`. A
new one needs at minimum its identifier, resolution, printhead width and print
task family, and starts at `untested`. `bnctl info` prints everything the
printer will tell you about itself, and `bnctl probe` prints the raw bytes.

If a model reports an identifier the registry does not know, the app says
"Unrecognised model" and refuses to guess a print family rather than sending
plausible-looking bytes to unknown hardware.
