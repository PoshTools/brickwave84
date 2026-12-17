<#
.SYNOPSIS
  Package a game's Unity web (WebGL/WebAssembly) release build for posh.games hosting (web-package skill).

.DESCRIPTION
  Takes the release web build (BuildCommands.ReleaseWeb, Brotli compressed) and game-manifest.json, and writes the
  folder the r2-publish skill uploads:

    Builds/WebPackage/<slug>/
      game.json                 game-manifest.json for the site, with media paths pointing into this folder
      cover.webp
      icon.webp                 only when the manifest has an icon
      screenshots/screenshot1.webp ...
      web/index.html
      web/Build/Game.loader.js, Game.framework.js.br, Game.wasm.br, Game.data.br
      web/TemplateData/...

  Unity names the files in Build/ after the build folder ("Web.wasm.br"); they are renamed to Game.* and index.html
  is updated to match, so every game has the same layout. index.html also gets <base href="/<slug>/web/"> and an
  absolute StreamingAssets URL, so the same page works at https://play.posh.games/<slug>.

  Refuses a build that is not Brotli compressed, has decompression fallback on, carries the development control port,
  or has Unity's do-not-ship folders.

  Needs ffmpeg (with libwebp) to make the .webp images, and Python to run the game-manifest validator.

.EXAMPLE
  pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1 -BuildPlayer
  pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1 -WebBuildDir Builds/Release/Web
#>
param(
    # Build the release web player first (BuildCommands.ReleaseWeb, through the unity-batch skill).
    [switch]$BuildPlayer,
    # The Unity web build folder (holds index.html and Build/). Default: Builds/Release/Web in the Unity project.
    [string]$WebBuildDir,
    # Where the package folder goes. Default: Builds/WebPackage at the repository root.
    [string]$OutputDir,
    [string]$RepositoryRoot,
    # Base name of the files in web/Build. Keep the default: the hosting layout expects Game.*.
    [string]$BuildName = 'Game',
    [ValidateRange(1, 100)] [int]$WebpQuality = 85
)

$ErrorActionPreference = 'Stop'

function Find-Root {
    $dir = Get-Item -LiteralPath (Get-Location).Path
    while ($dir) {
        if (Test-Path -LiteralPath (Join-Path $dir.FullName 'game-manifest.json')) { return $dir.FullName }
        $dir = $dir.Parent
    }
    throw 'No game-manifest.json here or above. Write one first (game-manifest skill): the package is built from it.'
}

function Find-Ffmpeg {
    $cmd = Get-Command ffmpeg -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    # winget's PATH alias reaches only new shells; fall back to the package folder.
    $hit = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Gyan.FFmpeg*\*\bin\ffmpeg.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty FullName
    if ($hit) { return $hit }
    throw 'ffmpeg is not installed (it makes the .webp images): winget install Gyan.FFmpeg, then open a new shell.'
}

function Write-Text($path, $text) {
    [IO.File]::WriteAllText($path, ($text -replace "`r`n", "`n").TrimEnd("`n") + "`n", [Text.UTF8Encoding]::new($false))
}

# Brotli-decompress a file and report whether its bytes contain a UTF-8 string.
function Test-BrotliContains($path, $text) {
    $in = [IO.File]::OpenRead($path)
    try {
        $brotli = [IO.Compression.BrotliStream]::new($in, [IO.Compression.CompressionMode]::Decompress)
        $out = [IO.MemoryStream]::new()
        $brotli.CopyTo($out)
        # Latin-1 maps each byte to one char, so a plain string search finds the UTF-8 bytes of an ASCII text.
        return [Text.Encoding]::Latin1.GetString($out.GetBuffer(), 0, [int]$out.Length).Contains($text)
    } finally { $in.Dispose() }
}

$root = if ($RepositoryRoot) { (Resolve-Path -LiteralPath $RepositoryRoot).Path } else { Find-Root }
$manifestPath = Join-Path $root 'game-manifest.json'
if (-not (Test-Path -LiteralPath $manifestPath)) { throw "No game-manifest.json in $root (game-manifest skill)." }

# The Unity project may be the repository root or a child folder.
$unityProject = if (Test-Path (Join-Path $root 'ProjectSettings/ProjectVersion.txt')) { $root } else {
    (Get-ChildItem -LiteralPath $root -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'ProjectSettings/ProjectVersion.txt') } | Select-Object -First 1).FullName
}
if (-not $WebBuildDir) {
    if (-not $unityProject) { throw "No Unity project (ProjectSettings/ProjectVersion.txt) under $root. Pass -WebBuildDir." }
    $WebBuildDir = Join-Path $unityProject 'Builds/Release/Web'
}
if (-not $OutputDir) { $OutputDir = Join-Path $root 'Builds/WebPackage' }

# 1. The manifest must be valid: game.json is made from it and the site trusts it.
$validator = Join-Path $PSScriptRoot '../../game-manifest/scripts/validate_manifest.py'
if (Test-Path -LiteralPath $validator) {
    $python = (Get-Command python, py -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    if (-not $python) { throw 'Python is not installed, so game-manifest.json cannot be checked: winget install Python.Python.3.13' }
    & $python $validator $manifestPath
    if ($LASTEXITCODE -ne 0) { throw 'game-manifest.json has errors (above). Fix them first (game-manifest skill).' }
} else {
    Write-Warning 'The game-manifest skill is not installed, so game-manifest.json is not validated.'
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$slug = $manifest.slug
if ($slug -notmatch '^[a-z0-9]+(-[a-z0-9]+)*$') { throw "game-manifest.json slug '$slug' must be lowercase letters, digits and dashes." }

# 2. The release web build.
if ($BuildPlayer) {
    if ($PSBoundParameters.ContainsKey('WebBuildDir')) { throw '-BuildPlayer builds to Builds/Release/Web; leave out -WebBuildDir.' }
    $batch = Join-Path $PSScriptRoot '../../unity-batch/scripts/unity-batch.ps1'
    if (-not (Test-Path -LiteralPath $batch)) { throw 'The unity-batch skill is not installed next to this one.' }
    $hit = Get-ChildItem -LiteralPath (Join-Path $unityProject 'Assets') -Recurse -Filter *.cs |
        Select-String -Pattern 'static\s+void\s+ReleaseWeb\s*\(\s*\)' -List | Select-Object -First 1
    if (-not $hit) { throw 'No static ReleaseWeb() under Assets: add it from the unity-batch skill''s templates/BuildCommands.cs.' }
    $text = Get-Content -LiteralPath $hit.Path -Raw
    $ns = [regex]::Match($text, '(?m)^\s*namespace\s+([\w.]+)').Groups[1].Value
    $class = [regex]::Match($text, '(?m)\bclass\s+(\w+)').Groups[1].Value
    $method = (@($ns, $class, 'ReleaseWeb') | Where-Object { $_ }) -join '.'
    & pwsh -NoProfile -File $batch -Mode build -Method $method -ProjectPath $unityProject
    if ($LASTEXITCODE -ne 0) { throw "The release web build failed (exit $LASTEXITCODE)." }
}

$web = [IO.Path]::GetFullPath($WebBuildDir)
if (-not (Test-Path -LiteralPath (Join-Path $web 'index.html'))) { throw "No web build at $web (no index.html). Pass -BuildPlayer or -WebBuildDir." }
$buildDir = Join-Path $web 'Build'
if (-not (Test-Path -LiteralPath $buildDir)) { throw "No Build folder in ${web}: is this a Unity web build?" }

$doNotShip = Get-ChildItem -LiteralPath $web -Directory -Recurse |
    Where-Object { $_.Name -like '*_BackUpThisFolder_ButDontShipItWithYourGame' -or $_.Name -like '*_DoNotShip' }
if ($doNotShip) { throw "Unity debug folders in the build: $($doNotShip.Name -join ', '). Use a release build (ReleaseWeb removes them)." }

$files = Get-ChildItem -LiteralPath $buildDir -File
if ($files | Where-Object Extension -eq '.unityweb') {
    throw 'The build uses decompression fallback (.unityweb files). Turn it off: Player Settings > Web > Publishing Settings > Decompression Fallback. posh.games serves the files with Content-Encoding: br instead.'
}
if ($files | Where-Object Extension -eq '.gz') {
    throw 'The build is gzip compressed. Set Player Settings > Web > Publishing Settings > Compression Format to Brotli and build again.'
}
$loader = @($files | Where-Object Name -like '*.loader.js')
if ($loader.Count -ne 1) { throw "Expected one *.loader.js in $buildDir, found $($loader.Count). Build into an empty folder." }
$old = $loader[0].Name.Substring(0, $loader[0].Name.Length - '.loader.js'.Length)
foreach ($part in 'framework.js', 'wasm', 'data') {
    if (Test-Path -LiteralPath (Join-Path $buildDir "$old.$part.br")) { continue }
    if (Test-Path -LiteralPath (Join-Path $buildDir "$old.$part")) {
        throw "Build/$old.$part is not compressed. Set Player Settings > Web > Publishing Settings > Compression Format to Brotli and build again."
    }
    throw "Build/$old.$part.br is missing. Is this a complete Unity web build?"
}
if (Test-BrotliContains (Join-Path $buildDir "$old.data.br") 'Control port open on') {
    throw 'This build has the development control port compiled in. Package a release build (ReleaseWeb), made without the control define.'
}

# 3. Stage the package in a fresh folder, then swap it in.
$out = [IO.Path]::GetFullPath((Join-Path $OutputDir $slug))
$stage = "$out.tmp"
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    Copy-Item -LiteralPath $web -Destination (Join-Path $stage 'web') -Recurse

    # Build/<old>.* -> Build/Game.*, and index.html to match.
    $stagedBuild = Join-Path $stage 'web/Build'
    if ($old -cne $BuildName) {
        foreach ($f in Get-ChildItem -LiteralPath $stagedBuild -File | Where-Object { $_.Name.StartsWith("$old.") }) {
            Rename-Item -LiteralPath $f.FullName -NewName ($BuildName + $f.Name.Substring($old.Length))
        }
    }
    $index = Join-Path $stage 'web/index.html'
    $html = Get-Content -LiteralPath $index -Raw
    $html = [regex]::Replace($html, '(?<=[/"''])' + [regex]::Escape($old) + '(?=\.(loader\.js|framework\.js|wasm|data|symbols\.json))', $BuildName)
    foreach ($name in "$BuildName.loader.js", "$BuildName.framework.js.br", "$BuildName.wasm.br", "$BuildName.data.br") {
        if (-not $html.Contains($name)) { throw "index.html doesn't name Build/$name after renaming. Does the WebGL template spell out the file names (as Unity's Default and Minimal templates do)?" }
        if (-not (Test-Path -LiteralPath (Join-Path $stagedBuild $name))) { throw "Build/$name is missing after renaming." }
    }
    # The page is served at https://play.posh.games/<slug> as well as at <slug>/web/index.html (r2-publish uploads
    # it under both keys). <base> makes its relative links resolve to /<slug>/web/ from either place. Unity's loader
    # resolves streamingAssetsUrl against the page URL rather than <base>, so that one becomes absolute.
    $webRoot = "/$slug/web/"
    if ($html -match '(?i)<base[\s>]') { throw 'index.html already has a <base> element. Remove it from the WebGL template: the package sets its own.' }
    $head = [regex]::new('(?i)<head(\s[^>]*)?>')
    if (-not $head.IsMatch($html)) { throw 'index.html has no <head> element to put <base> in.' }
    $html = $head.Replace($html, "`$0`n    <base href=`"$webRoot`">", 1)
    $streaming = [regex]::new('(streamingAssetsUrl\s*:\s*)"StreamingAssets"')
    if ($streaming.IsMatch($html)) {
        $html = $streaming.Replace($html, "`$1`"$($webRoot)StreamingAssets`"", 1)
    } elseif (Test-Path -LiteralPath (Join-Path $stage 'web/StreamingAssets')) {
        throw 'The build has StreamingAssets but index.html has no streamingAssetsUrl: "StreamingAssets" to make absolute. Use a template that sets it, as Unity''s Default and Minimal do.'
    }
    Write-Text $index $html

    # Images: cover, icon and screenshots as WebP.
    $ffmpeg = $null
    function Convert-Image($from, $to, $what) {
        if ($from -match '^https?://') { throw "$what is a URL ($from). Save the image under docs/media/ and point game-manifest.json at the file." }
        $src = Join-Path $root $from
        if (-not (Test-Path -LiteralPath $src)) { throw "$what $from does not exist." }
        $dest = Join-Path $stage $to
        New-Item -ItemType Directory -Path (Split-Path $dest) -Force | Out-Null
        if ([IO.Path]::GetExtension($src) -eq '.webp') { Copy-Item -LiteralPath $src -Destination $dest; return }
        if (-not $script:ffmpeg) { $script:ffmpeg = Find-Ffmpeg }
        & $script:ffmpeg -hide_banner -loglevel error -y -i $src -frames:v 1 -c:v libwebp -quality $WebpQuality $dest
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $dest)) { throw "ffmpeg could not convert $from to WebP (does this ffmpeg have libwebp?)." }
    }

    $media = $manifest.media
    if (-not $media -or -not $media.cover) { throw 'game-manifest.json has no media.cover. The package needs cover.webp: add a 16:9 cover (game-manifest skill).' }
    Convert-Image $media.cover 'cover.webp' 'media.cover'
    $icon = $null
    if ($media.icon) { Convert-Image $media.icon 'icon.webp' 'media.icon'; $icon = 'icon.webp' }
    $shots = [Collections.Generic.List[string]]::new()
    $n = 0
    foreach ($s in @($media.screenshots)) {
        if (-not $s) { continue }
        $n++
        Convert-Image $s "screenshots/screenshot$n.webp" "media.screenshots[$($n - 1)]"
        $shots.Add("screenshots/screenshot$n.webp")
    }
    if ($n -eq 0) { Write-Warning 'game-manifest.json has no screenshots; the package has none.' }

    # game.json: the manifest as players' pages see it, with paths into this folder. The repository URL and the
    # editor schema link are left out: the file is public, and the repositories are private.
    $webFiles = @(Get-ChildItem -LiteralPath (Join-Path $stage 'web') -File -Recurse | ForEach-Object {
        [IO.Path]::GetRelativePath($stage, $_.FullName).Replace('\', '/')
    } | Sort-Object)
    $webSize = (Get-ChildItem -LiteralPath (Join-Path $stage 'web') -File -Recurse | Measure-Object Length -Sum).Sum
    $game = [ordered]@{}
    foreach ($p in $manifest.PSObject.Properties) {
        if ($p.Name -in '$schema', 'repository') { continue }
        $game[$p.Name] = $p.Value
    }
    $game.media = [ordered]@{
        cover       = 'cover.webp'
        icon        = $icon
        screenshots = [object[]]$shots.ToArray()
        trailer     = $media.trailer
    }
    $unityVersion = if ($unityProject) {
        (Select-String -LiteralPath (Join-Path $unityProject 'ProjectSettings/ProjectVersion.txt') -Pattern '^m_EditorVersion: (.+)$').Matches[0].Groups[1].Value.Trim()
    }
    $game.web = [ordered]@{
        entry        = 'web/index.html'
        buildName    = $BuildName
        compression  = 'br'
        size         = [long]$webSize
        unityVersion = $unityVersion
        packaged     = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        files        = [object[]]$webFiles
    }
    Write-Text (Join-Path $stage 'game.json') ($game | ConvertTo-Json -Depth 32)

    if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force }
    Move-Item -LiteralPath $stage -Destination $out
} catch {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    throw
}

# 4. Report.
Write-Host "Packaged $($manifest.title) ($slug) at $out"
$total = 0
foreach ($f in Get-ChildItem -LiteralPath $out -File -Recurse | Sort-Object FullName) {
    $total += $f.Length
    Write-Host ("  {0,10:N0} KB  {1}" -f [math]::Ceiling($f.Length / 1KB), [IO.Path]::GetRelativePath($out, $f.FullName).Replace('\', '/'))
}
Write-Host ("  {0,10:N1} MB  in all" -f ($total / 1MB))
Write-Host ""
Write-Host "Try it:   python $(Join-Path $PSScriptRoot 'serve_web.py') `"$out`"   (then http://127.0.0.1:8080/$slug)"
Write-Host "Publish:  r2-publish skill (only when the user asks)"
