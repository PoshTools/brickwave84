<#
.SYNOPSIS
  Upload a posh.games web package (web-package skill) to the Cloudflare R2 bucket with wrangler (r2-publish skill).

.DESCRIPTION
  Uploads Builds/WebPackage/<slug>/ to <bucket>/<slug>/:

    1. the build's files (build/<id>.*, streaming/<id>/...), each with its HTTP headers set on the object: .br files
       get Content-Encoding: br and the content type of the file inside (<id>.wasm.br is application/wasm), so browsers
       decompress them natively. Their names contain the build id and never change, so they are cached for a year;
    2. then latest.json, no-cache, which switches players to the new build: the launcher on the landing site
       (https://posh.games/play/<slug>/) reads it on every load. The landing site itself doesn't change.

  The uploaded latest.json also records the build it replaced ("previous"), which stays in the bucket so players
  who loaded the page just before the switch can finish loading. The build before that one is deleted.
  Afterwards the live latest.json and build files are checked, CORS included.

  Uses `wrangler` (Cloudflare's CLI) from PATH, else `npx wrangler@4`. The user signs in once with `wrangler login`
  (or sets CLOUDFLARE_API_TOKEN); this script never handles credentials.

  Exit codes: 0 published (or dry run), 1 an upload or the live check failed, 2 no valid package, 3 wrangler or Node
  missing, 4 not signed in to Cloudflare, 5 no bucket given.

.EXAMPLE
  pwsh .agents/skills/r2-publish/scripts/Publish-WebPackage.ps1 -DryRun
  pwsh .agents/skills/r2-publish/scripts/Publish-WebPackage.ps1
  pwsh .agents/skills/r2-publish/scripts/Publish-WebPackage.ps1 -PackageDir Builds/WebPackage/my-game -Bucket posh-games
#>
param(
    # The package folder (holds latest.json and build/). Default: Builds/WebPackage/<slug> of the repository here.
    [string]$PackageDir,
    # The R2 bucket. Default: $env:POSH_R2_BUCKET.
    [string]$Bucket = $env:POSH_R2_BUCKET,
    # The bucket's public URL (its custom domain). Default: $env:POSH_R2_PUBLIC_URL, else https://play.posh.games.
    [string]$PublicBaseUrl = $(if ($env:POSH_R2_PUBLIC_URL) { $env:POSH_R2_PUBLIC_URL } else { 'https://play.posh.games' }),
    # The landing site with the launcher; also the origin the bucket's CORS policy must allow.
    # Default: $env:POSH_SITE_URL, else https://posh.games.
    [string]$SiteUrl = $(if ($env:POSH_SITE_URL) { $env:POSH_SITE_URL } else { 'https://posh.games' }),
    # Print what would be uploaded and deleted, and change nothing.
    [switch]$DryRun,
    # Use wrangler's local R2 simulation instead of Cloudflare: for testing this script.
    [switch]$Local,
    # Keep the build before the previous one in the bucket.
    [switch]$NoPrune
)

$ErrorActionPreference = 'Stop'

function Fail($code, $message) {
    Write-Host "ERROR $message" -ForegroundColor Red
    exit $code
}

# Content type and encoding for a file name, looking inside .br/.gz.
function Get-ContentHeaders($name) {
    $encoding = $null
    $ext = [IO.Path]::GetExtension($name).ToLowerInvariant()
    if ($ext -in '.br', '.gz') {
        $encoding = if ($ext -eq '.br') { 'br' } else { 'gzip' }
        $name = $name.Substring(0, $name.Length - $ext.Length)
        $ext = [IO.Path]::GetExtension($name).ToLowerInvariant()
    }
    $type = switch ($ext) {
        '.html' { 'text/html; charset=utf-8' }
        '.js' { 'application/javascript' }
        '.wasm' { 'application/wasm' }
        '.json' { 'application/json' }
        '.css' { 'text/css' }
        '.png' { 'image/png' }
        '.jpg' { 'image/jpeg' }
        '.jpeg' { 'image/jpeg' }
        '.webp' { 'image/webp' }
        '.gif' { 'image/gif' }
        '.svg' { 'image/svg+xml' }
        '.ico' { 'image/x-icon' }
        '.txt' { 'text/plain; charset=utf-8' }
        default { 'application/octet-stream' }  # .data, .symbols, anything unknown
    }
    return $type, $encoding
}

$immutable = 'public, max-age=31536000, immutable'

function Find-Package {
    $dir = Get-Item -LiteralPath (Get-Location).Path
    while ($dir) {
        $manifest = Join-Path $dir.FullName 'game-manifest.json'
        if (Test-Path -LiteralPath $manifest) {
            $slug = (Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json).slug
            return Join-Path $dir.FullName "Builds/WebPackage/$slug"
        }
        $dir = $dir.Parent
    }
    Fail 2 'No game-manifest.json here or above. Pass -PackageDir.'
}

# A relative key from a latest.json is only trusted inside the game's folder.
function Test-SafeKey($rel) { $rel -and $rel -notmatch '(^|/)\.\.(/|$)' -and $rel -notmatch '^[/\\]' -and $rel -notmatch '\\' }

# 1. The package.
if (-not $PackageDir) { $PackageDir = Find-Package }
$package = [IO.Path]::GetFullPath($PackageDir)
$latestPath = Join-Path $package 'latest.json'
if (-not (Test-Path -LiteralPath $latestPath)) {
    Fail 2 "No package at $package (no latest.json). Make it first: pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1"
}
$latest = Get-Content -LiteralPath $latestPath -Raw | ConvertFrom-Json
$slug = $latest.slug
$id = $latest.build
if ($slug -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { Fail 2 "latest.json slug '$slug' must be lowercase letters, digits and dashes." }
if ($id -notmatch '^[0-9a-f]{16}$') { Fail 2 "latest.json has no build id. Repackage with the current web-package skill." }
if ((Split-Path $package -Leaf) -ne $slug) { Fail 2 "The package folder is named '$(Split-Path $package -Leaf)' but latest.json's slug is '$slug'. Repackage." }
$listed = @($latest.files)
foreach ($rel in @($latest.loader, $latest.framework, $latest.code, $latest.data)) {
    if ($rel -notin $listed) { Fail 2 "latest.json names $rel but doesn't list it in files. Repackage." }
}
$absent = @($listed | Where-Object { -not (Test-SafeKey $_) -or -not (Test-Path -LiteralPath (Join-Path $package $_)) })
if ($absent) { Fail 2 "The package is incomplete or damaged (missing $($absent -join ', ')). Repackage with the web-package skill." }
$extra = @(Get-ChildItem -LiteralPath $package -File -Recurse | ForEach-Object { [IO.Path]::GetRelativePath($package, $_.FullName).Replace('\', '/') } |
    Where-Object { $_ -ne 'latest.json' -and $_ -notin $listed })
if ($extra) { Fail 2 "The package has files latest.json doesn't list ($($extra -join ', ')). Repackage rather than adding files by hand." }

$files = foreach ($rel in $listed) {
    $type, $encoding = Get-ContentHeaders $rel
    $item = Get-Item -LiteralPath (Join-Path $package $rel)
    [pscustomobject]@{ Rel = $rel; Key = "$slug/$rel"; Path = $item.FullName; Size = $item.Length; Type = $type; Encoding = $encoding; Cache = $immutable }
}
$files = @($files | Sort-Object { $_.Rel -eq $latest.loader }, Rel)  # the loader last: nothing starts a half-uploaded build
foreach ($f in $files | Where-Object { $_.Size -gt 300MB }) {
    Write-Warning "$($f.Rel) is $([math]::Round($f.Size / 1MB)) MB. wrangler may refuse objects over 300 MB; if it does, reduce the build's size."
}

# 2. The bucket and wrangler.
if (-not $Bucket) { Fail 5 'No bucket. Set POSH_R2_BUCKET (the user''s R2 bucket for posh.games) or pass -Bucket.' }
$where = if ($Local) { '--local' } else { '--remote' }
$wranglerCmd = Get-Command wrangler -ErrorAction SilentlyContinue | Select-Object -First 1
# @(...) around the if: a one-item array coming out of an if statement would otherwise collapse to a string.
$wrangler = @(if ($wranglerCmd) { $wranglerCmd.Source } else {
    $npx = Get-Command npx -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $npx) { Fail 3 'Neither wrangler nor Node is installed: winget install OpenJS.NodeJS.LTS, then npm i -g wrangler.' }
    Write-Host 'wrangler is not installed globally, so each upload goes through npx (slower): npm i -g wrangler'
    $npx.Source, '--yes', 'wrangler@4'
})
$env:WRANGLER_HIDE_BANNER = 'true'

function Invoke-Wrangler([string[]]$arguments) {
    $exe = $wrangler[0]
    $all = @($wrangler | Select-Object -Skip 1) + $arguments
    $output = & $exe @all 2>&1 | Out-String
    return [pscustomobject]@{ Code = $LASTEXITCODE; Output = $output }
}

if (-not $DryRun -and -not $Local) {
    $who = Invoke-Wrangler @('whoami')
    if ($who.Code -ne 0 -or $who.Output -match 'not authenticated') {
        Fail 4 'wrangler is not signed in to Cloudflare. The user must run `wrangler login` (or set CLOUDFLARE_API_TOKEN), then publish again.'
    }
}

# 3. What is live now: the bucket's latest.json names the current build and the one before it.
$current = $null
if (-not $DryRun -or $Local) {
    $previousPath = Join-Path ([IO.Path]::GetTempPath()) "r2-publish-$slug-$PID.json"
    $got = Invoke-Wrangler @('r2', 'object', 'get', "$Bucket/$slug/latest.json", '--file', $previousPath, $where)
    if ($got.Code -eq 0 -and (Test-Path -LiteralPath $previousPath)) {
        try { $current = Get-Content -LiteralPath $previousPath -Raw | ConvertFrom-Json }
        catch { Write-Warning "The bucket's $slug/latest.json couldn't be read ($_); nothing will be deleted." }
        Remove-Item -LiteralPath $previousPath -ErrorAction SilentlyContinue
    } else {
        Write-Host "No $slug/latest.json in the bucket yet: a first publish."
    }
}
$sameBuild = $current -and $current.build -eq $id
# The build players may still be loading stays; the one before it goes.
$previous = if ($sameBuild) { $current.previous } elseif ($current -and $current.build) { [ordered]@{ build = $current.build; files = @($current.files) } }
$stale = @()
if (-not $NoPrune -and -not $sameBuild -and $current.previous.build -and $current.previous.build -notin $id, $current.build) {
    $keep = @($listed) + @($current.files)
    $stale = @($current.previous.files | Where-Object { (Test-SafeKey $_) -and $_ -notin $keep } | Sort-Object -Unique)
}

# 4. Upload: the build first, then latest.json, which switches players over.
$target = if ($Local) { "$Bucket (wrangler's local simulation)" } else { $Bucket }
$size = [math]::Round(($files | Measure-Object Size -Sum).Sum / 1MB, 1)
Write-Host "Publishing $($latest.title) build $id to $target/$slug/ ($($files.Count) files, $size MB)"
if ($sameBuild) { Write-Host "  build $id is already in the bucket: only latest.json is uploaded" }
foreach ($f in $files) {
    if ($sameBuild) { break }
    $arguments = @('r2', 'object', 'put', "$Bucket/$($f.Key)", '--file', $f.Path, '--content-type', $f.Type, '--cache-control', $f.Cache)
    if ($f.Encoding) { $arguments += @('--content-encoding', $f.Encoding) }
    $arguments += $where
    $line = "  {0,-48} {1}{2}" -f $f.Rel, $f.Type, $(if ($f.Encoding) { ", $($f.Encoding)" })
    if ($DryRun) { Write-Host $line; continue }
    $result = Invoke-Wrangler $arguments
    if ($result.Code -ne 0) {
        Write-Host $result.Output
        Fail 1 "Uploading $($f.Rel) failed (above). Players still get the previous build: fix the cause and publish again."
    }
    Write-Host $line
}

$live = [ordered]@{}
foreach ($p in $latest.PSObject.Properties) { $live[$p.Name] = $p.Value }
$live.published = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
$live.previous = $previous
Write-Host ("  {0,-48} application/json, no-cache{1}" -f 'latest.json', $(if ($previous -and -not $sameBuild) { " (replaces build $($previous.build))" }))
if ($DryRun) {
    Write-Host 'Dry run: nothing was uploaded. A real run also deletes the build before the one it replaces.'
    exit 0
}
$livePath = Join-Path ([IO.Path]::GetTempPath()) "r2-publish-$slug-$PID-latest.json"
[IO.File]::WriteAllText($livePath, ($live | ConvertTo-Json -Depth 8) + "`n", [Text.UTF8Encoding]::new($false))
try {
    $result = Invoke-Wrangler @('r2', 'object', 'put', "$Bucket/$slug/latest.json", '--file', $livePath, '--content-type', 'application/json', '--cache-control', 'no-cache', $where)
} finally { Remove-Item -LiteralPath $livePath -ErrorAction SilentlyContinue }
if ($result.Code -ne 0) {
    Write-Host $result.Output
    Fail 1 'Uploading latest.json failed (above). The new build is in the bucket but players still get the previous one: publish again.'
}

foreach ($rel in $stale) {
    $result = Invoke-Wrangler @('r2', 'object', 'delete', "$Bucket/$slug/$rel", $where)
    if ($result.Code -eq 0) { Write-Host "  deleted $rel (build $($current.previous.build))" }
    else { Write-Warning "Couldn't delete $slug/${rel}: $($result.Output.Trim())" }
}

# 5. Check what players get: the launcher on the site fetches these cross-origin, so CORS must allow the site.
if ($Local) { exit 0 }
$base = $PublicBaseUrl.TrimEnd('/') + "/$slug"
$origin = ([Uri]$SiteUrl).GetLeftPart([UriPartial]::Authority)
$problems = @()
# A plain HttpClient: Invoke-WebRequest may decompress responses itself and drop the Content-Encoding header.
$handler = [Net.Http.HttpClientHandler]::new()
$handler.AutomaticDecompression = [Net.DecompressionMethods]::None
$handler.AllowAutoRedirect = $false
$http = [Net.Http.HttpClient]::new($handler)
$http.Timeout = [TimeSpan]::FromSeconds(30)
function Get-Live($url, $method) {
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($method), $url)
    $request.Headers.CacheControl = [Net.Http.Headers.CacheControlHeaderValue]::Parse('no-cache')
    $request.Headers.TryAddWithoutValidation('Accept-Encoding', 'br, gzip') | Out-Null
    $request.Headers.TryAddWithoutValidation('Origin', $origin) | Out-Null
    try {
        $response = $http.SendAsync($request).GetAwaiter().GetResult()
        $body = if ($method -eq 'GET') { $response.Content.ReadAsStringAsync().GetAwaiter().GetResult() }
        $allow = $null
        $values = $null
        if ($response.Headers.TryGetValues('Access-Control-Allow-Origin', [ref]$values)) { $allow = $values -join ', ' }
        return [pscustomobject]@{
            Status   = [int]$response.StatusCode
            Type     = [string]$response.Content.Headers.ContentType
            Encoding = ($response.Content.Headers.ContentEncoding -join ', ')
            Allow    = $allow
            Body     = $body
        }
    } catch {
        return [pscustomobject]@{ Status = "unreachable ($($_.Exception.InnerException.Message ?? $_.Exception.Message))" }
    }
}
$cors = "(add a CORS policy allowing GET and HEAD from ${origin}: references/r2-setup.md, 'CORS')"
$r = Get-Live "$base/latest.json" 'GET'
if ($r.Status -ne 200) { $problems += "latest.json: HTTP $($r.Status) (is the bucket's custom domain set up? references/r2-setup.md)" }
else {
    $liveBuild = try { ($r.Body | ConvertFrom-Json).build } catch { $null }
    if ($liveBuild -ne $id) { $problems += "latest.json: names build '$liveBuild', expected $id (an old copy in Cloudflare's cache? purge $base/latest.json)" }
    if (-not $r.Type.StartsWith('application/json')) { $problems += "latest.json: Content-Type '$($r.Type)', expected application/json" }
    if ($r.Allow -notin $origin, '*') { $problems += "latest.json: no Access-Control-Allow-Origin for $origin $cors" }
}
foreach ($check in @(
        @{ Rel = $latest.code; Type = 'application/wasm' },
        @{ Rel = $latest.framework; Type = 'application/javascript' },
        @{ Rel = $latest.data; Type = 'application/octet-stream' })) {
    $r = Get-Live "$base/$($check.Rel)" 'HEAD'
    if ($r.Status -ne 200) { $problems += "$($check.Rel): HTTP $($r.Status)"; continue }
    if (-not $r.Type.StartsWith($check.Type)) { $problems += "$($check.Rel): Content-Type '$($r.Type)', expected $($check.Type)" }
    if ($r.Encoding -ne 'br') { $problems += "$($check.Rel): Content-Encoding '$($r.Encoding)', expected br (references/r2-setup.md, 'Serving .br files')" }
    if ($r.Allow -notin $origin, '*') { $problems += "$($check.Rel): no Access-Control-Allow-Origin for $origin $cors" }
}
if ($problems) {
    $problems | ForEach-Object { Write-Host "  PROBLEM $_" -ForegroundColor Yellow }
    Fail 1 'Uploaded, but the live files are not served right (above).'
}
Write-Host "Live and served with the right headers."

$play = $SiteUrl.TrimEnd('/') + "/play/$slug/"
$page = Get-Live $play 'GET'
# The site's HTML is minified, which may drop the attribute's quotes.
if ($page.Status -eq 200 -and $page.Body -match "data-slug=`"?$([regex]::Escape($slug))[`"\s>]") {
    Write-Host "Play: $play"
} else {
    Write-Warning "The landing site has no launcher at $play yet (HTTP $($page.Status)). Once game-manifest.json has platforms.web 'available', sync and deploy games-landing; that is needed once per game, not per build."
}
exit 0
