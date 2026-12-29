#!/usr/bin/env python3
"""Makes App/AppIcon-Development.icon: the app icon with a hammer across it, for builds that are not published.

tools/export-logo.sh runs this, so that both icons stay the same apart from the hammer. Do not edit the result.
"""
import json
import pathlib
import shutil

app = pathlib.Path(__file__).resolve().parent.parent / "App"
source, target = app / "AppIcon.icon", app / "AppIcon-Development.icon"

# Drawn upright around the middle of the icon, and then turned. The dark edge sets it apart from the beak.
HANDLE = '<rect x="-46" y="-150" width="92" height="570" rx="40"/>'
HEAD = '<path d="M-250-330 H120 C190-330 235-300 262-235 C215-262 170-250 150-190 V-150 Q150-120 120-120 H-250 Q-280-120 -280-150 V-300 Q-280-330 -250-330 Z"/>'
SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <g transform="translate(512 500) rotate(40)">{}</g>
</svg>
"""
PARTS = {
    "Hammer Head": f'<g fill="#F4F6FA">{HEAD}</g>',
    "Hammer Handle": f'<g fill="#2F9BFF">{HANDLE}</g>',
    "Hammer Edge": f'<g fill="#1B0B45" stroke="#1B0B45" stroke-width="56" stroke-linejoin="round">{HANDLE}{HEAD}</g>',
}
# How bright each part is in the tinted look.
GRAYS = {"Hammer Head": 1, "Hammer Handle": 0.8, "Hammer Edge": 0.05}

shutil.rmtree(target, ignore_errors=True)
shutil.copytree(source, target)
icon = json.loads((source / "icon.json").read_text())
for name, shape in PARTS.items():
    (target / "Assets" / f"{name}.svg").write_text(SVG.format(shape))
icon["groups"].insert(0, {
    "name": "Hammer",
    "layers": [
        {
            "glass": False, "image-name": f"{name}.svg", "name": name,
            "fill-specializations": [{"appearance": "tinted", "value": {"solid": f"extended-gray:{gray:.5f},1.00000"}}],
        }
        for name, gray in GRAYS.items()
    ],
    "shadow": {"kind": "neutral", "opacity": 0.35},
    "specular": False,
    "translucency": {"enabled": False, "value": 0.5},
})
(target / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")
