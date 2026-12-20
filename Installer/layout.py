"""Regenerate FinderLayout after changing icon positions. Builds use the checked-in template."""
from datetime import datetime, timezone
from pathlib import Path

from ds_store import DSStore
from mac_alias import ALIAS_FIXED_DISK, ALIAS_KIND_FILE, ALIAS_NO_CNID, Alias, TargetInfo, VolumeInfo

# Resolve by path on the mounted volume. HFS file IDs change on each build.
date = datetime(2026, 1, 1, tzinfo=timezone.utc)
volume = VolumeInfo("Sorivalo", date, b"H+", ALIAS_FIXED_DISK, 0, bytes(2),
                    posix_path="/Volumes/Sorivalo")
background = TargetInfo(ALIAS_KIND_FILE, ".background.tiff", 2, ALIAS_NO_CNID, date,
                        bytes(4), b"TIFF", folder_name="Sorivalo", cnid_path=[],
                        carbon_path=b"Sorivalo:.background.tiff", posix_path="/.background.tiff")

with DSStore.open(str(Path(__file__).with_name("FinderLayout")), "w+") as store:
    root = store["."]
    root["vSrn"] = ("long", 1)
    root["icvl"] = ("type", b"icnv")
    root["bwsp"] = {
        "WindowBounds": "{{160, 130}, {680, 486}}",
        "ShowToolbar": False, "ShowStatusBar": False, "ShowTabView": False,
        "ShowPathbar": False, "ShowSidebar": False, "ContainerShowSidebar": False,
        "PreviewPaneVisibility": False,
    }
    root["icvp"] = {
        "viewOptionsVersion": 1, "arrangeBy": "none", "labelOnBottom": True,
        "iconSize": 96.0, "textSize": 14.0, "showIconPreview": False,
        "showItemInfo": False, "gridSpacing": 100.0,
        "scrollPositionX": 0.0, "scrollPositionY": 0.0,
        "gridOffsetX": 0.0, "gridOffsetY": 0.0,
        "backgroundType": 2, "backgroundImageAlias": Alias(volume=volume, target=background).to_bytes(),
    }
    store["Sorivalo.app"]["Iloc"] = (160, 157)
    store["Applications"]["Iloc"] = (520, 157)
    store["Samples"]["Iloc"] = (207, 367)
    store["Quick Start.txt"]["Iloc"] = (473, 367)
