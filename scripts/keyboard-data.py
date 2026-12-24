#!/usr/bin/env python3
"""Builds the iOS keyboard's data files in CaptyloMobile/Keyboard/Data (needs the network):

  lexicon.bin  Polish and English words with how common they are, for autocorrect.
               Frequencies: wordfreq 3.1.1 (data CC BY-SA 4.0). The spelling dictionaries
               (sjp.pl, SCOWL; from LibreOffice) only decide which words are real.
  emoji.txt    Emoji 15.0 (iOS 16.4+) by group, without skin tones.

  uv run --with wordfreq==3.1.1 --with chunspell==2.0.5 scripts/keyboard-data.py

lexicon.bin, little endian: "CLX1", count (u32), count offsets (u32, from the file's start),
then records sorted by key: key length (u8), key, word length (u8, 0 = same as the key), word
(UTF-8), Polish and English frequency (u8 each, Zipf * 20, 0 = not a word of that language).
The key is the word as typed without Polish letters: lowercase, "ż" -> "z", no apostrophe.
"""
import re
import struct
import tempfile
import urllib.request
from pathlib import Path

import wordfreq
from hunspell import Hunspell  # chunspell

OUT = Path(__file__).resolve().parent.parent / "CaptyloMobile/Keyboard/Data"
DICTIONARIES = "https://raw.githubusercontent.com/LibreOffice/dictionaries/master"
EMOJI = "https://unicode.org/Public/emoji/15.0/emoji-test.txt"
FOLD = str.maketrans("ąćęłńóśźż", "acelnoszz", "'")
WORD = {"pl": re.compile(r"[a-ząćęłńóśźż]+"), "en": re.compile(r"[a-z]+(?:'[a-z]+)?")}
# Real in the spelling dictionaries, but as single letters they only disturb.
LETTERS = {"pl": set("aiouwz"), "en": set("ai")}
# Unknown to the dictionaries but this common: slang and names people do write.
SLANG = 3.6
# Common mistakes that would pass as slang.
MISTAKES = {"poprostu", "alot", "https", "und", "napewno"}

SLANG_WORDS = set()


def fold(word):
    return word.lower().translate(FOLD)


def spellers(folder):
    result = {}
    for language, names in {"pl": ["pl_PL/pl_PL"], "en": ["en/en_US", "en/en_GB"]}.items():
        for name in names:
            for kind in ("aff", "dic"):
                urllib.request.urlretrieve(f"{DICTIONARIES}/{name}.{kind}", f"{folder}/{Path(name).name}.{kind}")
            base = f"{folder}/{Path(name).name}"
            result.setdefault(language, []).append(Hunspell(Path(base).name, hunspell_data_dir=folder))
    return result


def spelled(word, dictionaries):
    """The word with its proper capitals, or None when no dictionary knows it."""
    for form in (word, word[:1].upper() + word[1:], word.upper()):
        if any(d.spell(form) for d in dictionaries):
            return form
    return None


def words(language, dictionaries):
    known, unknown = {}, {}
    for word in wordfreq.get_frequency_dict(language, "best"):
        if not WORD[language].fullmatch(word) or len(word) > 24:
            continue
        if len(word) == 1 and word not in LETTERS[language]:
            continue
        zipf = wordfreq.zipf_frequency(word, language)
        form = "I" if (language, word) == ("en", "i") else spelled(word, dictionaries)
        if form:
            known[form] = zipf
        elif zipf >= SLANG and len(word) > 2 and word not in MISTAKES:
            unknown[word] = zipf
    best = {}
    for word, zipf in known.items():
        best[fold(word)] = max(best.get(fold(word), 0), zipf)
    # "wiecej" is common only because people skip the Polish letters: not a word.
    slang = {w: z for w, z in unknown.items() if fold(w) not in best}
    print(language, len(known), "words", len(slang), "slang", sorted(slang, key=slang.get)[-25:])
    if language == "pl":
        SLANG_WORDS.update(slang)
    return known | slang


def lexicon():
    with tempfile.TemporaryDirectory() as folder:
        by_language = {l: words(l, d) for l, d in spellers(folder).items()}
    # "with" is common in Polish texts, but it is an English word.
    for word in [w for w, z in by_language["pl"].items() if w in by_language["en"] and w in SLANG_WORDS]:
        del by_language["pl"][word]
    entries = {}
    for column, language in enumerate(("pl", "en")):
        for word, zipf in by_language[language].items():
            entries.setdefault(word, [0, 0])[column] = max(1, min(255, round(zipf * 20)))
    # English slang that is just a Polish word without its letters (or the reverse) stays out
    # through the frequency comparison in the app, not here.
    records = sorted((fold(w).encode(), w.encode(), f) for w, f in entries.items())
    offsets, body, start = [], bytearray(), 8 + 4 * len(records)
    for key, word, (pl, en) in records:
        offsets.append(start + len(body))
        text = b"" if word == key else word
        body += bytes([len(key)]) + key + bytes([len(text)]) + text + bytes([pl, en])
    data = b"CLX1" + struct.pack(f"<I{len(records)}I", len(records), *offsets) + body
    (OUT / "lexicon.bin").write_bytes(data)
    print("lexicon.bin", len(records), "words", len(data) // 1024, "KB")


def emoji():
    groups, name = {}, None
    for line in urllib.request.urlopen(EMOJI).read().decode().splitlines():
        if line.startswith("# group:"):
            name = line.split(":")[1].strip()
        elif "; fully-qualified" in line and name != "Component":
            points = line.split(";")[0].split()
            if not any("1F3FB" <= p <= "1F3FF" and len(p) == 5 for p in points):
                groups.setdefault(name, []).append("".join(chr(int(p, 16)) for p in points))
    (OUT / "emoji.txt").write_text("\n".join(" ".join(g) for g in groups.values()) + "\n", encoding="utf-8")
    print("emoji.txt", {n: len(g) for n, g in groups.items()})


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    lexicon()
    emoji()
