---
name: unity-batch
description: Run a Posh Games Unity project headless from the command line - compile check, EditMode/PlayMode tests, Windows/Linux/Web player builds, or any static editor method - with scripts/unity-batch.ps1, and read the results. Use after changing C# to check it compiles, to run tests, to build the game, to run an editor script (scene builders, captures) in batch mode, or when a batch run fails (licence errors, locked project, missing build support).
---

# Unity in batch mode

`scripts/unity-batch.ps1` wraps Unity's command line the same way for every game. It finds the project (the current folder, a parent, or the one child folder holding `ProjectSettings/ProjectVersion.txt`), the editor version it uses, and `Unity.exe` from Unity Hub; refuses to run while an editor has the project open; writes the log to `<project>/Logs/batch-<mode>-<time>.log`; and prints what matters from it.

```powershell
pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode compile
pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode test -Platform EditMode            # or PlayMode; -Filter <names>
pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode build                              # the game's BuildWindows()
pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode build -Method MyGame.EditorTools.BuildCommands.ReleaseWeb
pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode method -Method MyGame.EditorTools.PreviewCapture.CaptureBatch -Graphics
```

| Exit code | Meaning |
|---|---|
| 0 | Success |
| 1 | Failed: compile errors, failing tests, a failed build. The script lists the error lines. |
| 2 | Unity or the project wasn't found |
| 3 | An editor (or a stale batch run) has the project open: close it (`unity-editor` skill) or work through the editor |
| 4 | No Unity licence is active: **the user** must sign in to Unity Hub and activate one. Never handle credentials. |
| 5 | `-Mode build` found no `BuildWindows()`: pass `-Method` or add `BuildCommands` |

Run builds and long test runs in the background: a first build compiles every shader variant and can take ten minutes or more. Later builds are incremental.

## Build entry points

Every game has an editor class with static build methods, so agents and the editor menus build the same way. Games are built and published locally; there is no CI build. Start from [templates/BuildCommands.cs](templates/BuildCommands.cs):

- `BuildWindows`, `BuildWindowsDevelopment`, `BuildLinux`: local builds under `Builds/<Target>/`, with the control-port define (`game-control-port` skill) so agents can drive them.
- `ReleaseWindows`, `ReleaseLinux`, `ReleaseWeb`: builds for players under `Builds/Release/<Target>/`, without the control port and without Unity's do-not-ship debug folders. Installers, Steam uploads and posh.games web builds use these.
- `-buildPath <path>` overrides the output; each build logs `[Build] Built <path>`, which the script uses to print the run command.
- The exe is named from `PlayerSettings.productName` without spaces or punctuation.

`Builds/` is git-ignored. Never commit build output.

## Reading results

- **Check the log, not the exe.** An incremental build can leave the exe with its old timestamp. The build is good when the log says `Build Finished, Result: Success.` (the script prints it) and the exit code is 0.
- **Licensing noise** such as `[Licensing::Client] Error: Code 404` appears in healthy logs. Look for `error CS`, `Shader error` and exceptions instead. Real licence failures exit 198 / "No valid Unity Editor license found" (the script turns that into exit 4).
- Compile check output lists each `error CS` line once. Fix the first; later ones often follow from it.
- Tests: the script prints totals and each failed test's message; the full NUnit XML is in `Logs/test-results-*.xml`.
- If a run hangs, check the log's tail before waiting longer. A modal dialog can't appear in batch mode, but a method that never calls `EditorApplication.Exit` and wasn't given `-quit` waits forever (the script always passes `-quit` except for tests, which quit by themselves).

## Batch-mode notes

Learned the hard way across the studio's projects:

- **One editor per project.** Batch runs fail while the editor has the project open ("Multiple Unity instances cannot open the same project"). Each git worktree is its own project, with its own `Library/`; its first open imports everything and takes several minutes.
- **Rendering needs the GPU.** `-nographics` is fine for compiling and tests, but anything that renders or captures images needs `-Graphics` on the script. In batch mode the first `Camera.Render` after opening a scene can skip objects; render a few times before reading pixels back.
- **Absolute paths for `-logFile` and results.** Relative ones resolve against the project folder, and from a parent folder that leaves stray copies of the path behind.
- **From Git Bash**, call the script through `pwsh -NoProfile -File ...`. Calling `Unity.exe` directly from bash returns at once, because it's a GUI-subsystem program; PowerShell's `| Out-Null` makes it wait.
- **Never delete `ProjectSettings/ProjectVersion.txt`.** Without it Unity treats the folder as a new project and quietly adds its default packages (IAP, analytics, 2D, Multiplayer Center) to `Packages/manifest.json`. If that happens, restore the manifest.
- **Pure C# fallback.** When Unity can't run (no licence, editor busy), logic with no `UnityEngine` types can still be checked: compile the files plus their NUnit tests in a throwaway `dotnet new nunit` project in your scratchpad (`<Compile Include="..."/>`) and run `dotnet test`. Say that it doesn't replace the Unity compile check.
- **Let Unity regenerate project files** (`.csproj`, `.sln`/`.slnx`) after adding or renaming scripts: open the editor once, or run a compile. Don't hand-maintain them, and don't commit them.
- **`.meta` files** come from Unity's import. Commit each with its asset, never write or edit one by hand, and move it with its asset when moving files outside the editor.
- **Unity 6 deprecations**: treat new `CS0618` warnings as things to fix, not noise.

## When the editor is open

If the user has the editor open and wants to keep it, don't close it: use the Unity MCP tools (read the console after script changes) or the `unity` CLI (`unity-cli` and `unity-pipeline` skills from Unity) to compile and run tests inside it. Report that you did so instead of a batch run.
