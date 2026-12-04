# -*- mode: python ; coding: utf-8 -*-
# Специфікація PyInstaller для Windows (.exe) та macOS (.app → .dmg).
import sys
from PyInstaller.utils.hooks import collect_submodules

MAC = sys.platform == "darwin"

hidden = ["starlink_grpc", "starlink_core", "starlink_widget"]
for pkg in ("yagrc", "grpc_reflection", "google.protobuf"):
    try:
        hidden += collect_submodules(pkg)
    except Exception:
        pass
if MAC:
    hidden += ["rumps", "starlink_menubar"]

a = Analysis(
    ["main.py"],
    pathex=["."],
    hiddenimports=hidden,
    datas=[],
    excludes=["matplotlib", "numpy", "PIL"],
)
pyz = PYZ(a.pure)

if MAC:
    exe = EXE(pyz, a.scripts, [], exclude_binaries=True, name="Starlink Monitor",
              console=False, icon="assets/icon.png")
    coll = COLLECT(exe, a.binaries, a.datas, name="Starlink Monitor")
    app = BUNDLE(
        coll,
        name="Starlink Monitor.app",
        icon="assets/icon.png",
        bundle_identifier="ua.starlink.monitor",
        info_plist={
            "CFBundleDisplayName": "Starlink Monitor",
            "CFBundleShortVersionString": "1.0.0",
            "LSUIElement": True,                     # без іконки в Dock — лише рядок меню
            "NSLocalNetworkUsageDescription":
                "Starlink Monitor підключається до антени Starlink у локальній мережі (192.168.100.1).",
            "NSHighResolutionCapable": True,
        },
    )
else:
    # Збірка в теку (onedir), а не один самророзпаковуваний .exe:
    # антивіруси значно рідше помилково блокують такий варіант.
    exe = EXE(pyz, a.scripts, [], exclude_binaries=True, name="Starlink Monitor",
              console=False, icon="assets/icon.ico", upx=False,
              version="version_info.txt")
    coll = COLLECT(exe, a.binaries, a.datas, name="Starlink Monitor", upx=False)
