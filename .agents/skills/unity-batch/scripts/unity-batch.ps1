<#
.SYNOPSIS
  Run a Posh Games Unity project headless: compile check, tests, a player build, or any static editor method.

.DESCRIPTION
  Finds the Unity project (this folder, a parent, or a child folder holding ProjectSettings/ProjectVersion.txt), the
  editor version it uses, and Unity.exe from Unity Hub. Refuses to run while an editor has the project open. Writes
  the log to <project>/Logs/batch-<mode>-<time>.log and prints what matters from it: compile errors, test results,
  licence problems, and for builds the command that starts the game.

  Exit codes: Unity's own (0 success), or 2 = Unity or the project not found, 3 = an editor has the project open,
  4 = no Unity licence, 5 = no build method found, 1 = anything else that failed.

.EXAMPLE
  pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode compile
  pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode test -Platform EditMode -Filter "MyGame.Tests.Scoring"
  pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode build                  # finds a static BuildWindows()
  pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode build -Method MyGame.EditorTools.BuildCommands.BuildLinux
  pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode method -Method MyGame.EditorTools.SceneBuilder.BuildBatch
#>
param(
    [ValidateSet('compile', 'test', 'build', 'method')] [string]$Mode = 'compile',
    [ValidateSet('EditMode', 'PlayMode')] [string]$Platform = 'EditMode',
    # Full name of a static method (Namespace.Class.Method) for -Mode build or method.
    [string]$Method,
    # Test filter (full names or regex, semicolon-separated), for -Mode test.
    [string]$Filter,
    [string]$ProjectPath,
    [string]$UnityPath,
    # Extra arguments passed to Unity as they are (custom arguments your method reads).
    [string[]]$ExtraArgs = @(),
    # Rendering needs the GPU: pass -Graphics for methods that capture images.
    [switch]$Graphics
)

$ErrorActionPreference = 'Stop'

function Find-Project {
    param([string]$Start)
    $marker = 'ProjectSettings/ProjectVersion.txt'
    $dir = Get-Item -LiteralPath $Start
    while ($dir) {
        if (Test-Path -LiteralPath (Join-Path $dir.FullName $marker)) { return $dir.FullName }
        $dir = $dir.Parent
    }
    $children = Get-ChildItem -LiteralPath $Start -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notmatch '^(\.|Library$|Temp$|Logs$|Builds$|node_modules$)' -and (Test-Path (Join-Path $_.FullName $marker)) }
    if (@($children).Count -eq 1) { return $children[0].FullName }
    if (@($children).Count -gt 1) { throw "Several Unity projects under $Start ($($children.Name -join ', ')). Pass -ProjectPath." }
    return $null
}

$project = if ($ProjectPath) { (Resolve-Path -LiteralPath $ProjectPath).Path } else { Find-Project (Get-Location).Path }
if (-not $project -or -not (Test-Path -LiteralPath (Join-Path $project 'Assets'))) {
    Write-Host 'No Unity project found here, above here, or in a child folder. Pass -ProjectPath.'
    exit 2
}

$versionFile = Join-Path $project 'ProjectSettings/ProjectVersion.txt'
$version = (Select-String -LiteralPath $versionFile -Pattern '^m_EditorVersion: (.+)$').Matches[0].Groups[1].Value.Trim()
$unity = if ($UnityPath) { $UnityPath } elseif ($env:UNITY_EXE) { $env:UNITY_EXE } else { "C:\Program Files\Unity\Hub\Editor\$version\Editor\Unity.exe" }
if (-not (Test-Path -LiteralPath $unity)) {
    Write-Host "Unity $version not found at $unity. Install it with Unity Hub, or pass -UnityPath / set UNITY_EXE."
    exit 2
}

# One editor per project: batch mode fails while the editor has it open.
$open = Get-CimInstance Win32_Process -Filter "Name='Unity.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine.IndexOf($project, [StringComparison]::OrdinalIgnoreCase) -ge 0 }
if ($open) {
    Write-Host "An editor has this project open (PID $(@($open.ProcessId) -join ', ')). Close it first (unity-editor skill), or do the work through the editor (Unity MCP / unity CLI)."
    exit 3
}
if (Test-Path -LiteralPath (Join-Path $project 'Temp/UnityLockfile')) {
    Write-Warning 'Temp/UnityLockfile exists but no editor has the project open: a crashed editor left it. Deleting it.'
    Remove-Item -LiteralPath (Join-Path $project 'Temp/UnityLockfile') -Force
}

if ($Mode -eq 'build' -and -not $Method) {
    # Look for the conventional build entry point: a static BuildWindows() (templates/BuildCommands.cs).
    $hits = Get-ChildItem -LiteralPath (Join-Path $project 'Assets') -Recurse -Filter *.cs -ErrorAction SilentlyContinue |
        Select-String -Pattern 'static\s+void\s+BuildWindows\s*\(\s*\)' -List
    foreach ($hit in $hits) {
        $text = Get-Content -LiteralPath $hit.Path -Raw
        $ns = [regex]::Match($text, '(?m)^\s*namespace\s+([\w.]+)').Groups[1].Value
        $class = [regex]::Match($text, '(?m)\bclass\s+(\w+)').Groups[1].Value
        if ($class) { $Method = (@($ns, $class, 'BuildWindows') | Where-Object { $_ }) -join '.'; break }
    }
    if (-not $Method) {
        Write-Host 'No static BuildWindows() found under Assets. Pass -Method, or add one from the unity-batch skill''s templates/BuildCommands.cs.'
        exit 5
    }
}
if ($Mode -eq 'method' -and -not $Method) { Write-Host '-Mode method needs -Method Namespace.Class.Method.'; exit 1 }

$logs = Join-Path $project 'Logs'
New-Item -ItemType Directory -Force -Path $logs | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$log = Join-Path $logs "batch-$Mode-$stamp.log"
$started = Get-Date

$unityArgs = @('-batchmode', '-projectPath', $project, '-logFile', $log)
if (-not $Graphics -and $Mode -in 'compile', 'test') { $unityArgs += '-nographics' }
switch ($Mode) {
    'compile' { $unityArgs += '-quit' }
    'test' {
        $results = Join-Path $logs "test-results-$Platform-$stamp.xml"
        # -runTests quits by itself; -quit would stop it before the tests run.
        $unityArgs += @('-runTests', '-testPlatform', $Platform, '-testResults', $results)
        if ($Filter) { $unityArgs += @('-testFilter', $Filter) }
    }
    default { $unityArgs += @('-quit', '-executeMethod', $Method) }
}
$unityArgs += $ExtraArgs

$editorNote = if ($UnityPath -or $env:UNITY_EXE) { " (project's version; running $unity)" } else { '' }
Write-Host "Unity $version$editorNote, $Mode$(if ($Method) { " ($Method)" }), project $project"
Write-Host "Log: $log"
# Piping to Out-Null makes PowerShell wait for the GUI-subsystem Unity.exe.
& $unity @unityArgs | Out-Null
$code = $LASTEXITCODE
$elapsed = [int]((Get-Date) - $started).TotalSeconds

$logText = if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log -Raw } else { '' }

if ($code -eq 198 -or $logText -match 'No valid Unity Editor license found') {
    Write-Host "`nNo Unity licence is active. The user must sign in to Unity Hub and activate one; you can't do it for them."
    exit 4
}
if ($logText -match 'Multiple Unity instances cannot open the same project') {
    Write-Host "`nAnother Unity process has the project open (an editor, or a stale batch run). See the unity-editor skill."
    exit 3
}

$errors = [regex]::Matches($logText, '(?m)^.*(error CS\d+|Shader error|Scripts have compiler errors|BuildFailedException|Build Finished, Result: Failure).*$') |
    ForEach-Object { $_.Value.Trim() } | Select-Object -Unique
if ($errors) {
    Write-Host "`nErrors in the log:"
    $errors | Select-Object -First 40 | ForEach-Object { Write-Host "  $_" }
}

if ($Mode -eq 'test') {
    if (Test-Path -LiteralPath $results) {
        [xml]$xml = Get-Content -LiteralPath $results
        $run = $xml.'test-run'
        Write-Host "`nTests ($Platform): total $($run.total), passed $($run.passed), failed $($run.failed), skipped $($run.skipped). Results: $results"
        $failed = $xml.SelectNodes("//test-case[@result='Failed']")
        foreach ($case in $failed | Select-Object -First 20) {
            $message = ($case.failure.message.'#cdata-section' -replace '\s+', ' ').Trim()
            Write-Host "  FAILED $($case.fullname): $message"
        }
    } else {
        Write-Host "`nNo test results were written: the run stopped before the tests (compile errors?)."
        if ($code -eq 0) { $code = 1 }
    }
}

if ($Mode -eq 'build') {
    $result = [regex]::Matches($logText, 'Build Finished, Result: (\w+)') | Select-Object -Last 1
    if ($result) { Write-Host "`nBuild result: $($result.Groups[1].Value)" }
    # templates/BuildCommands.cs logs "[Build] Built <path>"; otherwise take the most recently written build folder.
    $marker = [regex]::Matches($logText, '\[Build\] Built (.+)') | Select-Object -Last 1
    $exe = $null
    if ($marker) {
        $path = $marker.Groups[1].Value.Trim()
        if (-not [IO.Path]::IsPathRooted($path)) { $path = Join-Path $project $path }
        if (Test-Path -LiteralPath $path -PathType Leaf) { $exe = Get-Item -LiteralPath $path }
    }
    if (-not $exe) {
        $exe = Get-ChildItem -LiteralPath (Join-Path $project 'Builds') -Recurse -Include *.exe, *.x86_64 -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notmatch '^UnityCrashHandler' -and $_.DirectoryName -notmatch '_Data' } |
            Sort-Object { (Get-ChildItem -LiteralPath $_.DirectoryName -Recurse -File | Measure-Object LastWriteTime -Maximum).Maximum } -Descending |
            Select-Object -First 1
    }
    if ($code -eq 0 -and $exe) {
        Write-Host "`nRun the game with:"
        Write-Host "& `"$($exe.FullName)`""
        Write-Host "`nOr in a window:"
        Write-Host "& `"$($exe.FullName)`" -screen-fullscreen 0 -screen-width 1600 -screen-height 900"
    } elseif ($code -ne 0) {
        Write-Host "`nBuild failed: read the log for the first error."
    }
}

if ($code -eq 0 -and $errors -and $Mode -ne 'test') { $code = 1 }
Write-Host "`nUnity exit code $code after $elapsed s."
exit $code
