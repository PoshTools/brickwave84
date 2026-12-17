# AGENTS.md

Guidance for AI coding agents working in this repository. The workflows every Posh Games repository shares live in skills from [PoshTools/game-skills](https://github.com/PoshTools/game-skills), installed in `.agents/skills/`; this file holds what is particular to this game. Where they disagree, this file wins.

## Project

*<Title>* is <one-paragraph pitch>. Read these before you make design changes:

- [README.md](README.md): vision and pillars
- [docs/design.md](docs/design.md): design decisions. Read it before gameplay or UI work.
- [docs/art-direction.md](docs/art-direction.md): the look. Read it before any art, shader, lighting or world work.
- [docs/architecture.md](docs/architecture.md): technical decisions and code layout. Items marked **Decided** are settled.
- [game-manifest.json](game-manifest.json): what players are told about the game (`game-manifest` skill).

## Starting a session

Follow the `session-start` skill: check git, pull, run the prerequisite check, link skills. <Branch and commit rules, if they differ from the skill's defaults.>

## Stack

- Unity **<version>**, C#, URP. The Unity project is <the repository root | `<Folder>/`>.
- Input: Unity Input System.
- <Networking, if any.>
- Targets: <Windows, Linux, Web> (keep `platforms` in `game-manifest.json` in step).

## Code layout and rules

All game code lives in `Assets/<Game>/`. <Assemblies and their dependency order; where pure rules live; scenes and how they're built.>

The main menu shows the version (`v1.3.0`, or `v1.3.0 Prerelease`) in its bottom-right corner, from `GameVersion`. Change the version only when asked, with the `game-version` skill.

## Art and assets

The art pipeline is the shared one (`art-pipeline` skill), configured by [art-pipeline.json](art-pipeline.json); art sources live in `ArtSource/` (see `ArtSource/AGENTS.md` for this game's art rules). <Game-specific asset rules: categories with gameplay meaning, materials.> When game work needs an asset that doesn't exist, use a placeholder and request it (`art-pipeline` skill, *Suggesting assets*).

## Tests and builds

- Compile, tests and builds: `unity-batch` skill (`pwsh .agents/skills/unity-batch/scripts/unity-batch.ps1 -Mode ...`). Build methods: `<Game>.EditorTools.BuildCommands` (`BuildWindows`, `BuildWindowsDevelopment`, `BuildLinux`, `ReleaseWindows`, `ReleaseLinux`, `ReleaseWeb`).
- When a task changes the game, build and hand over a run command (`build-and-verify` skill).
- Opening and closing the editor, and the Unity MCP server: `unity-editor` skill.

### Launch options

<Every launch option, one line each, so agents can open the build straight on what they changed. Include the one that points saves elsewhere.>

### Control port

Local builds open the control port with `-control-port <n>` (`game-control-port` skill; define `<GAME>_CONTROL`). Game commands: <list, or "see GET /">.

## Agent skills

Shared skills from PoshTools/game-skills are pinned in `game-skills-lock.json`; upstream Unity and gamedev skills in `skills-lock.json` (`game-skills-setup` skill). Edit shared skills in PoshTools/game-skills, not here (`project-docs` skill, *Sharing lessons*). This game's own skills: <list>.

Claude Code reads `.claude/skills/`, which holds local links to `.agents/skills/`: create them with `pwsh .agents/skills/game-skills-setup/scripts/Link-AgentSkills.ps1` after cloning and in every new worktree.
