"""Run with the local Heart pack's Python and pass its root directory."""
from pathlib import Path
import runpy
import sys

source = Path(__file__).resolve().parents[2] / "Sources/DictionaryApp/Resources/Pronunciation/heart.py"
word_phones = runpy.run_path(str(source))["word_phones"]
root = Path(sys.argv[1])
# Kokoro v1 represents the US flap with T. The past-tense syllable must survive.
assert word_phones(root, "necessitated", "", "") == "nəsˈɛsətˌATᵻd"
assert word_phones(root, "read", "ˈɹɛd", "") == "ɹˈɛd"
assert word_phones(root, "microbookishness", "", "")
