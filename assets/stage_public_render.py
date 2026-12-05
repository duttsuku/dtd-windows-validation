"""Generate the draft public rendering inputs in a new directory, without upstream files."""
import argparse
import json
import hashlib
from pathlib import Path
import re

from generate_flat_toon import SIZE, WHITE, png_bytes, png_from_rows

ROOT = Path(__file__).resolve().parent
PUBLIC_FILES = {f"toon{i:02}.png" for i in range(11)} | {"skin_effect_sm2.fx", "skin_effect_sm3.fx"}

def smooth(start, end, value):
    x = max(0., min(1., (value - start) / (end - start)))
    return x*x*(3.-2.*x)

def mix(a, b, weight):
    return tuple(round(x + (y-x)*weight) for x,y in zip(a,b))

def gradient_rows(index):
    rows = []
    for y in range(SIZE):
        row = bytearray()
        for x in range(SIZE):
            edge = ((x-13)/18)**2
            if index == 5:
                # Pale pink shade, with a shallow horizontal bend in the boundary.
                rgb = mix(WHITE, (255, 231, 221), smooth(17.5, 25.7, y-1.15*edge))
            elif index == 6:
                # Yellow body tone, a narrow specular-looking band, then dark gold.
                bright = smooth(7.0, 9.7, y) * (1.-smooth(9.7, 12.6, y))
                bright *= 0.98 - 0.18*edge
                light = mix((255, 237, 97), (255, 255, 241), bright)
                rgb = mix(light, (195, 172, 3), smooth(21.2, 25.3, y-1.1*edge))
            else:
                raise ValueError("expected gradient toon 05 or 06")
            row.extend(rgb)
        rows.append(bytes(row))
    return rows

def shader(version):
    if version not in (2,3):
        raise ValueError("unsupported shader model")
    core = (ROOT/"shader"/"temporary_skin_core.fxh").read_text(encoding="utf-8")
    if re.search(r"^\s*#\s*include\b", core, re.MULTILINE):
        raise ValueError("public core cannot read external shader files")
    header = f"#define DTD_VS_PROFILE vs_{version}_0\n#define DTD_PS_PROFILE ps_{version}_0\n"
    return (header + core).encode("utf-8")

def make(output):
    content = {f"toon{i:02}.png": (png_from_rows(gradient_rows(i), i) if i in (5,6) else png_bytes(i))
               for i in range(11)}
    content.update({f"skin_effect_sm{i}.fx": shader(i) for i in (2,3)})
    if set(content) != PUBLIC_FILES:
        raise ValueError("public render manifest does not match its allowlist")
    # This directory is the render fragment only; not the original or runnable app package.
    output.mkdir(exist_ok=False)
    for name, payload in sorted(content.items()):
        with (output/name).open("xb") as f:
            f.write(payload)
    manifest = {
        "flavor": "public-temporary",
        "not_an_application": True,
        "exact_rgb_toon_slots": [0,1,2,3,4,7,8,9,10],
        "approximate_toon_slots": [5,6],
        "sha256": {name: hashlib.sha256(data).hexdigest() for name,data in sorted(content.items())},
    }
    (output/"public-render-manifest.json").write_text(json.dumps(manifest, indent=2)+"\n",encoding="utf-8")

if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("new_output",type=Path)
    make(ap.parse_args().new_output)
