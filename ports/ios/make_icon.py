#!/usr/bin/env python3
"""Writes the app's icon catalog (AppIcon.xcassets) for make_ipa.sh.

    make_icon.py <out.xcassets> [texture pack folder]

With a PCSX2 texture pack for SLUS-21386 that holds the HD title logo, the icon is that logo on a dark teal
background. The logo belongs to the pack and the game, so it is never stored in this repository: each player's
build makes it from their own copy. Without the pack (or without Pillow) the plain icon in ports/ios is used.
"""
import json
import shutil
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
DEFAULT_ICON = HERE / "AppIcon-default.png"
# The title screen's logo in the HD pack (replacements/UI/Title screen), found by name anywhere in the pack.
LOGO_NAME = "9af4a7dec519f701-55189ba74c9dac15-00006653.dds"
N = 1024


def logo_icon(pack: Path, out: Path) -> bool:
    found = next(pack.rglob(LOGO_NAME), None) if pack.is_dir() else None
    if found is None:
        print(f"icon: no title logo ({LOGO_NAME}) in {pack}, using the plain icon")
        return False
    try:
        import numpy as np
        from PIL import Image, ImageFilter
    except ImportError:
        print("icon: Pillow or NumPy is missing (python3 -m pip install pillow==10.1.0 numpy==2.5.5), using the plain icon")
        return False
    logo = np.array(Image.open(found).convert("RGBA")).astype(float)
    logo[..., 3] = np.clip(logo[..., 3] * 2, 0, 255)  # PS2 textures store opaque as alpha 128
    y, x = np.mgrid[0:N, 0:N] / N
    d = np.clip(np.hypot(x - 0.5, y - 0.45) / 0.75, 0, 1)[..., None]
    bg = np.array((28, 62, 84)) * (1 - d) + np.array((6, 12, 22)) * d
    base = Image.fromarray(np.dstack([bg, np.full((N, N), 255)]).astype(np.uint8), "RGBA")
    scale = 0.47
    size = int(logo.shape[1] * scale)
    art = Image.fromarray(logo.astype(np.uint8), "RGBA").resize((size, size), Image.LANCZOS)
    ox, oy = (N - size) // 2 + 4, int((N - 1180 * scale) / 2) - 12
    shadow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    dark = Image.new("RGBA", art.size, (0, 0, 0, 200))
    dark.putalpha(art.split()[3].point(lambda v: v * 0.8))
    shadow.paste(dark, (ox, oy + 6), dark)
    base.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(10)))
    base.alpha_composite(art, (ox, oy))
    base.convert("RGB").save(out)
    print(f"icon: title logo from {found.parent}")
    return True


def main() -> int:
    if len(sys.argv) not in (2, 3):
        print(__doc__)
        return 2
    catalog = Path(sys.argv[1])
    icons = catalog / "AppIcon.appiconset"
    icons.mkdir(parents=True, exist_ok=True)
    (catalog / "Contents.json").write_text(json.dumps({"info": {"author": "xcode", "version": 1}}))
    png = icons / "icon-1024.png"
    if len(sys.argv) < 3 or not logo_icon(Path(sys.argv[2]), png):
        shutil.copyfile(DEFAULT_ICON, png)
    (icons / "Contents.json").write_text(json.dumps({
        "images": [{"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": {"author": "xcode", "version": 1},
    }, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
