# Selective rebuild triggers

Create a file under a subdirectory (git does not keep empty folders):

- `en/rebuild.txt` → CI packs only `Tuskdesk-en.exe` and `Tuskdesk-engineer-en.exe`
- `engineer/rebuild.txt` → CI packs only `Tuskdesk-engineer.exe` and `Tuskdesk-engineer-en.exe`

Use when you want a narrow rebuild **without** editing shared `install.ps1` / `i18n.ts` (those force all packs).

Content of trigger files is ignored; presence in the diff is enough.
