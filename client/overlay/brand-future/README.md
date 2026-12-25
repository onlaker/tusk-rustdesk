# Tuskdesk monitor icon source

Letter **T** plus a minimalist monitor in the lower-left. The monitor overlaps the T by about one quarter. Product name is **Tuskdesk**; company brand **TuskRobots** stays separate.

Tuskdesk 0.3.1 copies this pack into live `client/overlay/brand/` and the Tauri installer icons under `client/ui/src-tauri/`.

| File | Use |
| --- | --- |
| `icon.svg` | Vector source |
| `icon-1024.png` / `icon-master.png` | Raster master |
| `icon-16.png` … `icon-512.png`, `icon.png` | Size pack |
| `tray-32.png` | Tray candidate |
| `preview.png` | Size comparison sheet |
| `render_icon.py` | Regenerates the pack (`python3 render_icon.py`) |

Small sizes 16 / 24 / 32 are pixel-hinted so the T and monitor stay readable on the taskbar.
