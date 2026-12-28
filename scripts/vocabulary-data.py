#!/usr/bin/env python3
"""Builds the word forms behind "Bogactwo słów" in Captylo/Vocabulary/Data (needs the network):

  lemmas-pl.txt  Polish word forms with their base form ("robię" -> "robić").
                 SGJP (http://sgjp.pl, BSD 2-clause).
  lemmas-en.txt  English word forms with their base form. LemmInflect 0.2.3 (MIT).

Both keep only forms people use (Zipf frequency from wordfreq 3.1.1 at least MIN_ZIPF; the
frequencies themselves are not in the files) and every form of the words in synonyms-*.txt. It also checks synonyms-*.txt, which are written by
hand: every word there must be a base form in the lemma files, or it could never be counted.

  uv run --python 3.12 --with wordfreq==3.1.1 --with lemminflect==0.2.3 --with "numpy<2" scripts/vocabulary-data.py [sgjp.tab.gz]

Format: UTF-8 lines sorted by their bytes, "form TAB base form TAB f"; the base form is empty when
it equals the form, "f" marks function words ("i", "the"), which are never shown as a top word.
"""
import gzip
import re
import sys
import tempfile
import urllib.request
from pathlib import Path

import lemminflect
import wordfreq

OUT = Path(__file__).resolve().parent.parent / "Captylo/Vocabulary/Data"
SGJP = "https://download.sgjp.pl/morfeusz/20261213/sgjp-20261213.tab.gz"
MIN_ZIPF = {"pl": 1.8, "en": 1.8}
WORD = {"pl": re.compile(r"[a-ząćęłńóśźż]+"), "en": re.compile(r"[a-z]+")}
FUNCTION_TAGS = {"prep", "conj", "comp", "part", "ppron12", "ppron3", "siebie", "num", "interj", "brev", "pred", "frag"}
# Readings that are rarely meant when the same form has another one ("mam" from "mamić").
RARE_TAGS = {"impt", "ger", "pact", "ppas", "brev", "frag", "adja", "pacta"}
# Function words by meaning, whatever their tag: pronouns, auxiliaries, numbers, fillers.
FUNCTION = {
    "pl": """być mieć zostać ten tamten taki który jaki co kto coś ktoś nic nikt to wszystko wszystek każdy żaden sam
        swój mój twój nasz wasz jego jej ich jakiś któryś ów tak jak gdzie kiedy tam tu tutaj już jeszcze tylko też
        także nie się ja ty on my wy pan pani jeden dwa trzy cztery pięć sześć siedem osiem dziewięć dziesięć sto
        tysiąc milion pierwszy drugi trzeci dlaczego skąd dokąd ile tyle siebie sobą wszystkie więc no okej ok aha hej halo stąd dlatego
        tego wtedy""",
    "en": """be have do will would can could shall should may might must a an the this that these those i you he she
        it we they me him her us them my your his its our their mine yours who whom whose which what where when why
        how and or but if than then so as of at by for with about against between into through during before after
        above below to from up down in out on off over under again once here there all any both each few more most
        other some such no nor not only own same too just also one two three four five six seven eight nine ten
        hundred thousand million first second third ok okay yes yeah oh hey hello something anything nothing
        everything someone anyone everyone because every per among although though until unless upon towards toward
        despite cannot etc gonna wanna gotta hi mr mrs dr like according while whether since without within yet
        myself yourself himself herself itself ourselves themselves""",
}
# The base form of common forms with several readings the scoring gets wrong.
FIXED = {
    "pl": {"lat": "rok", "lata": "rok", "latach": "rok", "latami": "rok", "dni": "dzień", "ludzie": "człowiek",
           "ma": "mieć", "miał": "mieć", "myśli": "myśleć", "myślą": "myśleć", "stanowi": "stanowić", "ok": "ok",
           "jaki": "jaki", "jaka": "jaki", "sie": "się"},
    "en": {"left": "leave", "found": "find", "felt": "feel", "saw": "see", "better": "good", "best": "good",
           "does": "do", "people": "people", "data": "data", "thought": "think", "met": "meet"},
}
# Base forms that only steal forms of commoner words ("muszę" from "musza", a fly).
NOT_LEMMAS = {"musza", "miał", "soba", "si", "nasze", "swoje", "twoje", "moje", "wasze", "europ", "jedyne", "wszyscy", "oka"}
CONTRACTIONS = {"don't": "do", "doesn't": "do", "didn't": "do", "can't": "can", "couldn't": "can", "won't": "will",
                "wouldn't": "will", "isn't": "be", "aren't": "be", "wasn't": "be", "weren't": "be", "haven't": "have",
                "hasn't": "have", "hadn't": "have", "shouldn't": "should", "mustn't": "must", "i'm": "i", "it's": "it",
                "let's": "let", "ain't": "be"}


def zipf(word, language):
    return wordfreq.zipf_frequency(word, language)


def parsed(line):
    """"ważny: istotny, kluczowy | doniosły" -> ("ważny", ["istotny", "kluczowy", "doniosły"])"""
    head, alternatives = line.split(": ")
    return head, alternatives.replace(" | ", ", ").split(", ")


def listed(language):
    """Every word of synonyms-*.txt, and the ones with suggestions of their own."""
    heads, words = set(), set()
    for line in (OUT / f"synonyms-{language}.txt").read_text(encoding="utf-8").splitlines():
        head, alternatives = parsed(line)
        heads.add(head)
        words |= {head} | {w.removesuffix(" się") for w in alternatives}
    return heads, words


def polish(path):
    heads, words = listed("pl")
    readings = {}
    header = True
    with gzip.open(path, "rt", encoding="utf-8") as lines:
        for line in lines:
            if header:
                header = not line.startswith("#</COPYRIGHT>")
                continue
            form, lemma, tag = line.rstrip("\n").split("\t")[:3]
            if not WORD["pl"].fullmatch(form):
                continue
            lemma = lemma.split(":")[0]
            parts = tag.split(":")
            if lemma != lemma.lower() or not WORD["pl"].fullmatch(lemma) or "voc" in parts or lemma in NOT_LEMMAS:
                continue
            readings.setdefault(form, {}).setdefault(lemma, set()).add(parts[0])
    result = {}
    for form, lemmas in readings.items():
        if zipf(form, "pl") < MIN_ZIPF["pl"] and not words & set(lemmas):
            continue

        def score(item):
            lemma, tags = item
            value = zipf(lemma, "pl")
            if tags & FUNCTION_TAGS:
                value += 0.5
            if tags <= RARE_TAGS:
                value -= 2
            return value + (1 if lemma == form else 0), lemma

        lemma, tags = max(lemmas.items(), key=score)
        if form in words:
            lemma = form
        result[form] = (lemma, tags <= FUNCTION_TAGS and lemma not in heads)
    return result


def english():
    _, words = listed("en")
    result = {}
    for form in wordfreq.get_frequency_dict("en", "best"):
        if not WORD["en"].fullmatch(form) or zipf(form, "en") < MIN_ZIPF["en"]:
            continue
        if len(form) == 1 and form not in "ai":
            continue
        lemmas = {l for group in lemminflect.getAllLemmas(form).values() for l in group if WORD["en"].fullmatch(l)}
        if not lemmas:
            continue
        # A base form of its own stays, unless it is mostly the past or plural of a commoner word.
        lemma = max(lemmas, key=lambda l: (zipf(l, "en") + (0.6 if l == form else 0), l))
        result[form] = (form if form in words else lemma, False)
    # LemmInflect lists no base form for some words that never change ("plausible").
    for word in words:
        result.setdefault(word, (word, False))
        for forms in lemminflect.getAllInflections(word).values():
            for form in forms:
                if WORD["en"].fullmatch(form):
                    result.setdefault(form, (word, False))
    for form, lemma in CONTRACTIONS.items():
        result[form] = (lemma, True)
    return result


def write(language, forms):
    function = set(FUNCTION[language].split())
    for word in function:
        forms.setdefault(word, (word, True))
    for form, lemma in FIXED[language].items():
        forms[form] = (lemma, False)
    rows = []
    for form, (lemma, is_function) in forms.items():
        mark = "f" if lemma in function or (is_function and language == "pl") else ""
        rows.append((form.encode(), f"{form}\t{'' if lemma == form else lemma}\t{mark}\n".encode()))
    rows.sort()
    data = b"".join(row for _, row in rows)
    (OUT / f"lemmas-{language}.txt").write_bytes(data)
    print(language, len(rows), "forms", len(data) // 1024, "KB")
    return forms, function


def check(language, forms, function):
    bad = 0
    for line in (OUT / f"synonyms-{language}.txt").read_text(encoding="utf-8").splitlines():
        head, alternatives = parsed(line)
        for word in [head] + alternatives:
            key = word.removesuffix(" się")
            lemma, is_function = forms.get(key, (None, False))
            if lemma != key or (word == head and (is_function or key in function)):
                bad += 1
                print(f"  {language} {head}: {word} -> {lemma} {'function' if is_function else ''}")
        if head in alternatives:
            bad += 1
            print(f"  {language} {head}: suggests itself")
        if len(set(alternatives)) < max(3, len(alternatives)):
            bad += 1
            print(f"  {language} {head}: fewer than 3 words, or one of them twice")
    return bad


if __name__ == "__main__":
    path = sys.argv[1] if len(sys.argv) > 1 else urllib.request.urlretrieve(SGJP, tempfile.mkstemp()[1])[0]
    problems = sum(check(l, *write(l, f)) for l, f in (("pl", polish(path)), ("en", english())))
    sys.exit(f"{problems} problems in synonyms-*.txt" if problems else 0)
