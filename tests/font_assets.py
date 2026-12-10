"""Verify the shipped font integration metadata without a provider install."""
from pathlib import Path
import hashlib
import json
import re

ROOT = Path(__file__).resolve().parents[1]


def main():
    export = json.loads((ROOT / "scripts/shared-font-export.json").read_text(encoding="utf-8"))
    for name, expected in export["modules"].items():
        assert hashlib.sha256((ROOT / name).read_bytes()).hexdigest() == expected, name

    catalog = (ROOT / "AntraktFontCatalog.lua").read_text(encoding="utf-8")
    baseline = catalog.split('["baseline"] = {', 1)[1].split("}", 1)[0]
    for name in ("id", "file", "sha256"):
        assert f'["{name}"] = "{export["baseline"][name]}"' in baseline, name

    for name in ("DoYouNeedIt.toc", "DoYouNeedIt_Forever.toc"):
        toc = (ROOT / name).read_text(encoding="utf-8")
        assert re.findall(r"^## Dependencies: (.+)$", toc, re.M) == ["AntraktFonts"], name

    assert not list((ROOT / "fonts").rglob("*.[to]tf")), "consumer font assets"
    print("Shared font metadata hashes and both TOC dependencies verified.")


if __name__ == "__main__":
    main()
