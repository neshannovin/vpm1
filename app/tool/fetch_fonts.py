#!/usr/bin/env python3
"""Downloads the Vazirmatn font (SIL OFL 1.1) into assets/fonts."""
import pathlib
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "fonts"
WEIGHTS = ["Regular", "Medium", "Bold", "Black"]
MIRRORS = [
    "https://cdn.jsdelivr.net/gh/rastikerdar/vazirmatn@v33.003/fonts/ttf/Vazirmatn-{w}.ttf",
    "https://raw.githubusercontent.com/rastikerdar/vazirmatn/v33.003/fonts/ttf/Vazirmatn-{w}.ttf",
    "https://raw.githubusercontent.com/rastikerdar/vazirmatn/master/fonts/ttf/Vazirmatn-{w}.ttf",
]

OUT.mkdir(parents=True, exist_ok=True)
for w in WEIGHTS:
    dst = OUT / f"Vazirmatn-{w}.ttf"
    if dst.exists() and dst.stat().st_size > 10000:
        continue
    for url in MIRRORS:
        try:
            data = urllib.request.urlopen(url.format(w=w), timeout=60).read()
            if len(data) > 10000:
                dst.write_bytes(data)
                print("fetched", dst.name)
                break
        except Exception as exc:  # noqa: BLE001
            print("mirror failed:", url.format(w=w), exc)
    else:
        raise SystemExit(f"could not download Vazirmatn-{w}.ttf")
