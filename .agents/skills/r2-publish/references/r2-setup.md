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

`Publish-WebPackage.ps1` uploads through R2's S3-compatible API, which needs an R2 API token. The user makes it; never create one, read its secret out or type it for them.

1. Cloudflare dashboard > R2 > Manage API tokens > Create API token (an **Account** token survives the user leaving; a User token is fine for one person).
2. Permissions: **Object Read & Write**. Specify bucket: only the posh.games bucket. No expiry, or note when it expires.
3. Create. Cloudflare shows the **Access Key ID** and **Secret Access Key** once. Set them, with the account id (R2 > Account Details, a 32-character hex string) and the bucket, as user environment variables:

   ```powershell
   [Environment]::SetEnvironmentVariable('POSH_R2_ACCESS_KEY_ID', '<access key id>', 'User')
   [Environment]::SetEnvironmentVariable('POSH_R2_SECRET_ACCESS_KEY', '<secret access key>', 'User')
   [Environment]::SetEnvironmentVariable('POSH_R2_ACCOUNT_ID', '<account id>', 'User')
   [Environment]::SetEnvironmentVariable('POSH_R2_BUCKET', '<bucket name>', 'User')
   ```

Open a new shell afterwards so the variables are there. Keep the keys out of every repository. Nothing needs installing: the script signs its own requests. `CLOUDFLARE_ACCOUNT_ID` works in place of `POSH_R2_ACCOUNT_ID`.

If the script exits 4 with "R2 refused the API keys", the token was revoked, expired or doesn't cover this bucket: make a new one. wrangler and `wrangler login` are no longer needed for publishing.

## Serving .br files

R2 returns the headers stored on each object, so `Publish-WebPackage.ps1` sets `Content-Type`, `Content-Encoding: br` and `Cache-Control` on every upload. Nothing needs configuring in the bucket for this.

If the script's live check reports a missing or different `Content-Encoding` or `Content-Type`, something on the zone is rewriting responses: look at the domain's Rules (Compression Rules, Transform Rules, Cache Rules) for one that matches the custom domain, then publish again. Objects uploaded with other tools (the dashboard's upload button) have no `Content-Encoding`; publish with the script to fix them.

## Caching

A build's files are named by a hash of their contents and never change, so they are cached for a year (`immutable`). `latest.json` is `no-cache`: browsers and Cloudflare revalidate it on every load (a cheap 304 when nothing changed), so a new build reaches players on their next load. If the live check reports an old `latest.json`, purge `https://play.posh.games/<slug>/latest.json` in the zone (Caching > Configuration > Custom Purge).
