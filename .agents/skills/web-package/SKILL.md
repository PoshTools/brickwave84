---
name: web-package
description: Package a Posh Games Unity web (WebGL / WebAssembly) release build for hosting on posh.games - game.json from game-manifest.json, cover and screenshots as WebP, and web/ with Brotli-compressed Build/Game.* files - with scripts/New-WebPackage.ps1, then try it locally with scripts/serve_web.py. Use when asked for a web or browser build, a WASM package, a playable build for posh.games, before publishing to R2 (r2-publish skill), or when a web build fails to load (compression, decompression fallback, wrong file names).
---

# Web package

posh.games hosts each game's browser build from a Cloudflare R2 bucket, one folder per game. This skill makes that folder locally from the game's **release** web build and its `game-manifest.json`; the `r2-publish` skill uploads it. Every game gets the same layout, so the site and the hosting don't need to know anything about a game but its slug:

```
<slug>/
├── game.json                 game-manifest.json for the site; media paths point into this folder
├── cover.webp
├── icon.webp                 only when the manifest has an icon
├── screenshots/
│   ├── screenshot1.webp
│   └── screenshot2.webp
└── web/                      played at https://play.posh.games/<slug>
    ├── index.html
    ├── Build/
    │   ├── Game.loader.js
    │   ├── Game.framework.js.br
    │   ├── Game.wasm.br
    │   └── Game.data.br
    └── TemplateData/
```

`Game.wasm.br` is the game's code. Unity's Web target always compiles C# to WebAssembly; WebGL is only the graphics API the browser draws with. So every web build has the `.wasm`, and it can't be left out.

It needs the `unity-batch` skill (to build) and the `game-manifest` skill (the manifest and its validator), plus ffmpeg and Python (`game-skills-setup`'s `check-prereqs.ps1` checks both).

## Set up a game once

1. **WebGL Build Support** in Unity Hub for the game's editor version. Without it the build fails with "WebGL build support is not installed".
2. `ReleaseWeb()` in the game's `BuildCommands` (`unity-batch` skill's template). It builds to `Builds/Release/Web` without the control port.
3. Player Settings > Web > Publishing Settings:
   - **Compression Format: Brotli.** R2 stores the `.br` files as they are and serves them with `Content-Encoding: br`; the browser decompresses them natively, which is the fastest way to load.
   - **Decompression Fallback: off.** With it on, Unity writes `.unityweb` files and decompresses them in JavaScript, which is slower and needs no headers. The script refuses those builds.
   - **Name Files As Hashes: off.** The layout needs fixed names.
4. A WebGL template that names the build files in `index.html`, as Unity's Default and Minimal templates do (`buildUrl + "/Web.wasm.br"`). The script renames them to `Game.*` there.
5. `game-manifest.json` with a `media.cover` (16:9) and screenshots (`game-manifest` skill). They are local files; save hosted images under `docs/media/` first.

## Make a package

```powershell
pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1 -BuildPlayer     # release web build, then the package
pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1                  # package an existing Builds/Release/Web
```

The result is `Builds/WebPackage/<slug>/` (git-ignored with the rest of `Builds/`), replaced whole each run. The script:

- runs the `game-manifest` validator and stops on errors;
- builds the player with the game's `ReleaseWeb()` when asked (run it in the background: even an empty project's web build takes about six minutes, and a real game's first one much longer);
- refuses builds that aren't Brotli, use decompression fallback, have the development control port compiled in, or keep Unity's do-not-ship folders;
- renames `Build/<folder name>.*` to `Build/Game.*` and fixes `index.html` to match;
- adds `<base href="/<slug>/web/">` to `index.html` and makes its `streamingAssetsUrl` absolute (Unity's loader resolves that one against the page's address, not `<base>`). The game is played at `https://play.posh.games/<slug>`, where `r2-publish` uploads a second copy of the page; these let the same page find its files from either address. A template with its own `<base>` is refused;
- converts the cover, icon and screenshots to WebP (quality 85, `-WebpQuality` to change), numbered in the manifest's order;
- writes `game.json`: the manifest without `$schema` and `repository` (the file is public; the repositories aren't), with `media` paths into the package and a `web` block (entry page, build name, size, Unity version, packaging time, file list). `r2-publish` uses the file list to delete files a newer package dropped.

## Try it before publishing

```powershell
python .agents/skills/web-package/scripts/serve_web.py
```

It serves `Builds/WebPackage/<slug>/` under `http://127.0.0.1:8080/<slug>/` the way R2 serves it on play.posh.games: the game page at `/<slug>`, the files under `/<slug>/`, no folder pages, and the same headers (`Content-Encoding: br`, the real content type, no caching). Run it in the background, open `http://127.0.0.1:8080/<slug>` in the browser, and check the game reaches its first playable screen and the browser console has no errors. Use `127.0.0.1` or `localhost`: browsers only accept Brotli from secure origins, and local addresses count as secure. Stop the server when you're done.

The control port doesn't exist in web builds, so check what you can by playing in the browser and reading its console. Say plainly what you couldn't check (feel, audio, performance on slower machines).

## When it won't load

| Symptom in the browser console | Cause |
|---|---|
| "Unable to parse Build/Game.framework.js.br!" or "...compressed with brotli but your web server is not configured..." | The server didn't send `Content-Encoding: br`. Locally: serve with `serve_web.py`, not another server. On R2: republish with `r2-publish`, which sets the header on every object. |
| "...decompression fallback..." or `.unityweb` 404s | Decompression Fallback is on. Turn it off and rebuild. |
| `WebAssembly.instantiateStreaming` failed, "Incorrect response MIME type" | `.wasm.br` served without `Content-Type: application/wasm`. Unity falls back to a slower path; fix the server's headers. |
| 404 for `/Build/...`, `/TemplateData/...` or `/StreamingAssets/...` at the site root | `index.html` lacks the package's `<base>` or absolute `streamingAssetsUrl`: repackage with this skill rather than uploading a build by hand. |
| 404 for `Build/Web.*` | `index.html` still names the old files: the template builds the names in a way the script didn't recognise. Spell them out in the template. |
| Out of memory on load | The build's memory settings (Player Settings > Web > Memory) are too small or too big for the browser; mobile browsers allow much less. |

## Rules

- Only release builds go in packages. Local builds carry the control port.
- The package is made from the manifest: change facts in `game-manifest.json` and repackage; never edit `game.json` by hand.
- Building and packaging are local and private. Uploading is publishing: it is the `r2-publish` skill's job and only happens when the user asks.
