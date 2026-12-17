<#
.SYNOPSIS
  Upload a posh.games web package (web-package skill) to the Cloudflare R2 bucket through R2's S3 API (r2-publish skill).

.DESCRIPTION
  Uploads Builds/WebPackage/<slug>/ to <bucket>/<slug>/:

    1. the build's files (build/<id>.*, streaming/<id>/...), each with its HTTP headers set on the object: .br files
       get Content-Encoding: br and the content type of the file inside (<id>.wasm.br is application/wasm), so browsers
       decompress them natively. Their names contain the build id and never change, so they are cached for a year.
       Files over 100 MB go up in 64 MB parts (S3 multipart upload), so there is no practical size limit;
    2. then latest.json, no-cache, which switches players to the new build: the launcher on the landing site
       (https://posh.games/play/<slug>/) reads it on every load. The landing site itself doesn't change.

  The uploaded latest.json also records the build it replaced ("previous"), which stays in the bucket so players
  who loaded the page just before the switch can finish loading. The build before that one is deleted.
  Afterwards the live latest.json and build files are checked, CORS included.

  Talks to R2's S3-compatible endpoint (https://<account id>.r2.cloudflarestorage.com) directly, signing requests
  with AWS Signature Version 4; nothing to install. The user makes an R2 API token once and puts its keys in user
  environment variables (references/r2-setup.md); this script reads them and never prints them:

    POSH_R2_ACCESS_KEY_ID, POSH_R2_SECRET_ACCESS_KEY   the token's S3 keys
    POSH_R2_ACCOUNT_ID (or CLOUDFLARE_ACCOUNT_ID)      the Cloudflare account that owns the bucket
    POSH_R2_BUCKET                                     the bucket

  Exit codes: 0 published (or dry run), 1 an upload or the live check failed, 2 no valid package, 4 no R2 keys or
  account id, or R2 refused them, 5 no bucket given or the bucket doesn't exist.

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
    # The S3 endpoint. Default: $env:POSH_R2_ENDPOINT, else https://<account id>.r2.cloudflarestorage.com. Set it to a
    # local S3-compatible server to test this script; the live check is then skipped.
    [string]$Endpoint = $env:POSH_R2_ENDPOINT,
    # Print what would be uploaded and deleted, and change nothing.
    [switch]$DryRun,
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
$multipartAbove = 100MB  # files bigger than this go up in parts
$partSize = 64MB         # R2 wants every part but the last the same size, and at least 5 MiB
$cacheLimit = 512MB      # Cloudflare's edge doesn't cache bigger files on the Free, Pro and Business plans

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
foreach ($f in $files | Where-Object { $_.Size -gt $cacheLimit }) {
    Write-Warning ("$($f.Rel) is $([math]::Round($f.Size / 1MB)) MB. It uploads fine, but Cloudflare's edge doesn't cache files over 512 MB " +
        "(Free, Pro and Business plans), so every first load fetches it from R2: slower, and it counts against R2's read operations. Consider reducing the build's size.")
}

# 2. The bucket and R2's S3 API.
if (-not $Bucket) { Fail 5 'No bucket. Set POSH_R2_BUCKET (the user''s R2 bucket for posh.games) or pass -Bucket.' }
$custom = [bool]$Endpoint
$accessKey = $env:POSH_R2_ACCESS_KEY_ID
$secretKey = $env:POSH_R2_SECRET_ACCESS_KEY
$region = if ($env:POSH_R2_REGION) { $env:POSH_R2_REGION } else { 'auto' }  # R2's region is always 'auto'; a test server may want another
if (-not $DryRun) {
    if (-not $Endpoint) {
        $account = if ($env:POSH_R2_ACCOUNT_ID) { $env:POSH_R2_ACCOUNT_ID } else { $env:CLOUDFLARE_ACCOUNT_ID }
        if ($account -notmatch '^[0-9a-f]{32}$') {
            Fail 4 'No Cloudflare account id. The user sets POSH_R2_ACCOUNT_ID (dashboard > R2 > Account Details), then opens a new shell: references/r2-setup.md.'
        }
        $Endpoint = "https://$account.r2.cloudflarestorage.com"
    }
    if (-not $accessKey -or -not $secretKey) {
        Fail 4 'No R2 API keys. The user makes an R2 API token and sets POSH_R2_ACCESS_KEY_ID and POSH_R2_SECRET_ACCESS_KEY, then opens a new shell: references/r2-setup.md. Never handle the keys for them.'
    }
    $Endpoint = $Endpoint.TrimEnd('/')
}

$s3Handler = [Net.Http.HttpClientHandler]::new()
$s3Handler.AutomaticDecompression = [Net.DecompressionMethods]::None
$s3Handler.AllowAutoRedirect = $false
$s3 = [Net.Http.HttpClient]::new($s3Handler)
$s3.Timeout = [TimeSpan]::FromMinutes(30)

function Get-Hmac([byte[]]$key, [string]$text) {
    $hmac = [Security.Cryptography.HMACSHA256]::new($key)
    try { return $hmac.ComputeHash([Text.Encoding]::UTF8.GetBytes($text)) } finally { $hmac.Dispose() }
}
function Get-Sha256Hex([byte[]]$bytes) { [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)).ToLowerInvariant() }

# One signed S3 request (AWS Signature Version 4). $Body is sent as is; transient failures are retried.
# Returns the status, the response's text, ETag and S3 error code; throws only when the server can't be reached.
function Invoke-S3 {
    param([string]$Method, [string]$Key, [hashtable]$Query = @{}, [byte[]]$Body = [byte[]]::new(0), [hashtable]$Headers = @{})
    $path = '/' + ((@($Bucket) + $Key.Split('/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/')
    $queryText = (@($Query.Keys | Sort-Object -CaseSensitive | ForEach-Object { "$([Uri]::EscapeDataString($_))=$([Uri]::EscapeDataString([string]$Query[$_]))" })) -join '&'
    $uri = [Uri]("$Endpoint$path" + $(if ($queryText) { "?$queryText" }))
    $payloadHash = Get-Sha256Hex $Body
    for ($attempt = 1; ; $attempt++) {
        $now = [DateTime]::UtcNow
        $amzDate = $now.ToString('yyyyMMddTHHmmssZ', [Globalization.CultureInfo]::InvariantCulture)
        $day = $now.ToString('yyyyMMdd', [Globalization.CultureInfo]::InvariantCulture)
        $scope = "$day/$region/s3/aws4_request"
        $signed = 'host;x-amz-content-sha256;x-amz-date'
        $canonical = "$Method`n$path`n$queryText`nhost:$($uri.Authority)`nx-amz-content-sha256:$payloadHash`nx-amz-date:$amzDate`n`n$signed`n$payloadHash"
        $toSign = "AWS4-HMAC-SHA256`n$amzDate`n$scope`n$(Get-Sha256Hex ([Text.Encoding]::UTF8.GetBytes($canonical)))"
        $signingKey = [Text.Encoding]::UTF8.GetBytes("AWS4$secretKey")
        foreach ($part in $day, $region, 's3', 'aws4_request') { $signingKey = Get-Hmac $signingKey $part }
        $signature = [Convert]::ToHexString((Get-Hmac $signingKey $toSign)).ToLowerInvariant()

        $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($Method), $uri)
        $request.Headers.TryAddWithoutValidation('x-amz-date', $amzDate) | Out-Null
        $request.Headers.TryAddWithoutValidation('x-amz-content-sha256', $payloadHash) | Out-Null
        $request.Headers.TryAddWithoutValidation('Authorization', "AWS4-HMAC-SHA256 Credential=$accessKey/$scope, SignedHeaders=$signed, Signature=$signature") | Out-Null
        if ($Method -in 'PUT', 'POST') {
            $request.Content = [Net.Http.ByteArrayContent]::new($Body)
            foreach ($name in $Headers.Keys) {
                if ($name -like 'Content-*') { $request.Content.Headers.TryAddWithoutValidation($name, $Headers[$name]) | Out-Null }
                else { $request.Headers.TryAddWithoutValidation($name, $Headers[$name]) | Out-Null }
            }
        }
        try {
            $response = $s3.SendAsync($request).GetAwaiter().GetResult()
            $text = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
            $status = [int]$response.StatusCode
            $etag = $null
            $values = $null
            if ($response.Headers.TryGetValues('ETag', [ref]$values)) { $etag = @($values)[0] }
            $code = if ($text -match '<Code>([^<]*)</Code>') { $Matches[1] }
            # CompleteMultipartUpload can answer 200 with an error in the body.
            $failed = $status -ge 300 -or $text -match '<Error>'
            if ($failed -and ($status -ge 500 -or $code -in 'InternalError', 'SlowDown', 'ServiceUnavailable') -and $attempt -lt 4) {
                Start-Sleep -Seconds (2 * $attempt); continue
            }
            return [pscustomobject]@{ Status = $status; Ok = -not $failed; Code = $code; ETag = $etag; Text = $text }
        } catch {
            if ($attempt -lt 4) { Start-Sleep -Seconds (2 * $attempt); continue }
            throw "R2 at $Endpoint can't be reached: $($_.Exception.InnerException.Message ?? $_.Exception.Message)"
        } finally { $request.Dispose() }
    }
}

function Format-S3Error($r) {
    $message = if ($r.Text -match '<Message>([^<]*)</Message>') { $Matches[1] }
    "HTTP $($r.Status) $($r.Code) $message".Trim()
}

# Stops with the right exit code when R2 refuses the keys or doesn't know the bucket.
function Assert-Access($r) {
    if ($r.Status -in 401, 403 -or $r.Code -in 'InvalidAccessKeyId', 'SignatureDoesNotMatch', 'AccessDenied', 'Unauthorized') {
        Fail 4 "R2 refused the API keys ($(Format-S3Error $r)). The token may be revoked, expired or not allowed this bucket; the user makes a new one with Object Read & Write on it: references/r2-setup.md."
    }
    if ($r.Code -eq 'NoSuchBucket') { Fail 5 "R2 has no bucket '$Bucket' in this account. Check POSH_R2_BUCKET and POSH_R2_ACCOUNT_ID." }
}

# Uploads one file with its headers: in one request, or in parts when it's big.
function Send-File($f) {
    $headers = @{ 'Content-Type' = $f.Type; 'Cache-Control' = $f.Cache }
    if ($f.Encoding) { $headers['Content-Encoding'] = $f.Encoding }
    if ($f.Size -le $multipartAbove) {
        $r = Invoke-S3 PUT $f.Key -Body ([IO.File]::ReadAllBytes($f.Path)) -Headers $headers
        Assert-Access $r
        if (-not $r.Ok) { throw (Format-S3Error $r) }
        return
    }
    $r = Invoke-S3 POST $f.Key -Query @{ uploads = '' } -Headers $headers
    Assert-Access $r
    if (-not $r.Ok -or $r.Text -notmatch '<UploadId>([^<]+)</UploadId>') { throw "starting the multipart upload: $(Format-S3Error $r)" }
    $uploadId = $Matches[1]
    $parts = [Text.StringBuilder]::new('<CompleteMultipartUpload>')
    $stream = [IO.File]::OpenRead($f.Path)
    try {
        $count = [math]::Ceiling($f.Size / $partSize)
        $buffer = [byte[]]::new($partSize)
        for ($n = 1; $n -le $count; $n++) {
            $read = 0
            while ($read -lt $partSize) {
                $got = $stream.Read($buffer, $read, $partSize - $read)
                if ($got -eq 0) { break }
                $read += $got
            }
            $chunk = $buffer
            if ($read -lt $partSize) {
                $chunk = [byte[]]::new($read)  # the last part; Array.Copy, as slicing a byte[] in PowerShell is slow
                [Array]::Copy($buffer, $chunk, $read)
            }
            $r = Invoke-S3 PUT $f.Key -Query @{ partNumber = "$n"; uploadId = $uploadId } -Body $chunk
            if (-not $r.Ok -or -not $r.ETag) { throw "part $n of ${count}: $(Format-S3Error $r)" }
            [void]$parts.Append("<Part><PartNumber>$n</PartNumber><ETag>$([Security.SecurityElement]::Escape($r.ETag))</ETag></Part>")
            Write-Host ("    part {0}/{1}" -f $n, $count)
        }
        [void]$parts.Append('</CompleteMultipartUpload>')
        $r = Invoke-S3 POST $f.Key -Query @{ uploadId = $uploadId } -Body ([Text.Encoding]::UTF8.GetBytes($parts.ToString()))
        if (-not $r.Ok) { throw "completing the multipart upload: $(Format-S3Error $r)" }
    } catch {
        # Abort, so R2 doesn't keep (and bill for) the parts.
        try { Invoke-S3 DELETE $f.Key -Query @{ uploadId = $uploadId } | Out-Null } catch { }
        throw
    } finally { $stream.Dispose() }
}

# 3. What is live now: the bucket's latest.json names the current build and the one before it.
$current = $null
if (-not $DryRun) {
    try { $got = Invoke-S3 GET "$slug/latest.json" } catch { Fail 1 "$_" }
    Assert-Access $got
    if ($got.Ok) {
        try { $current = $got.Text | ConvertFrom-Json }
        catch { Write-Warning "The bucket's $slug/latest.json couldn't be read ($_); nothing will be deleted." }
    } elseif ($got.Status -eq 404) {
        Write-Host "No $slug/latest.json in the bucket yet: a first publish."
    } else {
        Fail 1 "Reading the bucket's $slug/latest.json failed ($(Format-S3Error $got)). Nothing was uploaded."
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
$target = if ($custom) { "$Bucket at $Endpoint" } else { $Bucket }
$size = [math]::Round(($files | Measure-Object Size -Sum).Sum / 1MB, 1)
Write-Host "Publishing $($latest.title) build $id to $target/$slug/ ($($files.Count) files, $size MB)"
if ($sameBuild) { Write-Host "  build $id is already in the bucket: only latest.json is uploaded" }
foreach ($f in $files) {
    if ($sameBuild) { break }
    $line = "  {0,-48} {1}{2}" -f $f.Rel, $f.Type, $(if ($f.Encoding) { ", $($f.Encoding)" })
    if ($DryRun) { Write-Host $line; continue }
    try { Send-File $f }
    catch { Fail 1 "Uploading $($f.Rel) failed: $_. Players still get the previous build: fix the cause and publish again." }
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
$liveBytes = [Text.UTF8Encoding]::new($false).GetBytes(($live | ConvertTo-Json -Depth 8) + "`n")
try {
    $result = Invoke-S3 PUT "$slug/latest.json" -Body $liveBytes -Headers @{ 'Content-Type' = 'application/json'; 'Cache-Control' = 'no-cache' }
    if (-not $result.Ok) { throw (Format-S3Error $result) }
} catch {
    Fail 1 "Uploading latest.json failed ($_). The new build is in the bucket but players still get the previous one: publish again."
}

foreach ($rel in $stale) {
    try {
        $result = Invoke-S3 DELETE "$slug/$rel"
        if ($result.Ok) { Write-Host "  deleted $rel (build $($current.previous.build))" }
        else { Write-Warning "Couldn't delete $slug/${rel}: $(Format-S3Error $result)" }
    } catch { Write-Warning "Couldn't delete $slug/${rel}: $_" }
}

# 5. Check what players get: the launcher on the site fetches these cross-origin, so CORS must allow the site.
if ($custom) { Write-Host 'Uploaded to a custom endpoint: the live check is skipped.'; exit 0 }
$base = $PublicBaseUrl.TrimEnd('/') + "/$slug"
$origin = ([Uri]$SiteUrl).GetLeftPart([UriPartial]::Authority)
$problems = @()
# Two clients. HEADs go through one that never decompresses, so the Content-Encoding header the browser sees is
# checked as sent. GETs read bodies, which Cloudflare compresses on the way out (latest.json, the launcher page)
# whatever the object stored, so that client decompresses them as a browser would.
function New-HttpClient([Net.DecompressionMethods]$decompression) {
    $handler = [Net.Http.HttpClientHandler]::new()
    $handler.AutomaticDecompression = $decompression
    $handler.AllowAutoRedirect = $false
    $client = [Net.Http.HttpClient]::new($handler)
    $client.Timeout = [TimeSpan]::FromSeconds(30)
    return $client
}
$rawHttp = New-HttpClient ([Net.DecompressionMethods]::None)
$readHttp = New-HttpClient ([Net.DecompressionMethods]::All)
function Get-Live($url, $method) {
    $request = [Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::new($method), $url)
    $request.Headers.CacheControl = [Net.Http.Headers.CacheControlHeaderValue]::Parse('no-cache')
    if ($method -eq 'HEAD') { $request.Headers.TryAddWithoutValidation('Accept-Encoding', 'br, gzip') | Out-Null }
    $request.Headers.TryAddWithoutValidation('Origin', $origin) | Out-Null
    $client = if ($method -eq 'GET') { $readHttp } else { $rawHttp }
    try {
        $response = $client.SendAsync($request).GetAwaiter().GetResult()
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
