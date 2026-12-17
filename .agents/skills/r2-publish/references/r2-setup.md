# Setting up R2 for posh.games web builds

One bucket holds every game's builds, under one prefix per slug. The players' page (the launcher) is on the landing site, not in the bucket. The user owns the Cloudflare account; these are the steps they take, or that you walk them through. Don't make or change Cloudflare resources yourself unless they ask.

## The bucket

1. Cloudflare dashboard > R2 > Create bucket (or `wrangler r2 bucket create <name>`). One bucket for all the games. The free plan is enough.
2. Bucket > Settings > Custom Domains > Connect Domain: `play.posh.games` (the `posh.games` zone must be on the same Cloudflare account). Use a custom domain, not the `r2.dev` URL: `r2.dev` is rate limited and doesn't use Cloudflare's cache.
3. Leave public `r2.dev` access off.

R2 has no real folders: `my-game/build/0123456789abcdef.wasm.br` is one object whose key contains slashes, on every plan. The dashboard shows the slashes as folders. No object's key ends in `/`.

## CORS

The launcher at `https://posh.games/play/<slug>/` loads `latest.json` and the build from `https://play.posh.games`, another origin, so the bucket needs a CORS policy (bucket > Settings > CORS Policy):

```json
[
  {
    "AllowedOrigins": ["https://posh.games"],
    "AllowedMethods": ["GET", "HEAD"],
    "AllowedHeaders": ["*"],
    "MaxAgeSeconds": 86400
  }
]
```

Add `"https://www.posh.games"` if the site answers there too, and `"http://localhost:1313"` to try the launcher from the landing site's `npm run dev` against the real bucket. `Publish-WebPackage.ps1` checks the policy after each publish; the local preview (`serve_web.py`) needs none of this.

## The landing site

games-landing's `hugo.toml` has `buildsBaseURL = "https://play.posh.games/"`: where its launcher looks for `<slug>/latest.json`. Change both together if the bucket's domain changes.

## The developer's machine

```powershell
npm i -g wrangler
wrangler login
[Environment]::SetEnvironmentVariable('POSH_R2_BUCKET', '<bucket name>', 'User')
```

Open a new shell afterwards so the variables are there. `wrangler whoami` shows the account. If the login can see several accounts, also set `CLOUDFLARE_ACCOUNT_ID`.

Instead of `wrangler login`, a machine can use an API token: Cloudflare dashboard > My Profile > API Tokens, with R2 edit permission on the account, in `CLOUDFLARE_API_TOKEN`. Keep it out of every repository.

## Serving .br files

R2 returns the headers stored on each object, so `Publish-WebPackage.ps1` sets `Content-Type`, `Content-Encoding: br` and `Cache-Control` on every upload. Nothing needs configuring in the bucket for this.

If the script's live check reports a missing or different `Content-Encoding` or `Content-Type`, something on the zone is rewriting responses: look at the domain's Rules (Compression Rules, Transform Rules, Cache Rules) for one that matches the custom domain, then publish again. Objects uploaded with other tools (the dashboard's upload button) have no `Content-Encoding`; publish with the script to fix them.

## Caching

A build's files are named by a hash of their contents and never change, so they are cached for a year (`immutable`). `latest.json` is `no-cache`: browsers and Cloudflare revalidate it on every load (a cheap 304 when nothing changed), so a new build reaches players on their next load. If the live check reports an old `latest.json`, purge `https://play.posh.games/<slug>/latest.json` in the zone (Caching > Configuration > Custom Purge).
