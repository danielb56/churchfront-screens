#!/usr/bin/env python3
"""Makes Resources/Bibles/BSB.json and WEB.json, in the layout KJV.json uses, from the publishers' own files.

Both texts are dedicated to the public domain by their publishers:
  Berean Standard Bible   https://bereanbible.com/bsb.txt
  World English Bible     https://ebible.org/Scriptures/engwebp_vpl.zip  (engwebp_vpl.txt inside)

Usage: python3 Tools/fork/make_bibles.py <folder holding bsb.txt and engwebp_vpl.txt>

A chapter is a list of verses in order, so verse 16 is item 16. A verse a translation leaves out (it follows
older manuscripts than the King James Version did) is an empty string, and the app passes over it.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, "Resources", "Bibles")

# The books in the order every file here uses, named as KJV.json names them (the app's short forms rely on these).
with open(os.path.join(OUT, "KJV.json"), encoding="utf-8") as f:
    BOOKS = [b["name"] for b in json.load(f)["books"]]


def tidy(text):
    return re.sub(r"\s+", " ", text.replace(" ", " ")).strip()


def build(rows):
    """rows: (book number from 0, chapter, verse, text) in order. Returns the books list."""
    books = [{"name": n, "chapters": []} for n in BOOKS]
    for b, c, v, text in rows:
        chapters = books[b]["chapters"]
        while len(chapters) < c:
            chapters.append([])
        verses = chapters[c - 1]
        while len(verses) < v:
            verses.append("")
        verses[v - 1] = tidy(text)
    for book in books:
        if not book["chapters"] or any(not ch for ch in book["chapters"]):
            sys.exit("make_bibles: %s is missing a chapter" % book["name"])
    return books


def bsb(path):
    rows, order = [], []
    with open(path, encoding="utf-8-sig") as f:
        for line in f:
            m = re.match(r"^(.+?) (\d+):(\d+)\t(.*)$", line.rstrip("\n"))
            if not m:
                continue                      # the heading lines
            if not order or order[-1] != m.group(1):
                order.append(m.group(1))
            rows.append((len(order) - 1, int(m.group(2)), int(m.group(3)), m.group(4)))
    if len(order) != len(BOOKS):
        sys.exit("make_bibles: bsb.txt has %d books, expected %d" % (len(order), len(BOOKS)))
    return {"translation": "Berean Standard Bible", "abbreviation": "BSB", "publicDomain": True,
            "source": "bereanbible.com (bsb.txt)", "books": build(rows)}


def web(path):
    rows, order = [], []
    with open(path, encoding="utf-8-sig") as f:
        for line in f:
            m = re.match(r"^(\S+) (\d+):(\d+) ?(.*)$", line.rstrip("\n"))
            if not m:
                continue
            if not order or order[-1] != m.group(1):
                order.append(m.group(1))
            rows.append((len(order) - 1, int(m.group(2)), int(m.group(3)), m.group(4)))
    if len(order) != len(BOOKS):
        sys.exit("make_bibles: engwebp_vpl.txt has %d books, expected %d" % (len(order), len(BOOKS)))
    return {"translation": "World English Bible", "abbreviation": "WEB", "publicDomain": True,
            "source": "ebible.org (engwebp_vpl.txt)", "books": build(rows)}


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    folder = sys.argv[1]
    for name, bible in (("BSB", bsb(os.path.join(folder, "bsb.txt"))), ("WEB", web(os.path.join(folder, "engwebp_vpl.txt")))):
        with open(os.path.join(OUT, name + ".json"), "w", encoding="utf-8") as f:
            json.dump(bible, f, ensure_ascii=False, separators=(",", ":"))
        verses = sum(1 for b in bible["books"] for ch in b["chapters"] for v in ch if v)
        print("%s: %d books, %d verses with words" % (name, len(bible["books"]), verses))


if __name__ == "__main__":
    main()
