"""Finder window layout used by dmgbuild on the signing Mac."""
files = ["build/ChordRunner.app"]
symlinks = {"Applications": "/Applications"}
icon = "build/ChordRunner.app/Contents/Resources/ChordRunner.icns"
background = "build/Install.png"
window_rect = ((180, 160), (600, 340))
icon_locations = {"ChordRunner.app": (144, 154), "Applications": (456, 154)}
icon_size = 112
text_size = 14
format = "UDZO"
