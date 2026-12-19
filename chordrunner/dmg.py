"""Finder window layout used by dmgbuild on the signing Mac."""
from pathlib import Path

packages = Path(defines["packages"])
files = [str(packages / name) for name in ("Install ChordRunner.pkg", "Remove ChordRunner.pkg")]
icon = "build/ChordRunner.app/Contents/Resources/ChordRunner.icns"
background = "build/Install.png"
window_rect = ((180, 160), (600, 340))
icon_locations = {"Install ChordRunner.pkg": (160, 150), "Remove ChordRunner.pkg": (440, 150)}
icon_size = 92
text_size = 13
format = "UDZO"
