// Template from the unity-batch skill (PoshTools/game-skills). Copy to Assets/<Game>/Editor/BuildCommands.cs (an
// editor-only assembly), replace MyGame with the game's namespace and MYGAME_CONTROL with its control-port define
// (game-control-port skill), and delete the targets the game doesn't ship on.
using System;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using UnityEditor;
using UnityEditor.Build.Reporting;
using UnityEngine;

namespace MyGame.EditorTools
{
    /// <summary>
    /// Player builds, from the MyGame menu or <c>-executeMethod MyGame.EditorTools.BuildCommands.BuildWindows</c>.
    /// Every build takes the enabled scenes in File > Build Profiles (EditorBuildSettings), in order, and writes under
    /// Builds/ (git-ignored).
    /// <para>
    /// Local builds (Windows, Windows Development, Linux) carry <see cref="ControlDefine"/>, so agents can drive them
    /// through the control port. Release builds (Builds/Release/...) never do: those are the ones that go to players,
    /// installers, Steam and posh.games.
    /// </para>
    /// <para>
    /// <c>-buildPath &lt;path&gt;</c> on the command line overrides where a build goes. On success each build logs
    /// <c>[Build] Built &lt;path&gt;</c>, which unity-batch.ps1 reads to print the run command; a failure throws, so a
    /// batch run exits with code 1.
    /// </para>
    /// </summary>
    public static class BuildCommands
    {
        /// <summary>Compiles in the development control port. Never in a build for players.</summary>
        public const string ControlDefine = "MYGAME_CONTROL";

        [MenuItem("MyGame/Build/Windows")]
        public static void BuildWindows() =>
            Build(BuildTarget.StandaloneWindows64, $"Builds/Windows/{ExeName}.exe", control: true);

        /// <summary>
        /// A development build, for profiling: run it with <c>-profiler-enable -profiler-log-file &lt;file.raw&gt;</c> and
        /// open the recording in the Profiler.
        /// </summary>
        [MenuItem("MyGame/Build/Windows (Development)")]
        public static void BuildWindowsDevelopment() =>
            Build(BuildTarget.StandaloneWindows64, $"Builds/WindowsDevelopment/{ExeName}.exe", control: true,
                BuildOptions.Development);

        [MenuItem("MyGame/Build/Linux")]
        public static void BuildLinux() =>
            Build(BuildTarget.StandaloneLinux64, $"Builds/Linux/{ExeName}.x86_64", control: true);

        [MenuItem("MyGame/Build/Release/Windows")]
        public static void ReleaseWindows() =>
            Build(BuildTarget.StandaloneWindows64, $"Builds/Release/Windows/{ExeName}.exe", control: false);

        [MenuItem("MyGame/Build/Release/Linux")]
        public static void ReleaseLinux() =>
            Build(BuildTarget.StandaloneLinux64, $"Builds/Release/Linux/{ExeName}.x86_64", control: false);

        /// <summary>
        /// The browser build for posh.games (needs WebGL build support in Unity Hub). Set Brotli compression with
        /// decompression fallback off; the web-package skill packages it and the r2-publish skill uploads it.
        /// </summary>
        [MenuItem("MyGame/Build/Release/Web")]
        public static void ReleaseWeb() =>
            Build(BuildTarget.WebGL, "Builds/Release/Web", control: false);

        /// <summary>The product name without spaces or punctuation: "Brickwave '84" -> "Brickwave84".</summary>
        private static string ExeName => Regex.Replace(PlayerSettings.productName, "[^A-Za-z0-9]", "");

        private static void Build(BuildTarget target, string path, bool control, BuildOptions options = BuildOptions.None)
        {
            var group = BuildPipeline.GetBuildTargetGroup(target);
            if (!BuildPipeline.IsBuildTargetSupported(group, target))
                throw new InvalidOperationException($"{target} build support is not installed. Add it in Unity Hub.");

            var scenes = EditorBuildSettings.scenes.Where(s => s.enabled).Select(s => s.path).ToArray();
            if (scenes.Length == 0)
                throw new InvalidOperationException("No scenes are enabled in the build settings.");

            path = Argument("-buildPath") ?? path;
            var report = BuildPipeline.BuildPlayer(new BuildPlayerOptions
            {
                scenes = scenes,
                locationPathName = path,
                target = target,
                targetGroup = group,
                extraScriptingDefines = control ? new[] { ControlDefine } : Array.Empty<string>(),
                options = options,
            });
            if (report.summary.result != BuildResult.Succeeded)
                throw new Exception($"{target} build failed: {report.summary.result}, {report.summary.totalErrors} errors.");

            if (!control) RemoveDoNotShipFolders(target == BuildTarget.WebGL ? path : Path.GetDirectoryName(path));
            Debug.Log($"[Build] Built {Path.GetFullPath(path)} ({report.summary.totalSize / (1024 * 1024)} MB, " +
                      $"{report.summary.totalTime.TotalSeconds:0} s)");
        }

        /// <summary>Unity's debug folders next to a player must not reach players: Burst debug info, IL2CPP backups.</summary>
        private static void RemoveDoNotShipFolders(string folder)
        {
            if (string.IsNullOrEmpty(folder) || !Directory.Exists(folder)) return;
            foreach (var dir in Directory.GetDirectories(folder))
            {
                var name = Path.GetFileName(dir);
                if (name.EndsWith("_BackUpThisFolder_ButDontShipItWithYourGame") || name.EndsWith("_BurstDebugInformation_DoNotShip"))
                    Directory.Delete(dir, true);
            }
        }

        private static string Argument(string name)
        {
            var args = Environment.GetCommandLineArgs();
            var i = Array.IndexOf(args, name);
            return i >= 0 && i + 1 < args.Length ? args[i + 1] : null;
        }
    }
}
