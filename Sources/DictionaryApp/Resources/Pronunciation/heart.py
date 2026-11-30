"""Render a US word or selected reading with the optional local Kokoro Heart voice pack."""
import json
import re
from types import SimpleNamespace
import sys
import wave
from pathlib import Path

import numpy as np
import onnxruntime as ort


def model_ipa(ipa):
    # Kokoro's English tokenizer uses one symbol for each diphthong and affricate.
    for source, target in (("eɪ", "A"), ("aɪ", "I"), ("oʊ", "O"), ("aʊ", "W"),
                           ("ɔɪ", "Y"), ("dʒ", "ʤ"), ("tʃ", "ʧ"), ("ɝ", "ɜɹ")):
        ipa = ipa.replace(source, target)
    # Printed IPA marks a syllable boundary; Kokoro places stress at its vowel.
    return re.sub(r"([ˈˌ])([^ˈˌɑæʌɔɛɜəɚɪiʊuAIOWY]+)", r"\2\1", ipa)


def word_phones(root, word, selected_ipa, reference_ipa):
    if selected_ipa:
        return model_ipa(selected_ipa)
    index = root / "us-words-v1.json"
    if index.is_file():
        readings = json.loads(index.read_text())
        phones = readings.get(word) or readings.get(word.lower())
        if phones:
            return phones
    if reference_ipa:
        return model_ipa(reference_ipa)
    from misaki.espeak import EspeakFallback
    phones, _ = EspeakFallback(british=False)(SimpleNamespace(text=word))
    if not phones:
        raise ValueError("No English reading")
    return phones


def render(root, word, selected_ipa, reference_ipa, destination):
    ipa = word_phones(root, word, selected_ipa, reference_ipa)
    vocab = json.loads((root / "tokenizer.json").read_text())["model"]["vocab"]
    tokens = [vocab[symbol] for symbol in ipa + "."]
    styles = np.fromfile(root / "af_heart.bin", dtype=np.float32).reshape(-1, 1, 256)
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    ort.disable_telemetry_events()
    session = ort.InferenceSession(str(root / "model_quantized.onnx"),
                                   sess_options=options, providers=["CPUExecutionProvider"])
    audio = session.run(None, {"input_ids": np.array([[0, *tokens, 0]], dtype=np.int64),
                               "style": styles[len(tokens)],
                               "speed": np.array([1.0], dtype=np.float32)})[0].reshape(-1)
    if not 0 < len(audio) <= 24000 * 12 or not np.isfinite(audio).all() or np.max(np.abs(audio)) < .001:
        raise ValueError("Invalid synthesized audio")
    with wave.open(destination, "wb") as output:
        output.setparams((1, 2, 24000, 0, "NONE", ""))
        output.writeframes((np.clip(audio, -1, 1) * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    render(Path(sys.argv[1]), *sys.argv[2:])
