"""Build the optional Kokoro v1 US word index from installed Misaki data."""
import argparse
import json
from pathlib import Path
import re

from misaki.en import Lexicon, TokenContext


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    cmu = Path(__file__).resolve().parents[1] / "Sources/DictionaryApp/Resources/Pronunciation/cmudict.dict"
    lexicon = Lexicon(british=False)
    words = set(lexicon.golds) | set(lexicon.silvers)
    for line in cmu.read_text().splitlines():
        words.add(line.partition(" ")[0].partition("(")[0])
    readings = {}
    context = TokenContext()
    for word in sorted(words):
        if not re.fullmatch("[a-zA-Z]+(?:['-][a-zA-Z]+)*", word):
            continue
        phones, _ = lexicon.get_word(word, "DEFAULT", None, context)
        if phones:
            readings[word] = phones.replace("ɾ", "T").replace("ʔ", "t")
    with args.output.open("x", encoding="utf-8") as output:
        json.dump(readings, output, ensure_ascii=False, separators=(",", ":"))


if __name__ == "__main__":
    main()
