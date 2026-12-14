# Path filters → EXE packs

Used by `.github/workflows/client-packs.yml` (`dorny/paths-filter`).

## Filter groups

| Filter id | Globs | Effect when changed alone |
| --- | --- | --- |
| `ui` | `client/ui/**` | all 4 packs + Tauri rebuild |
| `pack_shared` | `client/New-TuskSupportClient.ps1`, `client/install.ps1`, `client/scripts/**`, `client/tusk-support.client.json.example` | all 4 packs |
| `pack_en` | `client/ci/triggers/en/**` | `customer-en` + `engineer-en` |
| `pack_engineer` | `client/ci/triggers/engineer/**` | `engineer-ru` + `engineer-en` |
| `ci_docs` | workflow YAML + `client/ci/*.md` (+ triggers README) | docs-only → **no** build |

## Priority

1. `workflow_dispatch` packs ≠ `auto` → exact selection  
2. else `pack_shared` **or** `ui` → **all**  
3. else `pack_en` ∧ `pack_engineer` → `customer-en`, `engineer-ru`, `engineer-en`  
4. else `pack_en` → EN packs only  
5. else `pack_engineer` → engineer packs only  
6. else `ci_docs` / nothing → no build  

Narrow trigger dirs are **not** folded into “all” just because they live under `client/ci/`.

Overlay / vendor paths are **out of scope** for this workflow (`vendor-overlay.yml`).
