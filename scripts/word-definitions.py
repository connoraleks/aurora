#!/usr/bin/env python3
"""Writes the dictionary the iPhone reader shows on a word's card: ios/Aurora/Resources/Words.tsv.

    git clone --depth 1 --branch 2026-edition https://github.com/globalwordnet/english-wordnet DIR
    python3 scripts/word-definitions.py DIR

It is Open English WordNet (CC BY 4.0, from Princeton WordNet), cut down to single words and what
they mean, plus the few old-fashioned words in OURS that it leaves out. Its license is src/assets/licenses/LICENSE-Open-English-WordNet.txt, shown under
Settings > About > Acknowledgements. Needs PyYAML.

One line for each word and kind of word, sorted by the bytes of its key, so the app can find one
in the file without reading the rest (ios/Aurora/Domain/WordDefinitions.swift):

    key <tab> word <tab> n, v, a, r (adverb), name, pron, prep or conj <tab> meaning <tab> ...
    key <tab> word <tab> = <tab> the word it is a form of ("wore" is a form of "wear")
"""
import re
import sys
import unicodedata
from pathlib import Path

import yaml

OUT = Path(__file__).resolve().parent.parent / "ios/Aurora/Resources/Words.tsv"
MOST = 6  # meanings kept for one line: the card shows fewer
KINDS = {"n": "n", "v": "v", "a": "a", "s": "a", "r": "r", "e": "name"}
ORDER = {"pron": 0, "prep": 1, "conj": 2, "n": 3, "v": 4, "a": 5, "r": 6, "name": 7, "=": 8}

# WordNet has no pronouns, prepositions or conjunctions. These are the ones a reader of older books
# may stop at, in our own words. They come before WordNet's own ("thou" is also a thousand).
OURS = """
thou|pron|you (one person, as the one doing something)
thee|pron|you (one person, as the one something is done to)
thy|pron|your (belonging to one person)
thine|pron|yours, or your before a vowel (belonging to one person)
ye|pron|you (more than one person)|the, written in an old style
thyself|pron|yourself
whoso|pron|whoever
whomever|pron|any person whom
whomsoever|pron|any person whom
whosoever|pron|any person who
whatsoever|pron|anything that; whatever|at all (after "no" or "any")
naught|pron|nothing
aught|pron|anything at all
unto|prep|to|until
amid|prep|in the middle of; surrounded by|during
amidst|prep|in the middle of; surrounded by|during
amongst|prep|among; in the middle of a group
athwart|prep|across, from one side to the other
betwixt|prep|between
astride|prep|with one leg on each side of
atop|prep|on the top of
ere|prep|before (in time)
sans|prep|without
save|prep|except; other than
versus|prep|against; compared with
via|prep|by way of; by means of
notwithstanding|prep|in spite of
albeit|conj|although; even though
lest|conj|so that something does not happen; for fear that
whereas|conj|while on the other hand; although
whereupon|conj|and right after that
whilst|conj|while
whence|conj|from where; from which
whither|conj|to where; to which
wherefore|conj|why; for which reason
wherein|conj|in which
whereby|conj|by which
inasmuch|conj|because; to the extent that (followed by "as")
insofar|conj|to the extent that (followed by "as")
hath|=|have
hast|=|have
doth|=|do
dost|=|do
saith|=|say
spake|=|speak
"""


def key(word):
    """The same as WordDefinitions.key: lowercase, no accents, a straight apostrophe."""
    plain = unicodedata.normalize("NFD", word.lower().replace("\u2019", "'"))
    return "".join(c for c in plain if unicodedata.category(c) != "Mn")


def tidy(text):
    return re.sub(r"\s+", " ", text).strip().rstrip(";").strip()


def main(folder):
    source = Path(folder) / "src/yaml"
    read = lambda path: yaml.load(path.read_text("utf-8"), Loader=yaml.CSafeLoader) or {}
    meaning = {}
    for path in sorted(source.glob("*.yaml")):
        if path.name.startswith(("entries-", "frames")):
            continue
        name = path.name.startswith("name.")
        for synset, entry in read(path).items():
            meaning[synset] = (tidy(entry["definition"][0]), name)

    lines = {}
    for path in sorted(source.glob("entries-*.yaml")):
        for word, kinds in read(path).items():
            word = str(word)
            if not re.search(r"[^\W\d_]", word) or re.search(r"\s", word):
                continue
            for kind, entry in kinds.items():
                kind = KINDS[kind[0]]
                for sense in entry["sense"]:
                    text, name = meaning[sense["synset"]]
                    found = lines.setdefault((key(word), word, "name" if name else kind), [])
                    if text not in found:
                        found.append(text)
                for form in entry.get("form", []):
                    form = str(form)
                    if re.search(r"\s", form) or key(form) == key(word):
                        continue
                    found = lines.setdefault((key(form), form.lower(), "="), [])
                    if word not in found:
                        found.append(word)

    for ours in OURS.split("\n")[1:-1]:
        word, kind, *texts = ours.split("|")
        lines[(key(word), word, kind)] = texts

    ordered = sorted(lines, key=lambda line: (line[0].encode("utf-8"), ORDER[line[2]], line[1] != line[0], line[1]))
    with OUT.open("w", encoding="utf-8", newline="\n") as out:
        for line in ordered:
            out.write("\t".join([*line, *lines[line][:MOST]]) + "\n")
    print(f"{len(ordered):,} lines, {OUT.stat().st_size / 1e6:.1f} MB: {OUT}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
