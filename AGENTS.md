# AGENTS.md

## Project Snapshot

- `Brickwave '84` is a functioning Unity 6 brick-breaker / arcade roguelite game in active development.
- Unity editor version: `6000.7.0f1` (Unity 6.7 LTS).
- Render pipeline: URP with 2D renderer assets.
- One enabled build scene: `Assets/Scenes/SampleScene.unity`.
- The scene stays intentionally light: `Assets/Scripts/Core/BreakoutBootstrap.cs` injects the playable runtime game systems on load.
- The project is tracked in git. Do not rewrite history or revert unrelated user changes.
- There are no `.asmdef` files and no prefabs yet; runtime objects are currently created from code.
- Internal namespaces, generated project files, asset menu paths, shaders, and persisted keys may still use `GetBricked` / `Get Bricked`; do not rename those unless explicitly asked.

## Current Gameplay Shape

- Runtime flow includes main menu, run setup, in-game HUD, pause, game-over flow, level clear, and deterministic `pick 1 of 3` upgrade drafts.
- Runs support seeded procedural levels, lives, high-score mode, one or more balls per serve, power-up drops, timed effects, permanent run upgrades, theme selection, and persisted setup choices through `PlayerPrefs`.
- Bricks, levels, power-ups, run upgrades, and themes are data-driven ScriptableObjects under `Assets/Resources/`.
- Gameplay art uses SVG sprites from `Assets/Resources/Sprites/`, theme palettes from `Assets/Resources/Themes/`, and level-rotated backgrounds from `Assets/Resources/Backgrounds/`.
- Paddle-fired Brick Missiles use `Assets/Resources/Sprites/brick-missile.svg`; the matching missile stock drop uses `Assets/Resources/Sprites/brick-missile-drop.svg`.
- Implemented level glitch unlock icons use `Assets/Resources/Sprites/glitch-<normalized-glitch-title>.svg` and are loaded into progression cards by title.
- The runtime presentation path uses URP bloom plus additive sprites for the ball and pickups; paddle, bricks, walls, and backdrop stay on unlit sprite materials for readability.
- Input currently reads directly from `UnityEngine.InputSystem.Keyboard`; `Assets/InputSystem_Actions.inputactions` exists but is not yet the runtime input layer.

## Architecture Map

- `Assets/Scripts/Gameplay/BreakoutGameController.cs` is the orchestration root for run flow, serve/life transitions, scene wiring, and cross-system coordination. Keep shrinking it when a responsibility becomes coherent enough to extract.
- `Assets/Scripts/Gameplay/Actors/` contains MonoBehaviours for paddle, balls, bricks, pickups, and paddle-fired missiles.
- `Assets/Scripts/Gameplay/Data/` contains ScriptableObject definitions and runtime settings models.
- `Assets/Scripts/Gameplay/Levels/BreakoutLevelPlanner.cs` owns deterministic procedural layout planning.
- `Assets/Scripts/Gameplay/PowerUps/` owns pickup spawning, timed effects, direct-damage targeting, and power-up modifier calculations.
- `Assets/Scripts/Gameplay/RunFlow/` owns run setup state, persistence, active run upgrade state, and draft generation.
- `Assets/Scripts/Gameplay/Scoring/` owns scoring rules and floating score popup state behind `IBreakoutScoreService`.
- `Assets/Scripts/Gameplay/Presentation/` owns theme application, OnGUI rendering, glow helpers, background presentation, runtime visual factories, and UI view models.
- `Assets/Tests/Editor/` contains the current Edit Mode regression suite.

## Refactoring Rules

- Prefer small, focused collaborators over growing `BreakoutGameController` or other large files.
- Keep MonoBehaviours focused on Unity callbacks, serialized tuning, scene object lifetime, and component wiring. Put deterministic rules and calculations in plain C# services where practical.
- Add interfaces only when they create a real seam for multiple implementations, strategy swapping, or meaningful test isolation.
- Preserve Unity `.meta` files for every manually added asset, folder, or script.
- Do not introduce `.asmdef` files casually. When assemblies become worthwhile, move a coherent folder slice and its tests together.
- Use ScriptableObjects for authored configuration. Keep run/session state in runtime models or services, not written back to assets.
- Use Unity 6 / modern 2D physics APIs such as `Rigidbody2D.linearVelocity`.
- For C# style, follow the codebase first: clear names, small cohesive methods, narrow dependencies, explicit null checks where useful, and no unnecessary framework ceremony.

## Visual And Copy Rules

- Read `Plan/STYLE.md` before UI, theme, VFX, shader, environment, art, or presentation changes.
- Read `Plan/VOICE.md` before adding or revising UI labels, names, callouts, pickup text, stage text, or result text.
- Visual target: readability-first 1980s synthwave arcade cabinet, with dark indigo/violet bases, magenta/cyan neon accents, warm highlights, restrained CRT/cabinet cues, and selective glow.
- Gameplay readability wins over decoration. The ball, paddle, brick durability, pickup polarity, and active/paused state must remain easy to read.
- Voice target: lost 1984 arcade cabinet. Keep labels short, punchy, readable, and arcade-first; pair stylized names with plain descriptions when needed.

## Content And Folder Conventions

- Runtime code belongs under `Assets/Scripts/`, grouped by responsibility.
- Tests belong under `Assets/Tests/Editor/` for Edit Mode and `Assets/Tests/PlayMode/` if Play Mode coverage is introduced.
- Authored gameplay content currently belongs under:
  - `Assets/Resources/Bricks/`
  - `Assets/Resources/Levels/`
  - `Assets/Resources/PowerUps/`
  - `Assets/Resources/Upgrades/`
  - `Assets/Resources/Themes/`
  - `Assets/Resources/Sprites/`
  - `Assets/Resources/Backgrounds/`
- If prefabs, art, or audio are introduced later, prefer `Assets/Prefabs/`, `Assets/Art/`, and `Assets/Audio/`.
- When authored unlock content changes, update the README `Unlock Progression` table in the same pass. This includes adding, removing, renaming, or retuning drop unlocks, level glitches, placeholder progression cards, or run upgrades, plus changes to default status, unlock heat, rarity, polarity, description, effect type, or implementation status.
- Windows MSI packaging lives under `Installer/`. Bump `Installer/ProductVersion.props` for release versions, and prefer `Installer/Scripts/Build-Msi.ps1 -BuildPlayer` so the Unity player version, generated installer art, and WiX package stay aligned.
- Do not edit generated folders for durable changes: `Library/`, `Logs/`, `Temp/`, or `UserSettings/`.
- Be cautious with large manual edits to `.unity`, `.prefab`, or other YAML assets because Unity references assets by GUID.

## Validation

- After code or behavior changes, run the Unity compile helper when the environment allows:

```powershell
python .codex/skills/unity-compile/scripts/run_unity_compile.py
```

- After adding or changing gameplay rules or tests, run the relevant Unity Test Framework suite:

```powershell
python .codex/skills/unity-tests/scripts/run_unity_tests.py --platform editmode
```

- Use Play Mode validation for scene lifecycle, collisions, physics timing, spawned runtime objects, input flow, and visual integration.
- Before marking a user-facing task complete, create a production/player build and launch the built game so the user can inspect the result. Use the enabled build scene and a disposable ignored output path such as `Builds/Codex/`. If a dedicated build helper exists, use it; otherwise use Unity's build pipeline or editor build UI. Keep the built player running when handing off unless the user asks otherwise.
- To capture gameplay from a player build, launch it with `-autopilot` (for example `Builds/Codex/Brickwave84.exe -screen-width 1920 -screen-height 1080 -screen-fullscreen 0 -popupwindow -autopilot`). The attract-mode paddle steering then plays real runs; serve with Space. Dev Mode on the main menu jumps to any stage, Heat, or forced glitch. Store screenshots for the manifest in `docs/media/screenshots/`.
- Web (WebGL) builds: `Assets/Editor/BuildCommands.cs` `ReleaseWeb()` builds to `Builds/Release/Web` (Brotli, no decompression fallback, fixed file names). Package and try it with the `web-package` skill: `pwsh .agents/skills/web-package/scripts/New-WebPackage.ps1 -BuildPlayer`, then `python .agents/skills/web-package/scripts/serve_web.py` and open `http://127.0.0.1:8080/play/brickwave84/` (the shared launcher on 8080, the build on 8081, as posh.games and R2 serve them). Players get the launcher at `https://posh.games/play/brickwave84/`, which loads the build that `brickwave84/latest.json` in the R2 bucket names; publish a new build with the `r2-publish` skill, only when the user asks (`Publish-WebPackage.ps1 -DryRun` first). Saves live in IndexedDB keyed by the launcher's address, so never change the slug. Quit actions are hidden in the browser (`BreakoutLaunchOptions.CanQuitApplication`), and `-autopilot` is unavailable there (no command line).
- SVG sprites rasterize on the GPU at import. A batch compile/test run uses `-nographics`, so if it triggers a reimport (editor upgrade, fresh `Library/`, importer change) every SVG caches as a blank texture and builds show flat rectangles and grey icon squares. Fix with `pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode method -Method GetBricked.EditorTools.SvgReimport.ReimportAll -Graphics`, and pass `-Graphics` to compile/test runs when a reimport is likely.
- The UI font is bundled (`Assets/Resources/Fonts/CascadiaMono-Regular.ttf`, SIL OFL; keep `CascadiaMono-OFL.txt` beside it) so Windows and web text match. IMGUI colours go through `BreakoutUiRenderer.ToGuiColor`, which linearizes them in the web build only (the web player skips IMGUI's gamma-to-linear step under Linear colour space); route any new `GUI.color` or style text colour through it.
- Batch builds need Unity Hub running: without it the editor's bundled licensing client finds no entitlement and Unity exits 198 ("No valid Unity Editor license found").
- Unity project locks can block batchmode builds when an editor or stale batchmode worker already has this project open. If a build reports `Multiple Unity instances cannot open the same project`, inspect `Unity.exe` command lines, stop the project-locking Unity/batchmode worker processes when the user has authorized that, then retry the build.
- Do not repeat long open-editor bridge waits blindly. If a compile helper times out, inspect the Unity log for `Tundra build success` or compiler errors and report the bridge timeout separately from the actual compile result.
- When invoking `Unity.exe -buildWindows64Player` directly, include `-batchmode -quit`; without `-quit`, Unity can log a successful build and leave the editor process running. After the command returns, still verify no matching Unity process is lingering before deciding the build result.
- If Unity cannot run in the environment, report that clearly and include the closest completed validation.
- If the production build or launch fails, do not call the task complete; report the build/run blocker, include the closest completed validation, and suggest the next concrete fix.
- Let Unity regenerate project files after adding or renaming scripts instead of hand-maintaining generated solution files.

## Local Skills

- `.codex/skills/unity-compile/`: terminal Unity compile checks.
- `.codex/skills/unity-tests/`: Unity Test Framework batchmode runs.
- `.codex/skills/breakout-svg-art/`: SVG gameplay art workflow for this project.
- `.codex/skills/repo-maintenance/`: refresh durable repo guidance and local skills after substantial work.
- `Installer/`: WiX-backed Windows MSI packaging with generated synthwave installer art.

## Shared Game Skills

- [PoshTools/game-skills](https://github.com/PoshTools/game-skills) (private; `gh auth login` first) holds the agent skills every Posh Games repository shares: session start, project docs, headless Unity batch and editor control, build-and-verify, the localhost game control port, the Blender art pipeline, Windows installers, and the game manifest. Game-specific skills (such as `breakout-svg-art`) stay in this repo.
- Installed shared skills live in `.agents/skills/` (committed) and are pinned to a game-skills commit in `game-skills-lock.json`. Currently installed: `game-skills-setup`, `game-manifest`, `unity-batch`, `web-package`, `r2-publish`. A local checkout is usually at `C:\src\game-skills`.
- Claude Code sees them through junctions in `.claude/skills/` (ignored). After cloning or in a new worktree, run `pwsh .agents/skills/game-skills-setup/scripts/Link-AgentSkills.ps1`.
- Install more with `& .agents/skills/game-skills-setup/scripts/Install-GameSkills.ps1 -Skills <name>,<name>` (add `-Source C:\src\game-skills` to use a local checkout); refresh with `-Update` only when asked, and commit `.agents/skills/` with `game-skills-lock.json`. Several shared skills overlap the `.codex/skills/` helpers and `Installer/` here; compare before adopting one.
- Never edit a shared skill inside this repo: change it in game-skills and update. Send lessons that apply to every game back there.
- `game-manifest.json` at the repo root describes the game for [posh.games](https://posh.games) (`PoshTools/games-landing`). Update it with the `game-manifest` skill when its facts change (platforms, version, price, Steam page, screenshots, measured specs), and check it with `python .agents/skills/game-manifest/scripts/validate_manifest.py`. Never invent prices, store links or hardware specs.

## Good First Reads

1. `AGENTS.md`
2. `README.md`
3. `ProjectSettings/ProjectVersion.txt`
4. `Packages/manifest.json`
5. `ProjectSettings/EditorBuildSettings.asset`
6. `Plan/STYLE.md`
7. `Plan/VOICE.md`
8. `Assets/Scripts/Core/BreakoutBootstrap.cs`
9. `Assets/Scripts/Gameplay/BreakoutGameController.cs`
10. `Assets/Scripts/Gameplay/Levels/BreakoutLevelPlanner.cs`
11. `Assets/Scripts/Gameplay/PowerUps/BreakoutPowerUpService.cs`
12. `Assets/Scripts/Gameplay/Presentation/BreakoutUiRenderer.cs`
13. `Assets/Scripts/Gameplay/Presentation/BreakoutThemeService.cs`
14. `Assets/Scripts/Gameplay/RunFlow/BreakoutRunSetupState.cs`
15. `Assets/Scripts/Gameplay/RunFlow/BreakoutRunState.cs`
16. `Assets/Scripts/Gameplay/Scoring/BreakoutScoreService.cs`
17. `Assets/Tests/Editor/`

## Current Reality Check

- This is a functioning playable game in active development, not a blank Unity template.
- Test coverage exists but is still sparse; add focused regression coverage when changing bug-prone gameplay logic.
- Most near-term work should extend the current runtime game and extract responsibilities incrementally, then promote runtime-generated pieces into authored scene objects or prefabs only when the project is ready.
