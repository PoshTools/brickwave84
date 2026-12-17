---
name: r2-publish
description: Publish a Posh Games web package (made by the web-package skill) to the Cloudflare R2 bucket behind posh.games, from the developer's machine, with scripts/Publish-WebPackage.ps1 through R2's S3 API (no size limit, nothing to install) - the build's files with the right Content-Type, Content-Encoding br and Cache-Control, then latest.json to switch players to it, the build before last removed, headers and CORS checked live. Use when the user asks to publish, upload, deploy or update a game's browser build on posh.games or R2, or when a published web build loads wrong (missing headers, CORS errors, old version, 404).
---

# Publish to R2

A game's browser build lives in the R2 bucket under its slug and is served from the bucket's custom domain, `https://play.posh.games/<slug>/`. Players open the launcher on the landing site, `https://posh.games/play/<slug>/`, which reads `<slug>/latest.json` from the bucket on every load and starts the build it names (`web-package` skill). **Publishing a build only touches the bucket**: the landing site doesn't change. Publishing is done locally, from the developer's machine; there is no CI.

**Publishing is public.** Only run it (without `-DryRun`) when the user has asked to publish this game now. Packaging, previewing and dry runs are fine at any time.

## Before the first publish

The user sets this up once; [references/r2-setup.md](references/r2-setup.md) has the details (bucket, custom domain, CORS, caching).

- An R2 API token with Object Read & Write on the bucket, its keys in the user environment variables `POSH_R2_ACCESS_KEY_ID` and `POSH_R2_SECRET_ACCESS_KEY`, and the account id in `POSH_R2_ACCOUNT_ID`. The user makes the token and sets the variables. Never create, read out or type the keys for them; if the script exits 4, send them to the setup reference.
- The user environment variable `POSH_R2_BUCKET`, the bucket's name. Ask the user for it; don't guess. `POSH_R2_PUBLIC_URL` overrides the bucket's public address (`https://play.posh.games` by default) and `POSH_SITE_URL` the landing site's (`https://posh.games`), for a test setup.
- The bucket's CORS policy allows the landing site's origin. The launcher and the build are on different hosts, so without it nothing loads.

## Publish

1. Make or refresh the package: `pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1 -BuildPlayer` and try it locally with `serve_web.py` (`web-package` skill). Don't publish a build you haven't seen load.
2. Look at what would be uploaded:

   ```powershell
   pwsh .agents/skills/r2-publish/scripts/Publish-WebPackage.ps1 -DryRun
   ```

3. Publish, when the user has said to:

   ```powershell
   pwsh .agents/skills/r2-publish/scripts/Publish-WebPackage.ps1
   ```

4. Open the play URL it prints and check the game loads from the live site, then report the URL and the build id.

The script:

- checks the package is complete and its folder matches `latest.json`'s slug;
- reads the bucket's current `latest.json`, to know the live build and the one before it;
- uploads the build's files to R2's S3 endpoint (`https://<account id>.r2.cloudflarestorage.com`), files over 100 MB in 64 MB parts, setting on each object `Content-Type` from the real file type (`<id>.wasm.br` is `application/wasm`, `<id>.framework.js.br` is `application/javascript`, `<id>.data.br` is `application/octet-stream`), `Content-Encoding: br` on `.br` files, and `Cache-Control: public, max-age=31536000, immutable`, since a build's file names change with its contents. The loader goes last. If the build is already in the bucket, it uploads only `latest.json`;
- uploads `latest.json` last, `no-cache`, with the time and the build it replaced (`previous`). This is the moment players switch: until then they get the old build, whole;
- deletes the build before the replaced one. The replaced one stays, for players whose page loaded just before the switch. `-NoPrune` keeps it too;
- fetches the live `latest.json` (decompressing it: Cloudflare gzips or Brotli-compresses JSON on the way out, whatever the object stored) and the headers of the `.wasm`, `.framework.js` and `.data` files with the site's `Origin`, and fails if a header or the CORS answer is wrong;
- checks the launcher page exists on the site, and warns if it doesn't.

| Exit code | Meaning |
|---|---|
| 0 | Published and checked (or a dry run) |
| 1 | An upload failed, or the live files are served wrong: the output says which |
| 2 | No package, or an incomplete one: repackage (`web-package` skill) |
| 4 | No R2 keys or account id, or R2 refused the keys: **the user** sets them up ([references/r2-setup.md](references/r2-setup.md)) |
| 5 | No bucket, or R2 has no bucket by that name: set `POSH_R2_BUCKET` or pass `-Bucket` |

A failed upload before `latest.json` leaves players on the old build; fix the cause and publish again. Uploading the same package again is safe.

## Big builds

There is no upload limit: big files go up in parts. (wrangler, which this skill used before, refuses files over 300 MiB; that limit no longer applies.) Size still matters to players: Cloudflare's edge doesn't cache files over 512 MB on the Free, Pro and Business plans, so a bigger `.data.br` comes from R2 on every first load, slower, and counts against R2's read operations. The script warns about such files. Shrinking textures and audio (`web-package` skill, "Build size") is the fix.

## The first publish of a game

The launcher page appears on the site when the game's manifest says it can be played. Once, after the first publish:

1. Offer to update `game-manifest.json` (`game-manifest` skill): `platforms.web` to `available`, `playUrl` left null. Commit it in the game.
2. In games-landing, sync and deploy (its `update-games` skill): the sync writes `content/play/<slug>.md`, the launcher at `/play/<slug>/`, and the game's page gets its Play button.

From then on, publishing a build needs nothing on the site.

## Rolling back

Package the older build again (check out its commit and rebuild, or keep its `Builds/WebPackage` folder) and publish it. Its id comes from its contents, so an identical build gets its old id back.

## Testing this script

`-Endpoint` (or `POSH_R2_ENDPOINT`) points the script at any S3-compatible server instead of R2, and skips the live check. moto checks signatures when IAM auth is on:

```powershell
uv venv venv; uv pip install --python venv/Scripts/python.exe "moto[server]" boto3
$env:INITIAL_NO_AUTH_ACTION_COUNT = 3; venv/Scripts/moto_server.exe -p 5055     # in the background
```

With boto3, make an IAM user, an access key and an allow-all policy (the three unauthenticated calls), then a bucket. Run the script with `-Endpoint http://127.0.0.1:5055 -Bucket <bucket>`, `POSH_R2_REGION=us-east-1` and the key in `POSH_R2_ACCESS_KEY_ID`/`POSH_R2_SECRET_ACCESS_KEY`; read objects and their headers back with boto3's `head_object`. Include a file over 100 MB to exercise the multipart path. Never test against the real bucket without the user's OK.
