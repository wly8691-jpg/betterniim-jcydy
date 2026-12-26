# Contributing

The most useful thing you can send is a printer report. 76 of the 77 models in
the registry have never been run by anyone here.

## Reporting a printer

Run these against your machine and paste the output into an issue:

```sh
swift build --product bnctl
codesign -s - -f .build/debug/bnctl
.build/debug/bnctl info
.build/debug/bnctl probe
```

Then try a print, and say what came out — including if it came out wrong.
"Prints but everything is 2 mm too far left" is a more useful report than
silence, and it is exactly the kind of thing the alignment offsets exist for.

## Code

- Swift 6 language mode, strict concurrency, no warnings.
- **No third-party dependencies.** `Package.swift` has an empty `dependencies`
  array. Everything here is implemented and tested in the repository rather
  than trusted, and that is a deliberate constraint, not an oversight.
- Tests for anything with an observable behaviour. `swift test` must pass, and
  it needs no simulator and no printer.
- Comments explain *why*, not what. If a line of code is surprising, say what
  made it that way — several comments in this repository name the bug that
  caused them, and they are the useful ones.

## Verify visually as well as by assertion

Several bugs here compiled, passed their assertions and were still wrong.
Whenever you change something that draws, render it and look:

```sh
.build/debug/bnctl borders --out borders.png
.build/debug/bnctl clipart --contact-sheet
.build/debug/bnctl templates --render-previews
```

## Translating

Strings live in `Sources/BetterNiimUI/Resources/Localizable.xcstrings`. French
is complete; another language is welcome.

Two rules learned the hard way. Do not localise things that are not language —
`Text(verbatim:)` for numbers and symbols, and a formatter for anything with a
unit — because a translator opening the file should not find `%lld` and `×` in
it. And a key must survive being turned into a Swift identifier: two keys
differing only in case collide, and reserved words are rejected.

## Artwork and fonts

Anything added must be openly licensed with the licence text included and the
attribution shown on the app's Licences screen. See [ARTWORK.md](ARTWORK.md) and
[FONTS.md](FONTS.md).

## Licence

Source First License 1.1. You can read, build, modify and share the source. You
cannot sell it as a competing product. The licensor is Solutions Opero Inc.

Contributions are accepted under the same terms.
