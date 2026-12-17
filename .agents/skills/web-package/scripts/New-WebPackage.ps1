<#
.SYNOPSIS
  Package a game's Unity web (WebGL/WebAssembly) release build for posh.games hosting (web-package skill).

.DESCRIPTION
  Takes the release web build (BuildCommands.ReleaseWeb, Brotli compressed) and writes the folder the r2-publish
  skill uploads to <bucket>/<slug>/, laid out exactly as it is in the bucket:

    Builds/WebPackage/<slug>/
      latest.json                       which build is current, and the loader settings for it
      build/<id>.loader.js
      build/<id>.framework.js.br
      build/<id>.wasm.br
      build/<id>.data.br
      streaming/<id>/...                StreamingAssets, when the build has any

  <id> is a hash of the build's files, so a build's files never change once published and can be cached forever.
  Players open the launcher on the landing site (https://posh.games/play/<slug>/), which reads latest.json and loads
  the files it names: publishing a new build changes latest.json only, never the landing site.

  Players' saves don't depend on these names: Unity derives Application.persistentDataPath from the launcher page's
  address, which stays the same from build to build.

  Unity's index.html and TemplateData are not packaged: the landing site's launcher replaces them. The product and
  company names are read from the build's index.html for the loader.

  Refuses a build that is not Brotli compressed, has decompression fallback on, carries the development control port,
  or has Unity's do-not-ship folders.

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
    [string]$RepositoryRoot
)

$ErrorActionPreference = 'Stop'

function Find-Root {
    $dir = Get-Item -LiteralPath (Get-Location).Path
    while ($dir) {
        if (Test-Path -LiteralPath (Join-Path $dir.FullName 'game-manifest.json')) { return $dir.FullName }
        $dir = $dir.Parent
    }
    throw 'No game-manifest.json here or above. Write one first (game-manifest skill): the package takes its slug and version from it.'
}

function Write-Text($path, $text) {
    [IO.File]::WriteAllText($path, ($text -replace "`r`n", "`n").TrimEnd("`n") + "`n", [Text.UTF8Encoding]::new($false))
}

# Brotli-decompress a file and report whether its bytes contain an ASCII string.
function Test-BrotliContains($path, $text) {
    $in = [IO.File]::OpenRead($path)
    try {
        $brotli = [IO.Compression.BrotliStream]::new($in, [IO.Compression.CompressionMode]::Decompress)
        $out = [IO.MemoryStream]::new()
        $brotli.CopyTo($out)
        # Latin-1 maps each byte to one char, so a plain string search finds the bytes of an ASCII text.
        return [Text.Encoding]::Latin1.GetString($out.GetBuffer(), 0, [int]$out.Length).Contains($text)
    } finally { $in.Dispose() }
}

# A string setting from Unity's index.html (companyName: "Posh Games"), or $null.
function Get-TemplateSetting($html, $name) {
    $m = [regex]::Match($html, [regex]::Escape($name) + '\s*:\s*"((?:[^"\\]|\\.)*)"')
    if ($m.Success) { return ConvertFrom-Json ('"' + $m.Groups[1].Value + '"') }
    return $null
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

# 1. The manifest must be valid: the slug names the game's folder on R2 and its page on the site.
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
if ($loader.Count -ne 1) { throw "Expected one *.loader.js in $buildDir, found $($loader.Count). Build into an empty folder (and turn off Name Files As Hashes)." }
$old = $loader[0].Name.Substring(0, $loader[0].Name.Length - '.loader.js'.Length)
foreach ($part in 'framework.js', 'wasm', 'data') {
    if (Test-Path -LiteralPath (Join-Path $buildDir "$old.$part.br")) { continue }
    if (Test-Path -LiteralPath (Join-Path $buildDir "$old.$part")) {
        throw "Build/$old.$part is not compressed. Set Player Settings > Web > Publishing Settings > Compression Format to Brotli and build again."
    }
    throw "Build/$old.$part.br is missing. Is this a complete Unity web build? (Name Files As Hashes must be off.)"
}
$stray = @($files | Where-Object { -not $_.Name.StartsWith("$old.") })
if ($stray) { throw "Build/ has files not named $old.*: $($stray.Name -join ', '). Build into an empty folder." }
if (Test-BrotliContains (Join-Path $buildDir "$old.data.br") 'Control port open on') {
    throw 'This build has the development control port compiled in. Package a release build (ReleaseWeb), made without the control define.'
}
$streamingDir = Join-Path $web 'StreamingAssets'
$streamingFiles = @(if (Test-Path -LiteralPath $streamingDir) { Get-ChildItem -LiteralPath $streamingDir -File -Recurse | Sort-Object FullName })

# 3. The build id: a hash of every file the build serves, so a changed build never reuses an old one's names.
$sha = [Security.Cryptography.IncrementalHash]::CreateHash([Security.Cryptography.HashAlgorithmName]::SHA256)
$hashed = @($files | Sort-Object { $_.Name.Substring($old.Length) } | ForEach-Object { [pscustomobject]@{ Name = 'Build/' + $_.Name.Substring($old.Length); Path = $_.FullName } }) +
    @($streamingFiles | ForEach-Object { [pscustomobject]@{ Name = 'StreamingAssets/' + [IO.Path]::GetRelativePath($streamingDir, $_.FullName).Replace('\', '/'); Path = $_.FullName } })
foreach ($h in $hashed) {
    $sha.AppendData([Text.Encoding]::UTF8.GetBytes($h.Name + "`n"))
    $sha.AppendData([IO.File]::ReadAllBytes($h.Path))
}
$id = ([Convert]::ToHexString($sha.GetHashAndReset())).ToLowerInvariant().Substring(0, 16)

# 4. Stage the package in a fresh folder, then swap it in.
$out = [IO.Path]::GetFullPath((Join-Path $OutputDir $slug))
$stage = "$out.tmp"
if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $stage 'build') | Out-Null
try {
    foreach ($f in $files) {
        Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $stage ('build/' + $id + $f.Name.Substring($old.Length)))
    }
    $streaming = $null
    if ($streamingFiles) {
        $streaming = "streaming/$id"
        Copy-Item -LiteralPath $streamingDir -Destination (Join-Path $stage $streaming) -Recurse
    }

    $html = Get-Content -LiteralPath (Join-Path $web 'index.html') -Raw
    $productName = Get-TemplateSetting $html 'productName'
    $companyName = Get-TemplateSetting $html 'companyName'
    $productVersion = Get-TemplateSetting $html 'productVersion'
    if (-not $productName -or -not $companyName) {
        Write-Warning "The build's index.html doesn't set productName and companyName (a custom WebGL template?). Using the manifest's title and publisher; Unity names the save folder after them, so keep them stable."
        if (-not $productName) { $productName = $manifest.title }
        if (-not $companyName) { $companyName = $manifest.publisher ?? 'Posh Games' }
    }
    if ($manifest.version -and $productVersion -and $productVersion -ne $manifest.version) {
        Write-Warning "The build is version $productVersion but game-manifest.json says $($manifest.version). Set the version with the game-version skill and rebuild."
    }

    $unityVersion = if ($unityProject) {
        (Select-String -LiteralPath (Join-Path $unityProject 'ProjectSettings/ProjectVersion.txt') -Pattern '^m_EditorVersion: (.+)$').Matches[0].Groups[1].Value.Trim()
    }
    $packaged = @(Get-ChildItem -LiteralPath $stage -File -Recurse | ForEach-Object { [IO.Path]::GetRelativePath($stage, $_.FullName).Replace('\', '/') } | Sort-Object)
    $latest = [ordered]@{
        slug           = $slug
        title          = $manifest.title
        build          = $id
        version        = $manifest.version
        prerelease     = [bool]$manifest.prerelease
        productName    = $productName
        companyName    = $companyName
        productVersion = $productVersion
        unityVersion   = $unityVersion
        packaged       = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
        size           = [long](Get-ChildItem -LiteralPath $stage -File -Recurse | Measure-Object Length -Sum).Sum
        loader         = "build/$id.loader.js"
        framework      = "build/$id.framework.js.br"
        code           = "build/$id.wasm.br"
        data           = "build/$id.data.br"
        streamingAssets = $streaming
        files          = [object[]]$packaged
    }
    Write-Text (Join-Path $stage 'latest.json') ($latest | ConvertTo-Json -Depth 8)

    if (Test-Path -LiteralPath $out) { Remove-Item -LiteralPath $out -Recurse -Force }
    Move-Item -LiteralPath $stage -Destination $out
} catch {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    throw
}

# 5. Report.
Write-Host "Packaged $($manifest.title) ($slug), build $id, at $out"
$total = 0
foreach ($f in Get-ChildItem -LiteralPath $out -File -Recurse | Sort-Object FullName) {
    $total += $f.Length
    Write-Host ("  {0,10:N0} KB  {1}" -f [math]::Ceiling($f.Length / 1KB), [IO.Path]::GetRelativePath($out, $f.FullName).Replace('\', '/'))
}
Write-Host ("  {0,10:N1} MB  in all" -f ($total / 1MB))
Write-Host ""
Write-Host "Try it:   python $(Join-Path $PSScriptRoot 'serve_web.py') `"$out`"   (then http://127.0.0.1:8080/play/$slug/)"
Write-Host "Publish:  r2-publish skill (only when the user asks)"
