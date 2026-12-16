<#
.SYNOPSIS
  Check that this machine has the tools agents and developers use on a Posh Games repository.

.DESCRIPTION
  Run from anywhere in the game repository. Prints each tool as ok or MISSING with its install command, and exits 1
  if anything is missing. Groups: core (always), art (when art-pipeline.json exists, or -Art), media, gpu, code.
  The game-skills-setup skill says what each tool is for.

.EXAMPLE
  pwsh .agents/skills/game-skills-setup/scripts/check-prereqs.ps1
  pwsh .agents/skills/game-skills-setup/scripts/check-prereqs.ps1 -Skip gpu,media
#>
param(
    [switch]$Art,
    [string[]]$Skip = @()
)

$ErrorActionPreference = 'Continue'
$missing = 0

function Report($name, $ok, $detail, $fix) {
    if ($ok) {
        Write-Host ("  ok       {0,-26} {1}" -f $name, $detail)
    } else {
        Write-Host ("  MISSING  {0,-26} install: {1}" -f $name, $fix) -ForegroundColor Yellow
        $script:missing++
    }
}

function Find-Exe($name, [string[]]$extra = @()) {
    $cmd = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    foreach ($p in $extra) { if ($p -and (Test-Path $p)) { return $p } }
    return $null
}

# The repository root, and the Unity project (the root or one child folder).
$root = (git rev-parse --show-toplevel 2>$null)
if (-not $root) { $root = (Get-Location).Path }
$unityProject = if (Test-Path "$root/ProjectSettings/ProjectVersion.txt") { $root } else {
    (Get-ChildItem -LiteralPath $root -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'ProjectSettings/ProjectVersion.txt') } | Select-Object -First 1).FullName
}
if (-not $Art -and (Test-Path "$root/art-pipeline.json")) { $Art = $true }

Write-Host "Prerequisites for $(Split-Path $root -Leaf)"

Write-Host "core"
if ($unityProject) {
    $v = (Select-String "$unityProject/ProjectSettings/ProjectVersion.txt" -Pattern '^m_EditorVersion: (.+)$').Matches[0].Groups[1].Value.Trim()
    $unityEditor = "C:\Program Files\Unity\Hub\Editor\$v\Editor\Unity.exe"
    Report "Unity $v" (Test-Path $unityEditor) $unityEditor "Unity Hub, editor $v (with the build support modules the game targets)"
} else {
    Report "Unity project" $false "" "no ProjectSettings/ProjectVersion.txt found in the repository"
}
Report "git" (Find-Exe git) (Find-Exe git) "winget install Git.Git"
$lfs = (git lfs version 2>$null)
Report "git-lfs" ($LASTEXITCODE -eq 0 -and $lfs) $lfs "winget install GitHub.GitLFS, then git lfs install"
Report "gh" (Find-Exe gh) (Find-Exe gh) "winget install GitHub.cli"
Report "pwsh 7" ($PSVersionTable.PSVersion.Major -ge 7) "PowerShell $($PSVersionTable.PSVersion)" "winget install Microsoft.PowerShell"
Report "node" (Find-Exe node) (Find-Exe node) "winget install OpenJS.NodeJS.LTS"
Report "dotnet SDK" (Find-Exe dotnet) (Find-Exe dotnet) "winget install Microsoft.DotNet.SDK.10"
$py = Find-Exe python
Report "python" $py $py "winget install Python.Python.3.13"

if ($Art -and 'art' -notin $Skip) {
    Write-Host "art"
    Report "uv (Blender MCP)" (Find-Exe uvx) (Find-Exe uvx) "winget install astral-sh.uv"
    $blender = Find-Exe blender (Get-ChildItem "C:\Program Files\Blender Foundation\*\blender.exe" -ErrorAction SilentlyContinue | Select-Object -Last 1 -ExpandProperty FullName)
    Report "Blender" $blender $blender "winget install BlenderFoundation.Blender"
}

if ('media' -notin $Skip) {
    Write-Host "media"
    if ($py) {
        $pil = & $py -c "import PIL, numpy; print('Pillow', PIL.__version__, 'numpy', numpy.__version__)" 2>$null
        Report "Pillow + numpy" ($LASTEXITCODE -eq 0) $pil "python -m pip install --user pillow numpy"
    }
    Report "odiff" (Find-Exe odiff) (Find-Exe odiff) "npm i -g odiff-bin"
    $ff = Find-Exe ffmpeg @("$env:LOCALAPPDATA\Microsoft\WinGet\Links\ffmpeg.exe")
    if (-not $ff) {
        # winget's PATH alias reaches only new shells; fall back to the package folder.
        $ff = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Gyan.FFmpeg*\*\bin\ffmpeg.exe" -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty FullName
    }
    Report "ffmpeg" $ff $ff "winget install Gyan.FFmpeg"
}

if ('gpu' -notin $Skip) {
    Write-Host "gpu"
    $rd = Find-Exe renderdoccmd @("C:\Program Files\RenderDoc\renderdoccmd.exe")
    Report "RenderDoc" $rd $rd "winget install BaldurKarlsson.RenderDoc"
}

if ('code' -notin $Skip) {
    Write-Host "code"
    Report "csharp-ls" (Find-Exe csharp-ls) (Find-Exe csharp-ls) "dotnet tool install --global csharp-ls"
    $unityCli = Find-Exe unity @("$env:LOCALAPPDATA\Unity\bin\unity.exe")
    Report "Unity CLI" $unityCli $unityCli "irm https://unity.com/install.ps1 | iex"
    if ($unityProject) {
        $manifest = Get-Content "$unityProject/Packages/manifest.json" -Raw
        foreach ($pkg in 'com.unity.pipeline', 'com.unity.ai.assistant') {
            Report $pkg ($manifest -match [regex]::Escape("`"$pkg`"")) "in Packages/manifest.json" "add it to Packages/manifest.json (unity-editor skill)"
        }
    }
}

Write-Host "skills"
$agentSkills = @(Get-ChildItem "$root/.agents/skills" -Directory -ErrorAction SilentlyContinue).Name
$linked = @(Get-ChildItem "$root/.claude/skills" -Directory -ErrorAction SilentlyContinue).Name
$unlinked = @($agentSkills | Where-Object { $_ -notin $linked })
Report ".claude/skills links" ($agentSkills.Count -gt 0 -and $unlinked.Count -eq 0) "$($linked.Count) linked" `
    "pwsh .agents/skills/game-skills-setup/scripts/Link-AgentSkills.ps1$(if ($unlinked.Count) { " (missing: $($unlinked -join ', '))" })"

Write-Host ""
if ($missing -gt 0) {
    Write-Host "$missing missing. Install them, or tell the user which ones and what they block." -ForegroundColor Yellow
    exit 1
}
Write-Host "Everything is installed."
exit 0
