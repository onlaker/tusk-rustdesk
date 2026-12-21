# Tuskdesk future icon (not installed)

Letter **T** plus a minimalist monitor in the lower-left. The monitor overlaps the T by about one quarter. Product name is **Tuskdesk**; company brand **TuskRobots** stays separate.

This pack is for a later release. `Apply-Overlay.ps1` still copies `client/overlay/brand/`. Tauri installer icons under `client/ui/src-tauri/` are unchanged.

| File | Use |
| --- | --- |
| `icon.svg` | Vector source |
| `icon-1024.png` / `icon-master.png` | Raster master |
| `icon-16.png` … `icon-512.png`, `icon.png` | Size pack |
| `tray-32.png` | Tray candidate |
| `preview.png` | Size comparison sheet |
| `render_icon.py` | Regenerates the pack (`python3 render_icon.py`) |

Small sizes 16 / 24 / 32 are pixel-hinted so the T and monitor stay readable on the taskbar.
