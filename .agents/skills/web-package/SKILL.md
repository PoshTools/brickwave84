---
name: web-package
description: Package a Posh Games Unity web (WebGL / WebAssembly) release build for posh.games - Brotli build files named by a content hash plus latest.json, laid out as the R2 bucket holds them - with scripts/New-WebPackage.ps1, then try it in the shared launcher with scripts/serve_web.py. Also owns the launcher page (templates/launcher.html) the landing site serves at /play/<slug>/. Use when asked for a web or browser build, a WASM package, a playable build for posh.games, before publishing to R2 (r2-publish skill), or when a web build fails to load (compression, CORS, decompression fallback, wrong file names).
---

# Web package

A browser game on posh.games has two halves:

- **The launcher**, a small page on the landing site (PoshTools/games-landing) at `https://posh.games/play/<slug>/`. Every game uses the same page, [templates/launcher.html](templates/launcher.html); the site's copy is `layouts/play/page.html`. It changes only when the launcher itself does, never for a new build.
- **The build**, in the Cloudflare R2 bucket under `<slug>/`, served from `https://play.posh.games/<slug>/`. The launcher reads `<slug>/latest.json` on every load and starts the build it names.

This skill makes the bucket's half locally from the game's **release** web build; the `r2-publish` skill uploads it. The package is laid out exactly as the bucket holds it:

```
Builds/WebPackage/<slug>/
├── latest.json                     which build is current, and the loader settings for it
├── build/
│   ├── <id>.loader.js
│   ├── <id>.framework.js.br
│   ├── <id>.wasm.br
│   └── <id>.data.br
└── streaming/<id>/...              StreamingAssets, when the game has any
```

`<id>` is a hash of the build's files. A build's files never change once published, so browsers and Cloudflare cache them for a year. Publishing a new build adds new files and then switches `latest.json` over, so a player never gets a `.wasm` from one build and a `.framework.js` from another.

`<id>.wasm.br` is the game's code. Unity's Web target always compiles C# to WebAssembly; WebGL is only the graphics API the browser draws with. So every web build has the `.wasm`, and it can't be left out.

It needs the `unity-batch` skill (to build) and the `game-manifest` skill (the slug, title and version, and the validator), plus Python.

## Set up a game once

1. **WebGL Build Support** in Unity Hub for the game's editor version. Without it the build fails with "WebGL build support is not installed".
2. `ReleaseWeb()` in the game's `BuildCommands` (`unity-batch` skill's template). It builds to `Builds/Release/Web` without the control port.
3. Player Settings > Web > Publishing Settings:
   - **Compression Format: Brotli.** R2 stores the `.br` files as they are and serves them with `Content-Encoding: br`; the browser decompresses them natively, which is the fastest way to load.
   - **Decompression Fallback: off.** With it on, Unity writes `.unityweb` files and decompresses them in JavaScript, which is slower and needs no headers. The script refuses those builds.
   - **Name Files As Hashes: off.** The script names the files by its own hash.
4. Company Name and Product Name set in Player Settings. The script reads them from the build's `index.html` and the launcher passes them to Unity's loader (Unity's Default and Minimal templates write them; with a custom template that doesn't, the manifest's title and publisher stand in). Otherwise the WebGL template doesn't matter: its page and `TemplateData` aren't used.
5. `game-manifest.json` with the game's `slug`, `title` and `version` (`game-manifest` and `game-version` skills).

## Make a package

```powershell
pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1 -BuildPlayer     # release web build, then the package
pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1                  # package an existing Builds/Release/Web
```

The result is `Builds/WebPackage/<slug>/` (git-ignored with the rest of `Builds/`), replaced whole each run. The script:

- runs the `game-manifest` validator and stops on errors;
- builds the player with the game's `ReleaseWeb()` when asked (run it in the background: even an empty project's web build takes several minutes, and a real game's first one much longer);
- refuses builds that aren't Brotli, use decompression fallback, have the development control port compiled in, keep Unity's do-not-ship folders or have stray files in `Build/`;
- hashes `Build/` and `StreamingAssets/` into the build id and copies them in under it;
- writes `latest.json`: slug, title, build id, the manifest's version and prerelease flag, Unity's product and company names, Unity version, size, packaging time, the paths of the four build files and StreamingAssets, and the file list. Warns when the build's version differs from the manifest's.

## Build size

Players download the whole `.data.br` before the game starts, and Cloudflare's edge doesn't cache files over 512 MB (Free, Pro and Business plans), so a bigger one is slow for everyone. Publishing has no size limit (`r2-publish` skill), but keep `.data.br` well under 512 MB: lower texture Max Size and use crunch or ASTC compression in the Web platform's import overrides, compress audio as Vorbis, and leave out what the web version doesn't need. `latest.json`'s `size` and the publish script's warning show where you are.

## Try it before publishing

```powershell
python .agents/skills/web-package/scripts/serve_web.py
```

It plays the package in the launcher the way players get it: the launcher at `http://127.0.0.1:8080/play/<slug>/` (the landing site's side) and the package at `http://127.0.0.1:8081/<slug>/` (R2's side), with R2's headers (`Content-Encoding: br`, the real content type) and a CORS policy that allows only the launcher's origin. The two ports are two origins, so a CORS mistake fails here as it would live. Run it in the background, open the play URL in the browser, and check the game reaches its first playable screen and the console has no errors. Use `127.0.0.1` or `localhost`: browsers only accept Brotli from secure origins, and local addresses count as secure. Stop the server when you're done.

The control port doesn't exist in web builds, so check what you can by playing in the browser and reading its console. Say plainly what you couldn't check (feel, audio, performance on slower machines).

## Saves

Unity names a web game's save folder (`Application.persistentDataPath`, an IndexedDB store) after the **launcher page's address**, so saves carry over from build to build. They are lost if the address changes: never rename a game's slug or move the launcher once players have it. The launcher turns on `autoSyncPersistentDataPath`, so files a game writes there are saved without the game syncing them itself.

## The launcher

[templates/launcher.html](templates/launcher.html) is the one launcher page for every game: a canvas, a loading bar, an error message with a link back to the game's page, and a full-screen button. It reads its slug, the R2 address and the title from three `data-` attributes on `<html>`, filled by Hugo on the landing site and by `serve_web.py` locally.

To change it, edit the template, try it with `serve_web.py`, then copy it to games-landing's `layouts/play/page.html` (keeping that file's Hugo attributes and header) and deploy the site. Every game gets the change at once. A change that needs something new in `latest.json` must keep working with the `latest.json` files already published, until every game has published again.

## When it won't load

| Symptom in the browser console | Cause |
|---|---|
| "This game can't be played in the browser right now", 404 for `latest.json` | The game was never published, or `buildsBaseURL` in the landing site's `hugo.toml` is wrong. |
| "blocked by CORS policy" | The bucket's CORS policy doesn't allow the site's origin (`r2-publish` skill, `references/r2-setup.md`). Locally: open the page on `127.0.0.1`, not `localhost`, so the origin matches what `serve_web.py` allows. |
| "Unable to parse ...framework.js.br!" or "...compressed with brotli but your web server is not configured..." | The server didn't send `Content-Encoding: br`. Locally: serve with `serve_web.py`. On R2: republish with `r2-publish`, which sets the header on every object. |
| "...decompression fallback..." or `.unityweb` 404s | Decompression Fallback is on. Turn it off and rebuild. |
| `WebAssembly.instantiateStreaming` failed, "Incorrect response MIME type" | `.wasm.br` served without `Content-Type: application/wasm`. Unity falls back to a slower path; fix the headers by republishing. |
| Out of memory on load | The build's memory settings (Player Settings > Web > Memory) are too small or too big for the browser; mobile browsers allow much less. |

## Rules

- Only release builds go in packages. Local builds carry the control port.
- The package is made from the build and the manifest: change facts in `game-manifest.json`, rebuild and repackage; never edit `latest.json` by hand.
- Building and packaging are local and private. Uploading is publishing: it is the `r2-publish` skill's job and only happens when the user asks.
