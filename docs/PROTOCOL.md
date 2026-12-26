# The NIIMBOT protocol, as observed

Everything here was read off a real printer. Where a claim rests on one machine,
it says so; where it rests on somebody else's notes, it says that too. Nothing
in this file is a guess presented as a fact.

The printer this was written against is a **B1**, serial `H927130065`, firmware
`sw 5.22 / hw 5.10`, protocol version 3.

## Framing

Every packet, in both directions:

```
55 55  CMD  LEN  DATA…  XOR  AA AA
```

- `55 55` and `AA AA` bracket the frame.
- `CMD` is one byte. Requests and responses share the byte space and are *not*
  the same enum: `printStart` is `0x01` outbound and `0x02` inbound. Conflating
  them is a real bug this project shipped and then fixed — see
  `NiimbotPacket.init(request:)` and `init(response:)`.
- `LEN` counts `DATA` only.
- `XOR` is `CMD ^ LEN ^ every data byte`.

Two frames break the rule and are handled separately: the connect handshake
(`0xC1`) is sent with a `0x03` prefix, and the firmware-upgrade frames carry a
CRC-32 instead of the XOR.

## What the B1 actually answers

`bnctl probe` dumps every field. This is the real output, not an example:

```
  density              03
  speed                <no response>
  labelType            01
  language             <no response>
  autoShutdownTime     03
  printerModelID       10 00
  softwareVersion      05 16
  batteryChargeLevel   02
  serialNumber         48 39 32 37 31 33 30 30 36 35   H927130065
  hardwareVersion      05 0a
  bluetoothAddress     27 09 13 39 43 f7
  printMode            <no response>
  area                 00 1a
```

Notes on the awkward ones:

- **`printerModelID` is `10 00`**, big-endian `0x1000` = 4096, which is the B1's
  identifier in NIIMBOT's own published device list. Our registry agrees.
- **`bluetoothAddress` is reported as sent.** Several reference implementations
  reverse these bytes. The B1 sends `27 09 13 39 43 f7`; macOS reports the
  device as `13:27:09:39:43:F7`. Reversal produces neither, so BetterNiim shows
  what the wire carried and says so in the UI.
- **`area` returns 26** on a printer loaded with 50 × 30 stock. It is not the
  label size and its meaning is not established. It is read and not interpreted.
- Several fields simply do not answer. That is normal and not an error.

## What is *not* on the wire

**The label's dimensions.** This matters, because the vendor app appears to know
them. It does not learn them from the printer. The dimensions are written on the
roll's RFID tag, but the firmware keeps them for its own gap calibration and
never sends them; the NIIMBOT app sends the roll's barcode to their server and
is told the answer. The
[community wiki](https://printers.niim.blue/other/label-types/) states it
plainly: *"App fetches label dimensions from the server by label (barcode/serial)
number."*

Confirmed directly. `POST https://print.niimbot.com/api/template/getCloudTemplateByOneCode`
with `{"oneCode":"061625108"}` — the barcode of the roll in the test printer —
returns `{"name":"T50*30-80WHITE","width":50,"height":30,"paperType":1}`.

BetterNiim has no account and no server and says so on its About screen, so it
does not take that route. See `RollSizeMemory` for what it does instead.

## RFID

`rfidInfo` (`0x1A`) on a loaded B1 returns:

```
88 1d c2 24 3c 13 10 80        uuid, 8 bytes
09 "061625108"                 barcode, length-prefixed
10 "PZ1H912309007390"          serial, length-prefixed
00 60                          96 labels on the roll
00 15                          21 used
01                             consumable type: withGaps
```

So the **label type is autodetectable** and BetterNiim reads it. The size is not
there. Some rolls put their dimensions in the barcode (`T50*30`, `D40*12`); this
one does not, and `RFIDInfo.labelSizeMillimetres` reports nil rather than guess.

## Printing

`PrintPlanner` turns a page into an inspectable list of steps rather than a
sequence of side effects, which is what lets the print flow be tested without a
printer. Seven task families exist — `d11V1`, `d110`, `b1`, `b21V1`, `b21L2B`,
`d110mV4`, `h1s` — differing in which of `printStart`, `pageStart`,
`printQuantity`, `setPageSize` are sent and in what order.

Rows are encoded either as a full bitmap row (`0x85`), a run-length indexed row
(`0x83`), or a blank-row skip (`0x84`). Runs are split at 255 because the count
is one byte. A checkpoint is requested every 200 rows.

### The printable window

**Label stock is routinely wider than the head that prints on it.** NIIMBOT sell
50 mm labels for a B1 whose head covers 48 mm, and ship the printer with exactly
that stock. Those two millimetres are paper the printer cannot reach, not an
error in the design, and refusing to print them makes the printer's own default
label unprintable — which BetterNiim did, twice, before this was understood.

The window is centred on the paper path for most models. NIIMBOT publish this
per model: of their eighty devices, 64 print centred, 9 leading, 7 trailing.

Measuring it yourself is worth doing carefully. The first measurement here put a
full-bleed frame 2 mm in from the left and flush right, which reads as a
right-aligned head. It was not: reseating the roll and printing the same label
again centred it. **A roll sitting crooked in the printer and a head offset in
its carriage produce identical evidence, and the roll is far likelier.**

## Vertical alignment

Die-cut stock and the gap sensor do not agree perfectly. On the verified B1 with
50 × 30 stock, the design landed about **0.3 mm** high — measured by printing
`CalibrationLabel`, reading the topmost number on its scale, and trying 0.7,
0.5 and 0.3 in turn. The offset nudges the drawing rather than touching the
firmware's own margin command, whose exact meaning is not established.

## Sources

- Everything above marked as observed: this project, against the hardware named.
- Print task families, command bytes and the model table: the
  [niimbluelib](https://github.com/MultiMote/niimbluelib) community work.
- Per-model resolutions, printable widths, default stock, print alignment and
  density ranges: NIIMBOT's own published device list at
  `oss-print.niimbot.com/public_resources/static_resources/devices.json`.
