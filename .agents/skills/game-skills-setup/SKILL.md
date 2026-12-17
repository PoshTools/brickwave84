---
name: game-skills-setup
description: Install, update or link the shared PoshTools/game-skills skills (and the recommended upstream Unity and gamedev skills) in a game repository, check a machine's developer prerequisites, and set up a new game repository with the shared conventions. Use when starting a new game, after cloning or in a new git worktree (skill links), when a shared skill should be updated, when check-prereqs reports something missing, when asked which skills a game should have, or when a game is on an older Unity than 6.7 LTS or the user asks about upgrading Unity.
---

# Game skills setup

[PoshTools/game-skills](https://github.com/PoshTools/game-skills) holds the skills every Posh Games repository shares. Each game installs a copy into `.agents/skills/` (committed, read by Codex, Copilot, Cursor and other agents) and links them into `.claude/skills/` (local, for Claude Code). The copy is pinned to a game-skills commit in `game-skills-lock.json`, so a game changes only when someone updates it.

## Install or update the shared skills

```powershell
# First install (clones PoshTools/game-skills; it's private, so gh auth login first), or from a local checkout:
pwsh Install-GameSkills.ps1 -Skills all
pwsh C:\src\game-skills\skills\game-skills-setup\scripts\Install-GameSkills.ps1 -Skills all -Source C:\src\game-skills

# Later, from inside the game repository: refresh every installed shared skill to game-skills main
pwsh .agents/skills/game-skills-setup/scripts/Install-GameSkills.ps1 -Update
```

- Install the skills the game uses. A game without 3D art can skip `art-pipeline`, `new-asset`, `asset-qa`, `unity-fbx-export` and `third-party-asset`.
- A same-named skill that the game wrote itself (an older `asset-qa`, say) is left alone. Compare it with the shared one: move anything game-specific (paths, sizes, budgets) into `art-pipeline.json` or the game's docs, propose anything general for game-skills, then rerun with `-Replace`.
- Update only when the user asks. Review the diff, then commit `.agents/skills/` and `game-skills-lock.json` together.
- Never edit a shared skill inside a game: change it in game-skills and update (`project-docs` skill, *Sharing lessons*).

## Link skills for Claude Code

After cloning, in every new worktree, and after adding a skill:

```powershell
pwsh .agents/skills/game-skills-setup/scripts/Link-AgentSkills.ps1
```

It makes a directory junction in `.claude/skills/` for each skill in `.agents/skills/` and drops links to removed skills. `.claude/skills/` must be in `.gitignore`.

## Upstream skills

The Unity games also install skills from Unity-Technologies/skills and gamedev-skills/awesome-gamedev-agent-skills through the `skills` CLI, pinned in `skills-lock.json`. [references/recommended-skills.md](references/recommended-skills.md) lists the set and the install commands, and what to avoid.

## Check prerequisites

```powershell
pwsh .agents/skills/game-skills-setup/scripts/check-prereqs.ps1      # exit 1 if anything is missing
```

| Group | Tools | For |
|---|---|---|
| core | Unity (the project's version, from Unity Hub), git, git-lfs, gh, PowerShell 7, Node.js, .NET SDK, Python | Everything: builds, tests, scripts, installers |
| art (when `art-pipeline.json` exists) | Blender, uv | The art pipeline and the Blender MCP server |
| media | Pillow + numpy, odiff, ffmpeg | Cropping, measuring and diffing screenshots; GIFs and contact sheets |
| gpu | RenderDoc | GPU frame captures for shader and performance work |
| code | csharp-ls, the Unity CLI, `com.unity.pipeline`, `com.unity.ai.assistant` | C# code intelligence without Unity (with the `csharp-lsp` Claude Code plugin enabled in `.claude/settings.json`), driving the editor, the Unity MCP bridge |
| skills | `.claude/skills` links | Claude Code seeing every skill |

When something is missing, tell the user what, its install command and what it blocks, then carry on. Don't silently fall back to a worse method. Skip groups the game doesn't need with `-Skip gpu,media`. A game with extra tools keeps its own `scripts/check-prereqs.ps1` that calls this one and adds them.

## A new game repository

1. Unity project on **Unity 6.7 LTS** (the newest 6000.7 patch in Unity Hub), at the repository root (simplest for every script), URP, Input System. `.gitignore` for Unity plus `Builds/`, `Captures/`, `.claude/skills/`, `*.blend1`; `.gitattributes` sending binaries through Git LFS.
2. Install the shared skills and the upstream ones the game needs; link them.
3. `AGENTS.md` from [templates/AGENTS.template.md](templates/AGENTS.template.md), and `CLAUDE.md` containing just `@AGENTS.md`.
4. `BuildCommands` from the `unity-batch` skill; the control port from `game-control-port`; `.mcp.json` from `art-pipeline/templates/mcp.json`; the art pipeline if the game has 3D art.
5. `game-manifest.json` (`game-manifest` skill), so posh.games can list it. Set the first version with the `game-version` skill (`0.1.0 --prerelease` is a fine start) and put its version label in the main menu's bottom-right corner once there is a main menu.
6. `docs/` for design, art direction and architecture as they're decided (`project-docs` skill).

## Unity version

The studio's games use **Unity 6.7 LTS**; the skills are tested against it. When a game's `ProjectSettings/ProjectVersion.txt` names an older editor (6000.3 or earlier), suggest upgrading to 6.7 LTS, but don't upgrade unasked: it rewrites `ProjectSettings/` and `Packages/`, and the user decides when. When they say yes:

1. Install the editor in Unity Hub with the build support modules the game ships on (Windows, Linux, Web).
2. On a branch of its own, with the editor closed, let 6.7 upgrade the project with a batch compile:

   ```powershell
   pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode compile -UnityPath "C:\Program Files\Unity\Hub\Editor\<6000.7 version>\Editor\Unity.exe"
   ```

   It rewrites `ProjectVersion.txt`, so later runs pick 6.7 by themselves. (Not `unity-editor.ps1 open -UnityPath`: it waits for the old version in the window title.) Commit `ProjectSettings/`, `Packages/manifest.json` and `Packages/packages-lock.json` as one upgrade commit.
3. Compile, run the tests and build every target (`unity-batch` and `build-and-verify` skills). Fix new `CS0618` deprecation warnings.
4. Update the version in `AGENTS.md` and `engine.version` in `game-manifest.json`.
