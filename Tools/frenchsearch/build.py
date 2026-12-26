#!/usr/bin/env python3
"""Build the French search index for the artwork catalogue.

A teacher searching in French should find an icon named in English. Two
sources, because the catalogue has two very different halves:

  OpenMoji (4,564 entries) are keyed by Unicode codepoint, so Unicode's own
  CLDR French annotations name them exactly -- "gorille", "à bientôt". This is
  authoritative rather than translated, and covers every one of them.

  The icon sets (Lucide, Tabler, Bootstrap, Phosphor: 14,584 entries) are named
  in English UI vocabulary. Translating 14,584 names would be neither accurate
  nor useful; what a teacher actually types is a few hundred everyday words. So
  those go through a curated lexicon that expands a French query into the
  English terms the index already holds.

Usage: build.py <cldr-annotations-fr.xml> <cldr-annotationsDerived-fr.xml> <lexicon.json>
"""
import json, sys, unicodedata
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
INDEX = ROOT / "Sources/StencilKit/Resources/clipart-index.json"
OUT = ROOT / "Sources/StencilKit/Resources/clipart-fr.json"


def fold(text):
    """Lowercase and strip accents, so `élève` and `eleve` both match."""
    decomposed = unicodedata.normalize("NFD", text.lower())
    return "".join(c for c in decomposed if unicodedata.category(c) != "Mn")


def read_cldr(*paths):
    """codepoint string -> (name, [keywords])."""
    out = {}
    for path in paths:
        for annotation in ET.parse(path).getroot().findall(".//annotation"):
            cp = annotation.get("cp")
            if not cp or not annotation.text:
                continue
            name, keywords = out.get(cp, (None, []))
            if annotation.get("type") == "tts":
                name = annotation.text.strip()
            else:
                keywords = [k.strip() for k in annotation.text.split("|") if k.strip()]
            out[cp] = (name, keywords)
    return out


def emoji_for(identifier):
    """`openmoji/1F468-200D-1F3EB` -> the character sequence it names."""
    codes = identifier.split("/", 1)[1].split("-")
    try:
        return "".join(chr(int(c, 16)) for c in codes)
    except ValueError:
        return None


def main():
    annotations, derived, lexicon_path = sys.argv[1:4]
    cldr = read_cldr(annotations, derived)
    lexicon_raw = json.loads(Path(lexicon_path).read_text())

    index = json.loads(INDEX.read_text())
    terms, named, missing = {}, 0, 0

    for entry in index["entries"]:
        identifier = entry["id"]
        if not identifier.startswith("openmoji/"):
            continue
        character = emoji_for(identifier)
        if character is None:
            continue

        # Try the sequence, then without the variation selectors that OpenMoji
        # includes and CLDR usually does not.
        for candidate in (character, character.replace("️", "")):
            if candidate in cldr:
                name, keywords = cldr[candidate]
                words = {fold(w) for w in ([name] if name else []) + keywords}
                words = {w for w in words if w}
                if words:
                    terms[identifier] = sorted(words)
                    named += 1
                break
        else:
            missing += 1

    # French query word -> English words the index already contains.
    lexicon = {}
    for french, english in lexicon_raw.items():
        key = fold(french)
        if not key:
            continue
        lexicon.setdefault(key, [])
        for word in english:
            word = fold(word)
            if word and word not in lexicon[key]:
                lexicon[key].append(word)

    OUT.write_text(
        json.dumps(
            {"schemaVersion": 1, "terms": terms, "lexicon": lexicon},
            ensure_ascii=False,
            separators=(",", ":"),
        )
        + "\n"
    )
    total = sum(1 for e in index["entries"] if e["id"].startswith("openmoji/"))
    print(f"openmoji named in French: {named} of {total} ({missing} without a CLDR entry)")
    print(f"lexicon entries: {len(lexicon)}")
    print(f"wrote {OUT.relative_to(ROOT)} ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main()
