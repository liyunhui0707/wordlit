"""Run with the local Heart pack's Python and pass its root directory."""
from pathlib import Path
import runpy
import sys

source = Path(__file__).resolve().parents[2] / "Sources/DictionaryApp/Resources/Pronunciation/heart.py"
renderer = runpy.run_path(str(source))
word_phones = renderer["word_phones"]
root = Path(sys.argv[1])
# Kokoro v1 represents the US flap with T. The past-tense syllable must survive.
assert word_phones(root, "necessitated", "", "") == "nəsˈɛsətˌATᵻd"
assert word_phones(root, "read", "ˈɹɛd", "") == "ɹˈɛd"
assert word_phones(root, "microbookishness", "", "")


# Cross the context window in a single sentence and keep the final clause.
from misaki.espeak import EspeakFallback
from types import SimpleNamespace

text = "We tested the blue bridge, " * 16 + "and the final word was silver."
chunks = list(renderer["passage_chunks"](text))
expected, _ = EspeakFallback(british=False)(SimpleNamespace(text=text))
assert len(chunks) > 1 and all(0 < len(chunk) <= 220 for chunk in chunks)
assert "".join(chunks).replace(" ", "") == expected.replace(" ", "")
