<#
.SYNOPSIS
  Install or update shared skills from PoshTools/game-skills into a game repository.

.DESCRIPTION
  Copies the chosen skills into .agents/skills/<name>/, records the source commit in game-skills-lock.json at the
  repository root, and links them into .claude/skills/ for Claude Code. Commit .agents/skills/ and
  game-skills-lock.json together afterwards; .claude/skills/ stays local.

  A skill folder that exists but isn't in game-skills-lock.json is the game's own (it may share a name with a shared
  skill, such as an older asset-qa). It's left alone unless you pass -Replace, after reading what it has that the
  shared one doesn't.

.EXAMPLE
  pwsh Install-GameSkills.ps1 -Skills all                                    # clones PoshTools/game-skills main
  pwsh Install-GameSkills.ps1 -Skills unity-batch,game-manifest -Source C:\src\game-skills
  pwsh .agents/skills/game-skills-setup/scripts/Install-GameSkills.ps1 -Update   # refresh every installed one
#>
param(
    [string[]]$Skills = @(),
    # Refresh the skills game-skills-lock.json lists.
    [switch]$Update,
    # A local checkout of PoshTools/game-skills. Without it the script clones -Ref into a temporary folder.
    [string]$Source,
    [string]$Ref = 'main',
    [string]$RepositoryRoot,
    # Replace same-named skills that aren't from game-skills (the game's own).
    [switch]$Replace
)

$ErrorActionPreference = 'Stop'
$root = if ($RepositoryRoot) { (Resolve-Path -LiteralPath $RepositoryRoot).Path } else { (git rev-parse --show-toplevel 2>$null) }
if (-not $root) { throw 'Run this inside the game repository, or pass -RepositoryRoot.' }
$lockPath = Join-Path $root 'game-skills-lock.json'
$lock = if (Test-Path -LiteralPath $lockPath) { Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json } else { $null }
$installed = @($lock.skills | ForEach-Object { $_ })

$temp = $null
if (-not $Source) {
    $temp = Join-Path ([IO.Path]::GetTempPath()) "game-skills-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    git clone --quiet --depth 1 --branch $Ref https://github.com/PoshTools/game-skills.git $temp
    if ($LASTEXITCODE -ne 0) { throw 'Could not clone PoshTools/game-skills (it is private: sign in with gh auth login, or pass -Source).' }
    $Source = $temp
}
$Source = (Resolve-Path -LiteralPath $Source).Path
$commit = (git -C $Source rev-parse HEAD).Trim()
$dirty = git -C $Source status --porcelain
$available = @(Get-ChildItem -LiteralPath (Join-Path $Source 'skills') -Directory | Where-Object { Test-Path (Join-Path $_.FullName 'SKILL.md') } | ForEach-Object Name)

try {
    if ($Update) { $Skills = $installed + $Skills }
    if ($Skills -contains 'all') { $Skills = $available }
    $Skills = @($Skills | Select-Object -Unique)
    if (-not $Skills) { throw "Name the skills (-Skills a,b or all), or -Update. Available: $($available -join ', ')" }
    $unknown = @($Skills | Where-Object { $_ -notin $available })
    if ($unknown) { throw "Not in game-skills: $($unknown -join ', '). Available: $($available -join ', ')" }

    $dest = Join-Path $root '.agents/skills'
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $done = @()
    foreach ($name in $Skills) {
        $target = Join-Path $dest $name
        if ((Test-Path -LiteralPath $target) -and $name -notin $installed -and -not $Replace) {
            Write-Warning "$name exists and is the game's own skill: left alone. Compare it with the shared one, then rerun with -Replace."
            continue
        }
        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Recurse -Force }
        Copy-Item -LiteralPath (Join-Path $Source "skills/$name") -Destination $target -Recurse
        Get-ChildItem -LiteralPath $target -Recurse -Directory -Filter __pycache__ | Remove-Item -Recurse -Force
        $done += $name
    }

    $all = @(($installed + $done) | Select-Object -Unique | Sort-Object)
    $record = [ordered]@{
        source = 'PoshTools/game-skills'
        ref = $Ref
        commit = $commit
        updated = (Get-Date -Format 'yyyy-MM-dd')
        skills = $all
    }
    $json = ($record | ConvertTo-Json -Depth 3) -replace "`r`n", "`n"
    [IO.File]::WriteAllText($lockPath, $json + "`n")

    & (Join-Path $Source 'skills/game-skills-setup/scripts/Link-AgentSkills.ps1') -RepositoryRoot $root

    Write-Host "Installed $($done.Count) skill(s) from PoshTools/game-skills@$($commit.Substring(0, 7)): $($done -join ', ')"
    if ($dirty) { Write-Warning "The source checkout has uncommitted changes: the recorded commit doesn't describe them." }
    Write-Host 'Review the diff, then commit .agents/skills/ and game-skills-lock.json together.'
} finally {
    if ($temp -and (Test-Path -LiteralPath $temp)) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
