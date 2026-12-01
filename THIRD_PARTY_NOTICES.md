# Third-party notices

The application code is licensed under MIT. This does not relicense third-party resources.

## FreeDict / WikDict English–Chinese, 2025.11.23

The offline bilingual index contains 24,809 headwords with Chinese translations.
WikDict, maintained by Karl Bartel, generated the source from Wiktionary contributors
via DBnary. Wordlit filters and deduplicates translations and stores them in compressed
JSON. This adaptation is distributed under CC BY-SA 3.0 Unported. Attribution and
the upstream license accompany the index in the app as FreeDict-NOTICE.txt and
FreeDict-LICENSE.txt. Rebuild it using `scripts/prepare-freedict.py` with the
[upstream source archive](https://download.freedict.org/dictionaries/eng-zho/2025.11.23/).

## Open English Wordnet, 2025 edition

The bundled English reference extract is derived from Open English Wordnet 2025.
It retains definitions, examples, sense identifiers and recorded forms. It is not
ranked by contextual relevance. Source and transformation hashes are recorded in
`Sources/DictionaryApp/Resources/EnglishDictionary/provenance.json`.

- Source: https://github.com/globalwordnet/english-wordnet/releases/tag/2025-edition
- License: CC BY 4.0; see `Sources/DictionaryApp/Resources/EnglishDictionary/LICENSE.md`.
- Underlying Princeton WordNet notices: `Sources/DictionaryApp/Resources/EnglishDictionary/WNDB_License.txt`.

These notices and files must accompany redistributed application bundles.
No Chinese Open Wordnet data is included. Ollama models are not bundled; users
must observe the licenses of the models they obtain. Cloud services have their
own terms and are not sublicensed by this repository.


## CMU Pronouncing Dictionary

American pronunciation references use CMUdict from cmusphinx/cmudict, revision
`74790861f652b15e4ac49015a90074ad62a27690`, under its BSD-style two-clause license.
The original dictionary, full copyright/license and source hashes are bundled in
`Sources/DictionaryApp/Resources/Pronunciation/`. ARPAbet is converted by the app to
broad American IPA. Multiple readings retain upstream order and are not ranked
by contextual relevance. This is a pronunciation reference, not a guarantee of
all pronunciations or a learner-dictionary transcription. Offline playback uses installed Apple US-English system synthesis voices.

Source: https://github.com/cmusphinx/cmudict

Optional US word recordings are streamed on request from Wikimedia Commons. The link shown after playback leads to the individual file’s contributors, attribution and license. Audio files are not bundled with Wordlit.

The optional local Heart pack uses Kokoro v1 with the af_heart voice and Misaki US pronunciation data and inflection rules. Words outside the lexicon can use Misaki's eSpeak NG phonemizer locally. The model and separate pack dependencies retain their upstream licenses.
[Kokoro](https://huggingface.co/hexgrad/Kokoro-82M) · [Misaki](https://github.com/hexgrad/misaki) · [eSpeak NG](https://github.com/espeak-ng/espeak-ng)
