"""Render one CMUdict reading with the optional local Kokoro Heart voice pack."""
import json
import sys
import wave
from pathlib import Path

import numpy as np
import onnxruntime as ort


def render(root, ipa, destination):
    # Kokoro's English tokenizer uses one symbol for each diphthong and affricate.
    for source, target in (("eɪ", "A"), ("aɪ", "I"), ("oʊ", "O"), ("aʊ", "W"),
                           ("ɔɪ", "Y"), ("dʒ", "ʤ"), ("tʃ", "ʧ"), ("ɝ", "ɜɹ")):
        ipa = ipa.replace(source, target)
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
    render(Path(sys.argv[1]), sys.argv[2], sys.argv[3])
