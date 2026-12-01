import subprocess
from pathlib import Path

files = ["build/LiveMark.app"]
symlinks = {"Applications": "/Applications"}
icon = ".build/AppIcon.icns"
background = "assets/dmg-background.tiff"
format = "UDZO"
window_rect = ((160, 120), (580, 372))
icon_size = 96
text_size = 14
icon_locations = {"LiveMark.app": (155, 161), "Applications": (425, 161)}


def create_hook(mount_point, settings):
    # Verify the packaged copy after Finder metadata has been applied.
    app = Path(mount_point) / "LiveMark.app"
    subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
