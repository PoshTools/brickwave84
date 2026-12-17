---
name: game-manifest
description: Create, update or check game-manifest.json, the file at the root of every Posh Games repository that says what the game is (title, tagline, description, genres), how many play, which platforms it runs on, recommended hardware, screenshots, Steam page and Stripe purchase link. posh.games is generated from these files. Use when asked to make or refresh the manifest, when any of those facts change (a new platform build, a Steam page, a price, new screenshots, measured performance), or before a release or a landing-site update.
---

# Game manifest

Every game repository keeps a `game-manifest.json` at its root. It is the one place that says what the game is and where to get it. [posh.games](https://posh.games) (the `PoshTools/games-landing` repository) is built from these files, and installers and store pages can read them too. [references/landing-mapping.md](references/landing-mapping.md) shows which landing-page field each manifest field fills.

- Schema: [game-manifest.schema.json](game-manifest.schema.json). Point the file's `$schema` at the installed copy (`./.agents/skills/game-manifest/game-manifest.schema.json`) so editors check it as you type.
- Starting point: [templates/game-manifest.json](templates/game-manifest.json).
- Checker: `python .agents/skills/game-manifest/scripts/validate_manifest.py` (no packages needed). It validates against the schema, checks that screenshot and cover paths exist, that Steam and Stripe links look right, and lists every field still `TBD`.

## Rules

- **Never invent facts.** A price, a Stripe link, a Steam URL, a release date or hardware specs that nobody gave you or measured stay `null` or `"TBD"`. List them in your summary as open questions for the user. Marketing copy (tagline, summary, description, features) is different: draft it from the repository's own docs and mark it as a draft in your summary for the user to approve.
- **Don't overwrite the user's words.** When the file exists, read it first and change only fields whose facts changed or that are still placeholders. Copy the user has edited stays unless they ask for a rewrite.
- **Facts come from the repository.** Each field has a source below. If the repository and the manifest disagree (a Linux build target was added, the player count changed), the repository wins; say what you changed.
- **Stripe and Steam are the user's.** Only the user creates Stripe Payment Links and Steam pages; you record the URLs they give you. Never use the Stripe or Steam APIs to make them.
- Paths are repository-relative with forward slashes. URLs are `https`.
- Set `updated` to today's date (YYYY-MM-DD) whenever you change the file.
- Run the checker before you finish, and fix every error.

## Where each field comes from

| Field | Look in |
|---|---|
| `slug` | The GitHub repository name (`git remote get-url origin`), lowercase with dashes. It also names the web launcher (`posh.games/play/<slug>/`) and the build folder on R2, so don't change it once the game is listed: browser players would lose their saves. |
| `title` | `ProjectSettings/ProjectSettings.asset` → `productName`, then the README's title |
| `tagline`, `summary`, `description`, `genres`, `features` | The README (vision, pillars), the design docs (`docs/design.md`, `docs/design/GDD.md`, `Plan/OVERVIEW.md` ...), `AGENTS.md`'s project section. Write for players: what you do and why it's fun, not how it's built. `summary` is one or two sentences; `description` two or three short paragraphs; three to six features. |
| `status` | `prototype` while it's a greybox, `in-development` once it's playable end to end, `early-access`/`released` only when the user says so |
| `version`, `prerelease` | Set only by the `game-version` skill, when the user asks: don't change them here. A new manifest takes `version` from `ProjectSettings/ProjectSettings.asset` → `bundleVersion` (`null` if it's still Unity's default `0.1` or `1.0` and nobody versions releases) and `prerelease: false`. |
| `engine` | `ProjectSettings/ProjectVersion.txt` (`m_EditorVersion`), the render pipeline from `Packages/manifest.json` (`com.unity.render-pipelines.universal` → `URP`, `...high-definition` → `HDRP`) |
| `repository` | `git remote get-url origin`, as an `https://github.com/...` URL |
| `players` | The design docs and the code: a networking package in `Packages/manifest.json`, lobby or split-screen code, `AGENTS.md`'s stack section. `label` is what the site shows ("Single player", "1–4 players", "2–8 players online") |
| `input` | Input System actions (`*.inputactions`): bindings for `<Keyboard>`/`<Mouse>` → `keyboard-mouse`, `<Gamepad>` → `gamepad`, `<Touchscreen>` → `touch`. Only list what's actually bound and works. |
| `languages` | `com.unity.localization` tables, else `["en"]` |
| `platforms` | `available` only where a build exists that a player can run today: a build method for that target (`BuildCommands`) that has been run, or a live web build. A target named in the docs but not built is `planned`; one being built now is `coming-soon`. `steamdeck` is `available` only after it's been played on a Deck (or Steam's Deck Verified says so). |
| `requirements` | `docs/performance.md` and measured profiles. See *Hardware requirements* below. |
| `media` | See *Screenshots and art* below. |
| `stores.steam` | `steam_appid.txt`, SteamPipe scripts (`app_build_*.vdf`), or the user. URL form: `https://store.steampowered.com/app/<appId>/<Name>/` |
| `purchase` | The user. `price` is a number (`9.99`) and `currency` an ISO code (`USD`). |
| `landing` | The existing `content/games/<slug>/index.md` in `PoshTools/games-landing` if there is one (keep its `weight` and `colors`), else pick colours from the game's palette (art direction doc, theme assets). |

## Hardware requirements

Requirements are a promise to buyers, so they need a basis:

- **Measured** is best. Run the release build on a known machine at 1920×1080 with default settings, through a busy scene, and record frame time (the `build-and-verify` skill covers profiling). `recommended` is a machine that holds the game's target frame rate (60 fps unless the design says otherwise); `minimum` one that stays playable (about 30 fps) at the lowest settings. Write the machine and result in `basis`: `"measured 2026-12-10: RTX 3060 + Ryzen 5 5600, 1080p high, 60 fps in the busiest level"`.
- **Estimated** is acceptable before release, if `basis` says so and what it's from (`"estimated from a GTX 1660 dev machine at 1080p, not yet tested lower"`).
- `storage`: measure the build folder (`(Get-ChildItem Builds/Windows -Recurse | Measure-Object Length -Sum).Sum`), round up generously and add room for saves and updates.
- `os`: what the build targets, e.g. `Windows 10 64-bit or later` (Unity 6 needs 64-bit Windows 10+), `Ubuntu 22.04 or later` for Linux.
- `graphics`: name a real card class (`GeForce GTX 1060 6 GB / Radeon RX 580`), plus the API if it matters (`DirectX 11`, in `directx`).
- Unknown stays `"TBD"` with `"basis": "unknown"`.

## Screenshots and art

- Keep the files in the repository under `docs/media/`: `cover.png` (16:9 key art, 1920×1080 or larger), `icon.png` (square, 512 px or more), and `screenshots/01.png`, `02.png` ... (1920×1080, best first). Commit them through Git LFS like other binaries.
- Screenshots must be the real game: captured from a player build, not the editor, without debug overlays, dev menus or placeholder text visible. Four to eight that show the core loop, the variety of places and the look.
- To take them yourself, use the game's capture path (a `-capture` launch option, or the control port's `/screenshot` with `/camera` to frame the shot; see the `game-control-port` and `build-and-verify` skills) at `-screen-width 1920 -screen-height 1080 -screen-fullscreen 0`. Look at every image before you list it. Show the user the set and let them choose; never add a screenshot of a placeholder look to the manifest without saying so.
- A screenshot already hosted elsewhere can be an `https` URL instead.

## Steps

1. Read the existing `game-manifest.json` if there is one, and the current landing page for this game (`content/games/<slug>/index.md` in `PoshTools/games-landing`) if the user has it checked out.
2. Gather each field from its source above. Keep a list of what you couldn't find.
3. Write the file from the template (new) or edit the changed fields (existing). Two-space indented JSON, keys in the template's order, LF line endings, a final newline.
4. Run the checker and fix every error:

   ```powershell
   python .agents/skills/game-manifest/scripts/validate_manifest.py
   ```

5. Commit it with the work that changed it (it's a docs change: no build needed).
6. Summarise for the user: what changed, which copy is a draft for them to approve, and the open questions (price, Stripe link, Steam page, unmeasured specs, missing screenshots).
