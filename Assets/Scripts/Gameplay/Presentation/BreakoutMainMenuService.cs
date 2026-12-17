using System;
using GetBricked.Gameplay.Data;

namespace GetBricked.Gameplay
{
    internal enum BreakoutMainMenuAction
    {
        Rogue,
        Progression,
        SoloMarathon,
        CustomGame,
        LifetimeStats,
        DualSticks,
        Coop,
        TurnBased,
        SoundSettings,
        GraphicsSettings,
        DeveloperMode,
        QuitGame,
    }

    internal sealed class BreakoutMainMenuContext
    {
        public int SelectedActionIndex;
        public string PendingSeedDisplay = string.Empty;
        public string DifficultyPresetLabel = string.Empty;
        public int BallsPerServe;
        public RunSettings PreviewSettings;
        public string ScoreModeSummaryLabel = string.Empty;
        public string RetrySummaryLabel = string.Empty;
        public string DropSummaryLabel = string.Empty;
        public string PreviewValidation = string.Empty;
        public string PendingValidationMessage = string.Empty;
        public string LastRogueResultSummary = string.Empty;
        public int AvailableRogueIntensity = 1;
        public string SoloMarathonDifficultyLabel = "Gnarly";
        public string SoloMarathonScoreMultiplierLabel = "x1.35";
        public string SoloMarathonBestForHeatSummary = string.Empty;
        public string SoloMarathonBestOverallSummary = string.Empty;
    }

    internal sealed class BreakoutMainMenuService
    {
        private static readonly BreakoutMainMenuAction[] ActionCatalog =
        {
            BreakoutMainMenuAction.Rogue,
            BreakoutMainMenuAction.Progression,
            BreakoutMainMenuAction.SoloMarathon,
            BreakoutMainMenuAction.CustomGame,
            BreakoutMainMenuAction.TurnBased,
            BreakoutMainMenuAction.LifetimeStats,
            BreakoutMainMenuAction.SoundSettings,
            BreakoutMainMenuAction.GraphicsSettings,
            BreakoutMainMenuAction.DeveloperMode,
            BreakoutMainMenuAction.QuitGame,
        };

        private readonly BreakoutMainMenuAction[] actions;

        public BreakoutMainMenuService(bool includeQuit = true)
        {
            actions = includeQuit
                ? (BreakoutMainMenuAction[])ActionCatalog.Clone()
                : Array.FindAll(ActionCatalog, action => action != BreakoutMainMenuAction.QuitGame);
        }

        public BreakoutMainMenuAction[] BuildActions()
        {
            return (BreakoutMainMenuAction[])actions.Clone();
        }

        public BreakoutUiMenuView BuildView(BreakoutMainMenuContext context)
        {
            context ??= new BreakoutMainMenuContext();

            var actions = BuildActions();
            var selectedAction = ResolveAction(context.SelectedActionIndex);

            return new BreakoutUiMenuView
            {
                Title = string.Empty,
                Subtitle = string.Empty,
                SectionTitle = string.Empty,
                ActionLabels = BuildActionLabels(actions),
                ActionGroupLabels = BuildActionGroupLabels(actions),
                ActionTones = BuildActionTones(actions),
                ActionIcons = BuildActionIcons(actions),
                SelectedActionIndex = context.SelectedActionIndex,
                PreviewTitle = BuildPreviewTitle(selectedAction),
                PreviewLines = BuildPreviewLines(selectedAction, context),
                ValidationText = BuildValidationText(selectedAction, context),
                FooterText = BuildFooterText(selectedAction),
                HintText = "Up/Down selects. Left/Right tunes. Space confirms.",
            };
        }

        public BreakoutMainMenuAction ResolveAction(int selectedActionIndex)
        {
            var clampedIndex = Math.Max(0, Math.Min(actions.Length - 1, selectedActionIndex));
            return actions[clampedIndex];
        }

        public string BuildPlaceholderMessage(BreakoutMainMenuAction action)
        {
            return action switch
            {
                BreakoutMainMenuAction.Rogue => "Neon Ladder climbs 10 stages with draft rewards, unlocks, and cabinet heat.",
                BreakoutMainMenuAction.Progression => "Unlock Ladder opens sortable Heat signals, drops, and glitches.",
                BreakoutMainMenuAction.SoloMarathon => "Neon Marathon opens heat select, top scores, and a solo high-score chase.",
                BreakoutMainMenuAction.DualSticks => "Dual Sticks is staged for side-by-side versus runs, sabotage drops, and brick sends.",
                BreakoutMainMenuAction.Coop => "Co-op is staged for two paddles, two balls, and one-keyboard shared survival.",
                BreakoutMainMenuAction.TurnBased => "Hot Seat opens player count, match mode, and heat setup.",
                BreakoutMainMenuAction.LifetimeStats => "Stats shows the cabinet-wide totals from finished and abandoned runs.",
                BreakoutMainMenuAction.SoundSettings => "Cabinet sound is staged for master, music, and SFX volume controls.",
                BreakoutMainMenuAction.GraphicsSettings => "Cabinet graphics are staged for future display, glow, scanline, and readability controls.",
                BreakoutMainMenuAction.QuitGame => "Power Down closes the cabinet.",
                _ => string.Empty,
            };
        }

        private static string[] BuildActionLabels(BreakoutMainMenuAction[] actions)
        {
            var labels = new string[actions.Length];

            for (var index = 0; index < actions.Length; index++)
            {
                labels[index] = actions[index] switch
                {
                    BreakoutMainMenuAction.Rogue => "Neon Ladder",
                    BreakoutMainMenuAction.Progression => "Unlock Ladder",
                    BreakoutMainMenuAction.SoloMarathon => "Neon Marathon",
                    BreakoutMainMenuAction.CustomGame => "Custom Game",
                    BreakoutMainMenuAction.LifetimeStats => "Stats",
                    BreakoutMainMenuAction.DualSticks => "Dual Sticks",
                    BreakoutMainMenuAction.Coop => "Co-op",
                    BreakoutMainMenuAction.TurnBased => "Hot Seat",
                    BreakoutMainMenuAction.SoundSettings => "Sound",
                    BreakoutMainMenuAction.GraphicsSettings => "Graphics",
                    BreakoutMainMenuAction.DeveloperMode => "Dev",
                    BreakoutMainMenuAction.QuitGame => "Power Down",
                    _ => actions[index].ToString(),
                };
            }

            return labels;
        }

        private static BreakoutUiMenuActionTone[] BuildActionTones(BreakoutMainMenuAction[] actions)
        {
            var tones = new BreakoutUiMenuActionTone[actions.Length];

            for (var index = 0; index < actions.Length; index++)
            {
                tones[index] = actions[index] == BreakoutMainMenuAction.QuitGame
                    ? BreakoutUiMenuActionTone.Danger
                    : BreakoutUiMenuActionTone.Standard;
            }

            return tones;
        }

        private static BreakoutUiMenuActionIcon[] BuildActionIcons(BreakoutMainMenuAction[] actions)
        {
            var icons = new BreakoutUiMenuActionIcon[actions.Length];

            for (var index = 0; index < actions.Length; index++)
            {
                icons[index] = actions[index] switch
                {
                    BreakoutMainMenuAction.Rogue => BreakoutUiMenuActionIcon.NeonLadder,
                    BreakoutMainMenuAction.Progression => BreakoutUiMenuActionIcon.UnlockLadder,
                    BreakoutMainMenuAction.SoloMarathon => BreakoutUiMenuActionIcon.NeonMarathon,
                    BreakoutMainMenuAction.CustomGame => BreakoutUiMenuActionIcon.CustomGame,
                    BreakoutMainMenuAction.DualSticks => BreakoutUiMenuActionIcon.DualSticks,
                    BreakoutMainMenuAction.Coop => BreakoutUiMenuActionIcon.Coop,
                    BreakoutMainMenuAction.TurnBased => BreakoutUiMenuActionIcon.HotSeat,
                    BreakoutMainMenuAction.LifetimeStats => BreakoutUiMenuActionIcon.Stats,
                    BreakoutMainMenuAction.SoundSettings => BreakoutUiMenuActionIcon.Sound,
                    BreakoutMainMenuAction.GraphicsSettings => BreakoutUiMenuActionIcon.Graphics,
                    BreakoutMainMenuAction.DeveloperMode => BreakoutUiMenuActionIcon.Developer,
                    BreakoutMainMenuAction.QuitGame => BreakoutUiMenuActionIcon.Power,
                    _ => BreakoutUiMenuActionIcon.None,
                };
            }

            return icons;
        }

        private static string[] BuildActionGroupLabels(BreakoutMainMenuAction[] actions)
        {
            var labels = new string[actions.Length];

            for (var index = 0; index < actions.Length; index++)
            {
                labels[index] = actions[index] switch
                {
                    BreakoutMainMenuAction.Rogue => "Single Player",
                    BreakoutMainMenuAction.Progression => "Single Player",
                    BreakoutMainMenuAction.SoloMarathon => "Single Player",
                    BreakoutMainMenuAction.CustomGame => "Single Player",
                    BreakoutMainMenuAction.DualSticks => "Multiplayer",
                    BreakoutMainMenuAction.Coop => "Multiplayer",
                    BreakoutMainMenuAction.TurnBased => "Multiplayer",
                    BreakoutMainMenuAction.LifetimeStats => "Cabinet",
                    BreakoutMainMenuAction.SoundSettings => "Cabinet",
                    BreakoutMainMenuAction.GraphicsSettings => "Cabinet",
                    BreakoutMainMenuAction.DeveloperMode => "Cabinet",
                    BreakoutMainMenuAction.QuitGame => "Cabinet",
                    _ => string.Empty,
                };
            }

            return labels;
        }

        private static string BuildPreviewTitle(BreakoutMainMenuAction action)
        {
            return action switch
            {
                BreakoutMainMenuAction.Rogue => "Neon Ladder",
                BreakoutMainMenuAction.Progression => "Unlock Ladder",
                BreakoutMainMenuAction.SoloMarathon => "Neon Marathon",
                BreakoutMainMenuAction.CustomGame => "Custom Game Loadout",
                BreakoutMainMenuAction.LifetimeStats => "Stats",
                BreakoutMainMenuAction.DualSticks => "Versus Shell",
                BreakoutMainMenuAction.Coop => "Co-op Shell",
                BreakoutMainMenuAction.TurnBased => "Hot Seat",
                BreakoutMainMenuAction.SoundSettings => "Cabinet Sound",
                BreakoutMainMenuAction.GraphicsSettings => "Cabinet Graphics",
                BreakoutMainMenuAction.DeveloperMode => "Developer Jump",
                BreakoutMainMenuAction.QuitGame => "Power Down",
                _ => "Cabinet Readout",
            };
        }

        private static string[] BuildPreviewLines(BreakoutMainMenuAction action, BreakoutMainMenuContext context)
        {
            switch (action)
            {
                case BreakoutMainMenuAction.Rogue:
                    return new[]
                    {
                        $"Heat {context.AvailableRogueIntensity:00}/50. 10-stage ladder. Draft rewards after clears.",
                        "Starter loadout is fixed while the cabinet tunes the next build layer.",
                        "Clear stages, draft rewards, and push the next heat signal.",
                        string.IsNullOrWhiteSpace(context.LastRogueResultSummary)
                            ? "Last Run: no Neon Ladder tape recorded yet."
                            : context.LastRogueResultSummary,
                    };
                case BreakoutMainMenuAction.Progression:
                    return new[]
                    {
                        $"Heat {context.AvailableRogueIntensity:00}/50 is the next Neon Ladder goal.",
                        "Sort by unlock level, rarity, or type.",
                        "Filter by rarity, drop/glitch type, and unlocked or locked state.",
                        "Default signals lead the list before Heat 01 through Heat 50.",
                    };
                case BreakoutMainMenuAction.SoloMarathon:
                    return new[]
                    {
                        $"Heat Level: {context.SoloMarathonDifficultyLabel} | Score {context.SoloMarathonScoreMultiplierLabel}",
                        "Five balls. Random Tape ID. One player.",
                        "Clear stages until the cabinet finally wins.",
                        "Score mode: High Score. Higher heat pays more.",
                        string.IsNullOrWhiteSpace(context.SoloMarathonBestForHeatSummary)
                            ? "Selected Heat: no record yet."
                            : context.SoloMarathonBestForHeatSummary,
                        string.IsNullOrWhiteSpace(context.SoloMarathonBestOverallSummary)
                            ? "All-Time: no record yet."
                            : context.SoloMarathonBestOverallSummary,
                    };
                case BreakoutMainMenuAction.CustomGame:
                    var previewSettings = context.PreviewSettings;
                    return new[]
                    {
                        $"Tape ID: {context.PendingSeedDisplay}",
                        $"Difficulty: {context.DifficultyPresetLabel} | Score Mode: {previewSettings?.ScoringModeLabel ?? "Offline"}",
                        $"Balls/Serve: {context.BallsPerServe} | {context.RetrySummaryLabel}",
                        $"Theme: {previewSettings?.ThemeLabel ?? "Offline"}",
                        $"Paddle x{previewSettings?.PaddleWidthMultiplier ?? 1f:0.00} | Ball x{previewSettings?.BallSpeedMultiplier ?? 1f:0.00}",
                        $"Brick durability x{previewSettings?.BrickDurabilityMultiplier ?? 1f:0.00} | {context.ScoreModeSummaryLabel}",
                        $"Drops: {context.DropSummaryLabel}",
                    };
                case BreakoutMainMenuAction.LifetimeStats:
                    return new[]
                    {
                        "Cabinet-wide totals across Neon Ladder, Neon Marathon, Custom Game, and Hot Seat runs.",
                        "Tracks launches, losses, clears, hits, distance, drops, time, and glitches.",
                        "Stats save when a run ends, restarts, or returns to the menu.",
                        "Developer Mode does not write lifetime totals.",
                    };
                case BreakoutMainMenuAction.DualSticks:
                    return new[]
                    {
                        "Side-by-side versus action.",
                        "Race to knock out your wall before the other player.",
                        "Future: send negative drops and extra bricks across the cabinet.",
                        "Status: placeholder shell.",
                    };
                case BreakoutMainMenuAction.Coop:
                    return new[]
                    {
                        "Side-by-side shared run.",
                        "Two paddles, two balls, one keyboard.",
                        "Future: custom-game rules with shared survival pressure.",
                        "Status: placeholder shell.",
                    };
                case BreakoutMainMenuAction.TurnBased:
                    return new[]
                    {
                        "Pass-the-cabinet play for 2-10 players.",
                        "Top Score: most points after fixed turns.",
                        "Outlast: last player with balls wins.",
                        "Random Tape ID and shared heat level per match.",
                    };
                case BreakoutMainMenuAction.SoundSettings:
                    return new[]
                    {
                        "Master Volume: placeholder",
                        "Synth Volume: placeholder",
                        "Cabinet SFX: placeholder",
                        "Future: persisted mixer controls and audio test cues.",
                    };
                case BreakoutMainMenuAction.GraphicsSettings:
                    return new[]
                    {
                        "Display: placeholder",
                        "Neon Glow: placeholder",
                        "Scanlines: placeholder",
                        "Future: bloom, CRT treatment, and readability options.",
                    };
                case BreakoutMainMenuAction.DeveloperMode:
                    return new[]
                    {
                        "Jump directly into Neon Ladder stages.",
                        "Pick paddle, lives, run upgrades, and drop unlocks before launch.",
                        "For local tuning only. No progression result is protected here yet.",
                        "Status: active debug bench.",
                    };
                case BreakoutMainMenuAction.QuitGame:
                    return new[]
                    {
                        "Close Brickwave '84 and return to the desktop.",
                        "Current setup choices are already saved by the cabinet.",
                        "Runs only record stats when they end, restart, or return to the menu.",
                    };
                default:
                    return Array.Empty<string>();
            }
        }

        private static string BuildValidationText(BreakoutMainMenuAction action, BreakoutMainMenuContext context)
        {
            if (!string.IsNullOrWhiteSpace(context.PendingValidationMessage))
            {
                return context.PendingValidationMessage;
            }

            return action == BreakoutMainMenuAction.CustomGame
                ? context.PreviewValidation
                : string.Empty;
        }

        private static string BuildFooterText(BreakoutMainMenuAction action)
        {
            return action switch
            {
                BreakoutMainMenuAction.CustomGame => "Tune Tape ID, score rules, modifiers, drops, and theme.",
                BreakoutMainMenuAction.Rogue => "10-stage ladder with draft rewards and saved unlocks.",
                BreakoutMainMenuAction.Progression => "Browse the separate unlock ladder page.",
                BreakoutMainMenuAction.SoloMarathon => "Heat bench and top scores for the high-score chase.",
                BreakoutMainMenuAction.LifetimeStats => "Cabinet-wide totals for recorded runs.",
                BreakoutMainMenuAction.SoundSettings => "Mixer controls staged for later.",
                BreakoutMainMenuAction.GraphicsSettings => "Display and glow controls staged for later.",
                BreakoutMainMenuAction.TurnBased => "Set players, match mode, and heat.",
                BreakoutMainMenuAction.DeveloperMode => "Local stage and tuning jump bench.",
                BreakoutMainMenuAction.QuitGame => "Close the cabinet.",
                _ => "Cabinet channel staged for later.",
            };
        }
    }
}
