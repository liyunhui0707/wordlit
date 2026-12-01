"""Rebuild the bundled Chinese index from the pinned FreeDict source archive."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import re
import tarfile
import xml.etree.ElementTree as ET

SHA512 = "25aed0f1d7de68919aa9da1ba92d67f566ae4ea81660f42071c81fc21e56d4b210d61df379315678648c45ca7e52c4a0ba2eec009fbaab7c72e7472489e1fc4c"
OUTPUT = Path(__file__).resolve().parents[1] / "Sources/DictionaryApp/Resources/EnglishDictionary"
NS = {"": "http://www.tei-c.org/ns/1.0"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    archive = parser.parse_args().archive
    if hashlib.sha512(archive.read_bytes()).hexdigest() != SHA512:
        raise ValueError("Unexpected upstream archive digest")
    with tarfile.open(archive) as source:
        root = ET.parse(source.extractfile("eng-zho/eng-zho.tei"))
        license_text = source.extractfile("eng-zho/COPYING").read()
    entries = {}
    for entry in root.findall(".//entry", NS):
        word = entry.findtext("form/orth", namespaces=NS)
        pos = entry.findtext("gramGrp/pos", namespaces=NS)
        if not word or pos in {"prefix", "suffix", "infix", "circumfix"}:
            continue
        for quote in entry.findall("sense/cit[@type='trans']/quote", NS):
            gloss = " ".join("".join(quote.itertext()).split())
            if not re.search(r"[\u3400-\u9fff]", gloss):
                continue
            senses = entries.setdefault(word, [])
            if gloss not in senses:
                senses.append(gloss)
    data = json.dumps(entries, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode()
    with (OUTPUT / "freedict-eng-zho.json.gz").open("wb") as raw:
        with gzip.GzipFile(filename="", fileobj=raw, mode="wb", mtime=0) as compressed:
            compressed.write(data)
    (OUTPUT / "FreeDict-LICENSE.txt").write_bytes(license_text)
    print(f"{len(entries)} headwords with Chinese glosses")


if __name__ == "__main__":
    main()
