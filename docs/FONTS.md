# Fonts

Twelve typefaces ship with the app, all under the SIL Open Font License 1.1
except OpenDyslexic, which is under its own OFL-derived licence. The full texts
are in `Sources/LabelKit/Resources/Fonts/`.

Choice here is not decoration. A name tag for a five-year-old wants a font whose
`a` and `g` match what they are taught to write; a label a dyslexic student has
to read wants weighted letterforms that resist flipping. Those are different
fonts, and neither is the system default.

| Family | For | PostScript name |
| --- | --- | --- |
| Andika | Single-storey `a` and `g`, as taught in early literacy | `Andika` |
| Atkinson Hyperlegible | Drawn for low vision; letters stay distinct small | `AtkinsonHyperlegible-Regular` |
| Lexend | Wide spacing, studied for reading fluency | `Lexend-Regular` |
| OpenDyslexic | Weighted bottoms make letters harder to flip | `OpenDyslexic-Regular` |
| Inter | Even and neutral, reads well very small | `Inter-Regular` |
| Archivo SemiBold | Grotesque drawn for signage | `Archivo-SemiBold` |
| Archivo Black | Very heavy; one word across a bin label | `ArchivoBlack-Regular` |
| EB Garamond | Book serif, for library and reading-corner labels | `EBGaramond-Regular` |
| Patrick Hand | Tidy print handwriting | `PatrickHand-Regular` |
| Caveat | Casual handwriting, for name tags | `Caveat-Regular` |
| JetBrains Mono | Fixed width; unmistakable `0` and `O` for asset tags | `JetBrainsMono-Regular` |
| Bebas Neue | Tall condensed caps; long words on narrow tape | `BebasNeue-Regular` |

## The PostScript names matter

The catalogue asks Core Text for a font *by PostScript name*, and a name that
does not resolve falls back to the system face **silently**. For a while this
app advertised twelve bundled typefaces, shipped none of them, and looked for
them in a `Fonts/` subdirectory that SwiftPM's `.process` rule flattens away.
Choosing Atkinson Hyperlegible drew the system font and said nothing.

Two of the names in the table are also not what you would guess:
`Andika-Regular.ttf` reports `Andika`, and `Archivo.ttf` reports
`Archivo-SemiBold`.

So there are tests. They fail if any font marked `isBundled` does not resolve to
the exact name claimed, if two faces lay the same string out to the same width,
or if a design renders identically in two different fonts. Verify a name with:

```sh
python3 -c "
from fontTools.ttLib import TTFont
print(TTFont('Font.ttf')['name'].getDebugName(6))"
```

## Adding one

1. It must be OFL, or something at least as permissive.
2. Put the file in `Sources/LabelKit/Resources/Fonts/` with its licence text.
3. Add the entry to `FontCatalog.catalogue` with the name the file really
   reports, and a `note` saying who it is *for* — the picker shows that line,
   and "a nice sans" helps nobody choose.
4. Run the tests. They will tell you if the name is wrong.
