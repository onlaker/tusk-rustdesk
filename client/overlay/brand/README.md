# Tuskdesk brand assets

Navy/blue product identity for Tuskdesk 0.3.1 (UI product). App mark is the letter **T** plus a minimalist monitor in the lower-left. The monitor overlaps the T by about one quarter. Company brand **TuskRobots** stays separate.

| File | Use |
| --- | --- |
| `icon.svg` / `icon.png` / `icon.ico` | App + Windows resources (ICO embeds 16/32/48/256) |
| `16x16.png` … `icon-1024.png` / `48x48.png` | Size pack for `res/` and previews |
| `tray-icon.ico` / `tray-32.png` | System tray |
| `wordmark-navy.png` / `wordmark-white.png` | Installer chrome only (optional) |
| `palette.json` | Theme tokens (`navy` `#033988`, accent `#2F6FED`) |

`Apply-Overlay.ps1` copies the product mark into:

- `res/icon.ico` (winres / EXE resource)
- `flutter/assets/icon.png` + `icon.svg` (in-app `loadIcon`)
- `flutter/assets/icon.ico` (Win32 `LoadCustomIcon` → `data\flutter_assets\assets\icon.ico`)
- `flutter/windows/runner/resources/app_icon.ico` (`Runner.rc` `IDI_APP_ICON` taskbar/window fallback)

Source pack: `client/overlay/brand-future/`. Do not change locked server/key behaviour here.
