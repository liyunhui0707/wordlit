"""Render English words and passages with the local Kokoro Heart voice pack."""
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


def passage_chunks(text):
    from misaki.espeak import EspeakFallback
    phonemize = EspeakFallback(british=False)
    text = " ".join(text.replace("\u00ad", "").split())
    if not text:
        raise ValueError("Empty passage")
    for sentence in re.split(r"(?<=[.!?])\s+", text):
        phones, _ = phonemize(SimpleNamespace(text=sentence))
        if not phones:
            raise ValueError("No English reading")
        phones = phones.replace("-", " ").strip()
        # Keep each inference comfortably inside Kokoro's 510-token context.
        # Prefer a clause or word boundary, preserving every phone in the tail.
        while len(phones) > 220:
            window = phones[:220]
            boundary = max(window.rfind(mark) for mark in ",;:—")
            if boundary < 0:
                boundary = window.rfind(" ")
            end = boundary + 1 if boundary >= 0 else len(window)
            yield phones[:end].strip()
            phones = phones[end:].lstrip()
        if phones:
            yield phones


def render(root, chunks, destination, max_chunk_seconds):
    vocab = json.loads((root / "tokenizer.json").read_text())["model"]["vocab"]
    styles = np.fromfile(root / "af_heart.bin", dtype=np.float32).reshape(-1, 1, 256)
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    ort.disable_telemetry_events()
    session = ort.InferenceSession(str(root / "model_quantized.onnx"),
                                   sess_options=options, providers=["CPUExecutionProvider"])
    with wave.open(destination, "wb") as output:
        output.setparams((1, 2, 24000, 0, "NONE", ""))
        for phones in chunks:
            tokens = [vocab[symbol] for symbol in phones]
            audio = session.run(None, {"input_ids": np.array([[0, *tokens, 0]], dtype=np.int64),
                                       "style": styles[len(tokens)],
                                       "speed": np.array([1.0], dtype=np.float32)})[0].reshape(-1)
            if (not 0 < len(audio) <= 24000 * max_chunk_seconds or not np.isfinite(audio).all()
                    or np.max(np.abs(audio)) < .001):
                raise ValueError("Invalid synthesized audio")
            output.writeframes((np.clip(audio, -1, 1) * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    root = Path(sys.argv[1])
    if sys.argv[2:3] == ["--passage"]:
        render(root, passage_chunks(sys.stdin.read()), sys.argv[3], 60)
    else:
        phones = word_phones(root, *sys.argv[2:5])
        render(root, [phones + "."], sys.argv[5], 12)
