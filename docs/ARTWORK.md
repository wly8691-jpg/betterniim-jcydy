# Artwork

19,148 drawings, from five openly licensed collections. All of them ship in the
app and work with no network.

| Set | Drawings | Licence | Source |
| --- | ---: | --- | --- |
| [Lucide](https://lucide.dev) | 1,786 | ISC | community fork of Feather |
| [Tabler Icons](https://tabler.io/icons) | 6,184 | MIT | |
| [Bootstrap Icons](https://icons.getbootstrap.com) | 2,078 | MIT | |
| [Phosphor Icons](https://phosphoricons.com) | 4,536 | MIT | |
| [OpenMoji](https://openmoji.org) | 4,564 | CC BY-SA 4.0 | |

OpenMoji's CC BY-SA 4.0 requires attribution, which is why the app has a
Licences screen rather than burying this in a file nobody opens.

## How it is stored

Two files. `clipart-index.json` holds the metadata; `clipart-paths.bin` is one
blob of SVG path strings, and each entry names a byte range in it. The blob is
memory-mapped, because a browsing session parses a few hundred outlines out of
tens of megabytes and reading the whole thing to get at them would be silly.

Outlines are parsed on first use and cached, up to 2,048, then dropped
wholesale. Cruder than evicting one at a time, and it costs nothing on the path
that matters.

## Topics

The upstream sets each ship their own categories and between them they are
unusable for this: 28% of the catalogue lands in "General", "Maths" and "Math"
are different categories, and there are topics called "Component" and "Cursors".
None of that is wrong — it is organised for the developers who drew the icons.

`Tools/cliparttopics/classify.py` assigns one of seventeen topics to every
drawing from its tags, name and upstream category. The rules live in that file,
so a mis-filed icon is fixed by editing a list rather than by hand-editing
nineteen thousand entries. Rerunning it is idempotent.

## Searching in French

The catalogue is named in English because the sets it draws from are. Its two
halves need different answers.

**OpenMoji** entries are keyed by Unicode codepoint, so Unicode's own
[CLDR](https://cldr.unicode.org) French annotations name them exactly: 3,980 of
the 4,564 get a real French name and keyword set. That is a lookup, not a
translation. The 584 that miss are OpenMoji's private-use extras, which are not
Unicode emoji at all.

**The icon sets** are English UI vocabulary. Translating 14,584 names would be
neither accurate nor useful; what a teacher types is a few hundred everyday
words. A curated lexicon of 1,122 French words expands a query into the English
terms already in the index.

Both sides are accent-folded, so `élève` and `eleve` behave identically.

French search is **off unless the device is French**. Leaving it on everywhere
would quietly change English results: "chat" would start returning cats
alongside the speech bubbles, and "pain" the bread. It is a second language, not
a wider net. Where the two languages share a spelling, the reader decides — in
French the cat wins, in English the speech bubble does.

## What is not clip art

**Borders are geometry**, not drawings. See `BorderRenderer`. A border has to
sit on the edge of a 12 mm tape and a 75 mm badge and look deliberate on both,
and a scaled drawing cannot: stretch a scalloped edge onto a long thin label and
the semicircles become ellipses. There are seventy of them and they cost nothing
in the bundle.

**Shapes** are geometry for the same reason, and their fills are real dot
patterns rather than greys, because a thermal head has no greys.

## Adding a set

Set metadata lives in `clipart-index.json` under `sets`, and the app shows every
entry of it on the Licences screen. A set with no licence, no homepage and no
attribution does not go in.
