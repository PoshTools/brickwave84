<#
.SYNOPSIS
  Link every skill in .agents/skills/ into .claude/skills/ for Claude Code.

.DESCRIPTION
  Skills are committed once, in .agents/skills/ (read by Codex, Copilot, Cursor and other agents). Claude Code reads
  .claude/skills/, so each skill gets a directory junction there. The junctions are local: .claude/skills/ is not
  committed. Run after cloning, in every new git worktree, and after adding a skill. Existing links are kept.

.EXAMPLE
  pwsh .agents/skills/game-skills-setup/scripts/Link-AgentSkills.ps1
#>
param([string]$RepositoryRoot)

$ErrorActionPreference = 'Stop'
$root = if ($RepositoryRoot) { (Resolve-Path -LiteralPath $RepositoryRoot).Path } else { (git rev-parse --show-toplevel 2>$null) }
if (-not $root) { $root = (Get-Location).Path }
$source = Join-Path $root '.agents/skills'
$target = Join-Path $root '.claude/skills'
if (-not (Test-Path -LiteralPath $source)) { Write-Host "No .agents/skills in $root."; exit 1 }

New-Item -ItemType Directory -Force -Path $target | Out-Null
$made = 0
foreach ($skill in Get-ChildItem -LiteralPath $source -Directory) {
    $link = Join-Path $target $skill.Name
    if (Test-Path -LiteralPath $link) { continue }
    New-Item -ItemType Junction -Path $link -Target $skill.FullName | Out-Null
    $made++
}
# Links whose skill was removed.
foreach ($link in Get-ChildItem -LiteralPath $target -Directory) {
    if ($link.LinkType -eq 'Junction' -and -not (Test-Path -LiteralPath (Join-Path $source $link.Name))) {
        [IO.Directory]::Delete($link.FullName)
        Write-Host "Removed the link to the missing skill $($link.Name)."
    }
}
Write-Host "Linked $made new skill(s); $(@(Get-ChildItem -LiteralPath $target -Directory).Count) in .claude/skills."
