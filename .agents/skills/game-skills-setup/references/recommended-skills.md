# Recommended upstream skills

Besides the shared PoshTools skills, the Unity games install a set of skills from two public sources, pinned in each repository's `skills-lock.json`. This is the list bad-golfers and rubblewake converged on (December 2026). Install only the ones that fit the game: a 2D game has no use for `fix-3d-physics-collisions`.

## From [Unity-Technologies/skills](https://github.com/Unity-Technologies/skills)

| Skill | Use |
|---|---|
| `unity-cli`, `unity-pipeline` | Drive a running editor from the command line: compile, tests, evaluate C#, Play Mode, screenshots. Need the `unity` CLI and `com.unity.pipeline`. |
| `unity-package-management` | Add, remove or upgrade UPM packages |
| `craft-game-floors` | A playable greybox level: game feel, lighting, VFX and audio for a first playable |
| `create-ui` | Menus, HUD and editor windows (UI Toolkit, uGUI, IMGUI) |
| `fix-3d-physics-collisions` | Collisions, triggers and raycasts that don't fire |
| `initialize-ai-navigation` | NavMesh for things that move |
| `urp-postprocessing`, `validate-urp-render-graph-renderer-feature`, `shader-graph-create-custom-node` | URP rendering |
| `optimize-audio`, `route-audio-to-mixer-groups` | Audio import settings and mixing |
| `optimize-text-mesh-pro` | TextMesh Pro font assets |
| `project-auditor-fixes` | Fixes for `com.unity.project-auditor` findings |
| `generate-editor-search-query` | Unity Search queries |
| `localize-unity-project` | `com.unity.localization` setup and tables |
| `build-multiplayer-game` | Only for networked games (bad-golfers) |

Left out on purpose: Unity's 2D, XR, web, ads, in-app purchase and Unity Gaming Services skills. Project rules win over skill advice: don't add UGS, IAP, ads, telemetry or networking packages because a skill suggests them.

## From [gamedev-skills/awesome-gamedev-agent-skills](https://github.com/gamedev-skills/awesome-gamedev-agent-skills)

| Skill | Use |
|---|---|
| `camera-systems` | Follow cameras, framing, shake |
| `game-feel` | Hit feedback, juice, hit-stop. Only adds feedback; never changes the rules |
| `physics-tuning` | Fixed timestep, tunnelling, CCD |
| `unity-input-system` | Actions, bindings, rebinding |
| `steam-publish` | SteamPipe build scripts, `steamcmd` uploads, beta branches |

## Installing them

```powershell
npx skills add Unity-Technologies/skills -s unity-cli -a claude-code -y
```

With only Claude Code as the target, the `skills` CLI copies the skill into `.claude/skills/`. Move it to `.agents/skills/`, check `skills-lock.json` kept its commit pin, and run `Link-AgentSkills.ps1`. Remove one with `npx skills remove <skill> -y`. Update only when the user asks: `npx skills update -p`, then review the diff and commit `.agents/skills/` and `skills-lock.json` together.

Don't use `npx skills experimental_install`: the current CLI (December 2026) re-downloads every skill at upstream's latest commit, drops the pins from `skills-lock.json` and creates no links. If it happens, `git checkout -- .agents/skills skills-lock.json`. Don't run `unity setup` or `unity skill install` either: they install Unity's whole skill set.

The PoshTools shared skills are not installed through `npx skills`: use `Install-GameSkills.ps1`, which records them in `game-skills-lock.json` instead, so the two lock files never fight.
